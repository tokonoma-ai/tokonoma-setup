# Setting up Tokonoma in your AWS account (Tokonoma-operated BYOC)

In **Tokonoma-operated BYOC**, the cluster runs in your AWS account.
Tokonoma operates it through a cross-account role. Use a dedicated
account to limit access to other workloads.

If you'd rather run the cluster yourself, see [getting-started.md](getting-started.md) instead. The decision tree lives in [topologies.md](topologies.md).

Setup is one script you run plus a few values to send us. Typical time: **5 minutes of your attention plus ~20 minutes of EKS provisioning we do on our side**.

If you use Codex, Cursor, or Claude Code, this repo bundles a skill that walks
through the BYOC steps with you — open the repo in your AI tool and ask it to
help you onboard with Tokonoma. The skill auto-discovers from
[.agents/skills/tokonoma-onboarding/](../.agents/skills/tokonoma-onboarding/),
[.cursor/skills/tokonoma-onboarding/](../.cursor/skills/tokonoma-onboarding/),
or [.claude/skills/tokonoma-onboarding/](../.claude/skills/tokonoma-onboarding/).

## What Tokonoma deploys

A dedicated EKS cluster in your account, in a Tokonoma-provisioned VPC, containing:
- **Quickwit** (telemetry only) for log and trace indexing and search, backed by an S3 bucket you own
- **toko-mcp** connects your AI tools to Tokonoma. A public endpoint is optional.
- **OpenTelemetry Collector** — collects logs from the Tokonoma platform itself
- **PostgreSQL, Ollama, Prometheus, Grafana** — supporting infrastructure (Quickwit metastore, embedding model, monitoring)
- **Optional Cognito user pool** for MCP OAuth. Cognito is off by default. Ask Tokonoma to set `enable_cognito = true` for `client_credentials`.

For telemetry, you can connect your apps' VPC through **AWS PrivateLink**.
Only PrivateLink deployments need Steps 5 and 7.

## Before you start

1. **AWS account.** You need permission to inspect and manage the deployment role, its trust and its policies. Use a [dedicated account](#appendix-dedicated-aws-subaccount) for `--irsa`, `--cognito` or `--domain`.
2. **AWS CLI v2** authenticated to that account. Install Python 3.7 or later.
3. **Public MCP only.** You need a domain you control and its Route 53 hosted zone in the deployment account.
4. **PrivateLink only.** You need the AWS account ID for your apps.

## Step 1 — Generate an External ID

The External ID is a shared secret that prevents third parties who happen to know your role ARN from tricking Tokonoma into assuming the role. Tokonoma must supply it on every `AssumeRole` call, and your role's trust policy verifies it.

```bash
export EXTERNAL_ID=$(openssl rand -hex 16)
# Save the value in your password manager.
```

Treat it like a password: only you and Tokonoma should ever see it, and share it through an out-of-band channel (encrypted email, password manager share — not a public API or shared Slack).

## Step 2 — Create the cross-account role

Download and inspect [`bin/create-role-example`](../bin/create-role-example) — it provisions an IAM role called `TokonomaDeploymentAccess` whose trust policy allows only Tokonoma's AWS account (`853962316687`), conditioned on your External ID.

```bash
curl -fsSL -o tokonoma-setup \
  https://raw.githubusercontent.com/tokonoma-ai/tokonoma-setup/main/bin/create-role-example
chmod +x tokonoma-setup
less tokonoma-setup   # review before running
# Set CLUSTER and REGION. Add the flags below for your deployment.
./tokonoma-setup --cluster "$CLUSTER" --region "$REGION"
```

Use the agreed EKS cluster name (up to 28 characters) and AWS region.
The script prompts for the cluster and region if you omit them.
It uses `AWS_REGION` or `AWS_DEFAULT_REGION` if set.

The script installs one scoped inline policy, `TokonomaDeploymentSupport`.
It uses the account, region, resource names and the `Cluster` tag to limit
access. Use the customer ID as the cluster name. Keep the default bucket names.

- For public MCP, add `--domain "$MCP_DOMAIN" --zone-id "$ZONE_ID"` with the
  public hostname and hosted zone ID. This includes identity provider setup.
  For private MCP, add `--irsa` for telemetry, attachments or the AWS Load
  Balancer Controller. PrivateLink requires telemetry.
- Add `--cognito` if you set `enable_cognito = true`.
- `--strict` gives the same policy as the default.
- `--ip <cidr>` limits new sessions and direct requests to the source range.
  AWS can forward requests for the session without the original address.
  Ask Tokonoma for its current range.
- `--remove-ip` removes the limit. Updates keep it if you omit both IP flags.

Repeat the cluster, region and feature flags on each update.
Keep both DNS flags until Terraform removes the certificate and DNS records.
The script stops before changes if it finds unexpected trust, policies or a permissions
boundary. Before an update, it closes trust and reads back the policy.
The script verifies the inline policy, removes any legacy
`PowerUserAccess` and `IAMFullAccess` attachments, and opens trust last.
Allow time for AWS to apply the change.
Save the role ARN. If setup fails, retry with the same flags. Before a
handoff, revoke active sessions or wait for them to expire.

**Encryption keys.** Reserve `alias/eks/<cluster>` for the cluster key.
The role can set the platform tags on other AWS Key Management Service
(KMS) keys in the region. These tags do not give the role control of a
key. The role policy uses the exact alias for key management.

By default, the new key policy lets the Terraform caller enable rotation
and attach the first alias. If you set `cluster_admin_principal_arns`,
include the Terraform role. Without key administrator access, setup can
stop before Terraform attaches the alias. The caller also needs key
access after Terraform removes the alias during deletion.

**Service accounts.** By default, Terraform skips the IAM OpenID Connect
(OIDC) provider. It enables IAM roles for service accounts (IRSA) when
telemetry, attachments or the load balancer controller need them. A public
domain or PrivateLink installs the controller. The EBS storage driver uses
Pod Identity.

**Before an upgrade**, check for other roles that trust the cluster's OIDC
provider. If no platform feature needs IRSA, the next apply deletes the
provider. Those roles will lose access. Move them to another identity
mechanism before you apply.

**Optional tagging risk.** Use these flags only in a dedicated AWS account.
They let the role set the first tags at creation on EKS OIDC providers
(`--irsa` or `--domain`), Cognito user pools (`--cognito`) and AWS Certificate
Manager (ACM) certificates (`--domain`). In a shared account, the role can
also tag unrelated resources of these types that lack a `Cluster` tag.
It can then read Cognito app client secrets or delete resources.
The hostname limits new certificate requests only.

Terraform leaves the default security group, route table and network
access list unmanaged. In a new VPC, the default group allows all outbound
traffic and inbound traffic from other members of the group.

### Workload role trust boundary

The deployment role can create and update workload roles and their policies.
This includes all `workers-eks-node-group-*` roles in the account.
Anyone who holds the deployment role can give workloads broader permissions,
including administrator access. If you need strict isolation, run Terraform
yourself with the [self-managed setup](getting-started.md) or use a dedicated
AWS account.

### Offboarding

Stop senders. If you use PrivateLink, remove all consumer endpoints first.
Have Tokonoma destroy the platform. Run this command last to revoke access
and delete the deployment role.

```bash
./tokonoma-setup --revoke
```

The script closes trust and checks it before it removes policies. It deletes
the role last. If it cannot confirm that trust is closed, it keeps the
policies. If cleanup fails later, trust stays closed. Check the reported
state, fix the error and run `--revoke` again. Review active sessions,
workload roles and direct grants separately.

## Step 3 — Reply to your Tokonoma contact

Send the following over the out-of-band channel:

| Item | Example |
|---|---|
| Role ARN | `arn:aws:iam::123456789012:role/TokonomaDeploymentAccess` |
| External ID | `a3f8c1d2e4b5f6a7…` (from Step 1) |
| AWS account ID | `123456789012` |
| AWS region | `us-east-1` |
| MCP domain (public MCP only) | `mcp.your-company.com` |
| Route 53 hosted zone ID (public MCP only) | `Z1234567890ABCDE` |
| Apps account ID (PrivateLink only) | `123456789012` (often same as above) |

Optional: if you want Tokonoma's OTel collector inside your cluster to scope log collection to specific Kubernetes namespaces in the apps you'll be ingesting from later, send that list. Omit to collect everything.

Agree on authentication with Tokonoma before publishing the MCP endpoint.
For single sign-on, confirm the hostname with your operator. You create
and assign the SAML app in
[Google Workspace](https://github.com/tokonoma-ai/tokonoma-docs/blob/main/references/google-saml.md)
or [Okta](https://github.com/tokonoma-ai/tokonoma-docs/blob/main/references/okta-saml.md).
Tokonoma applies the settings and signing certificates.

For single sign-on, include these details in your reply to the operator.

- Identity provider (IdP) entity ID and single sign-on (SSO) URL
- IdP signing certificates
- Allowed email domains
- Service provider (SP) entity ID and hostname
- Google group or customer-ID attribute mappings, if used

## Step 4 — Tokonoma provisions the cluster

We run `terraform apply` on our side using the cross-account role. Takes ~20 minutes. We'll send you back:

- **Public MCP only.** We send the MCP URL (`https://${TOKO_MCP_DOMAIN}/mcp/`).
  For private MCP, agree on the access method and URL with Tokonoma.
- **Cognito only.** We send the client ID and secret.
- **PrivateLink only.** We send the ingest endpoint service name for Step 5.

## Step 5 — Apply the ingest-consumer module on your side

Skip this step if you do not use PrivateLink. Otherwise, copy
[the ingest-consumer example](../examples/aws/ingest-consumer-only/main.tf).
Edit the `locals { }` block and apply the module.

```hcl
locals {
  aws_region   = "us-west-2"
  private_zone = "tokonoma.internal"

  apps_vpc_id             = "vpc-xxxxxxxx"
  apps_private_subnet_ids = ["subnet-xxxxxxxx", "subnet-xxxxxxxx"]
  tokonoma_service_name   = "com.amazonaws.vpce.us-west-2.vpce-svc-xxxxx"  # from Step 4
}
```

Apply creates an Interface VPC endpoint pointing at the Tokonoma cluster's PrivateLink service. Your apps reach the indexer at `module.tokonoma_ingest.otel_exporter_endpoint` (port 7281, OTLP gRPC).

## Step 6 — Connect your AI tools

Use the URL from Step 4 in place of the example URL.

### Codex

```bash
codex mcp add --url https://mcp.your-company.com/mcp/ toko-mcp
```

### Claude Code

```bash
claude mcp add --transport http toko-mcp https://mcp.your-company.com/mcp/
```

### Cursor / other MCP clients

Add to your MCP configuration (`~/.cursor/mcp.json` or your tool's equivalent):

```json
{
  "mcpServers": {
    "toko-mcp": {
      "url": "https://mcp.your-company.com/mcp/"
    }
  }
}
```

If you opted into Cognito, enter the client ID and secret from step 4 when prompted. Otherwise use the sign-in method you agreed on with Tokonoma.

## Step 7 — Point your apps' OTel collectors at the ingest endpoint

Skip this step if you do not use PrivateLink. Otherwise, send logs and traces
to the endpoint from Step 5 over OTLP gRPC on port 7281.

```yaml
exporters:
  otlp:
    endpoint: dns:///ingest.tokonoma.internal:7281    # or the raw VPCE DNS
    tls:
      insecure: true   # PrivateLink — traffic stays inside AWS
```

Tokonoma's OTel collector fans logs to `${customer}-logs` and traces to `${customer}-traces` in Quickwit, both readable via the Grafana datasource Tokonoma sets up for you.

## Appendix: Dedicated AWS subaccount

If you use AWS Organizations, deploying Tokonoma into a dedicated subaccount:
- Bounds the blast radius of the role you create in Step 2
- Makes teardown a single `close-account` call
- Gives you clean per-Tokonoma cost attribution

From your AWS Organizations management account:

```bash
aws organizations create-account \
  --email aws-tokonoma@your-company.com \
  --account-name "Tokonoma" \
  --role-name OrganizationAccountAccessRole \
  --iam-user-access-to-billing ALLOW

# Poll until State=SUCCEEDED:
aws organizations describe-create-account-status \
  --create-account-request-id <CreateAccountRequestId> \
  --query 'CreateAccountStatus.[State,AccountId,FailureReason]' \
  --output text
```

Assume into the new subaccount:

```bash
CREDS=$(aws sts assume-role \
  --role-arn "arn:aws:iam::<SUBACCOUNT_ID>:role/OrganizationAccountAccessRole" \
  --role-session-name tokonoma-setup \
  --query 'Credentials.[AccessKeyId,SecretAccessKey,SessionToken]' \
  --output text)

export AWS_ACCESS_KEY_ID=$(echo "$CREDS" | awk '{print $1}')
export AWS_SECRET_ACCESS_KEY=$(echo "$CREDS" | awk '{print $2}')
export AWS_SESSION_TOKEN=$(echo "$CREDS" | awk '{print $3}')

aws sts get-caller-identity   # verify
```

Then proceed with Step 1 against the new subaccount.
