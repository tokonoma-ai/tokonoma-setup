# Setting up Tokonoma in your AWS account (Tokonoma-operated BYOC)

You're reading this because you've chosen the **Tokonoma-operated BYOC** topology — the cluster runs in *your* AWS account, but Tokonoma operates it on your behalf via cross-account `assume_role`. Your data never leaves your infrastructure.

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
- **Quickwit** — log and trace indexing and search, backed by an S3 bucket you own
- **toko-mcp** — the MCP server your AI tools connect to, exposed via HTTPS on a domain you control
- **OpenTelemetry Collector** — collects logs from the Tokonoma platform itself
- **PostgreSQL, Ollama, Prometheus, Grafana** — supporting infrastructure (Quickwit metastore, embedding model, monitoring)
- **Optional Cognito user pool** for MCP OAuth. Cognito is off by default. Ask Tokonoma to set `enable_cognito = true` for `client_credentials`.

Connected to your apps' VPC over **AWS PrivateLink** (no public endpoint, no TLS to manage on your side, traffic stays inside AWS). On your side you apply the small [`ingest-consumer`](../modules/aws/ingest-consumer/) module against the service name we hand you — see Step 5.

## Before you start

1. **An AWS account dedicated to Tokonoma.** Strongly recommended (see [appendix](#appendix-dedicated-aws-subaccount)) but not required. You'll need IAM permissions to create roles in this account.
2. **AWS CLI v2** authenticated to that account.
3. **A domain name you control** for the MCP endpoint (e.g. `mcp.your-company.com`) and a **Route53 hosted zone** that serves it. Tokonoma creates the DNS record; you just need the zone to exist.
4. **Apps account ID** — the AWS account where your applications run. May be the same as the dedicated account, or a separate account in the same AWS Organization. PrivateLink works across accounts.

## Step 1 — Generate an External ID

The External ID is a shared secret that prevents third parties who happen to know your role ARN from tricking Tokonoma into assuming the role. Tokonoma must supply it on every `AssumeRole` call, and your role's trust policy verifies it.

```bash
export EXTERNAL_ID=$(openssl rand -hex 16)
echo "$EXTERNAL_ID"
# Save this — you'll send it to Tokonoma alongside the role ARN.
```

Treat it like a password: only you and Tokonoma should ever see it, and share it through an out-of-band channel (encrypted email, password manager share — not a public API or shared Slack).

## Step 2 — Create the cross-account role

Download and inspect [`bin/create-role-example`](../bin/create-role-example) — it provisions an IAM role called `TokonomaDeploymentAccess` whose trust policy allows only Tokonoma's AWS account (`853962316687`), conditioned on your External ID.

```bash
curl -fsSL -o tokonoma-setup \
  https://raw.githubusercontent.com/tokonoma-ai/tokonoma-setup/main/bin/create-role-example
chmod +x tokonoma-setup
less tokonoma-setup   # review before running
EXTERNAL_ID=$EXTERNAL_ID ./tokonoma-setup
```

By default the role gets `PowerUserAccess` + `IAMFullAccess` — broad but still excludes account-level IAM user/password/billing management. If you'd rather use a least-privilege policy, run with `--strict`:

```bash
EXTERNAL_ID=$EXTERNAL_ID ./tokonoma-setup --strict
```

That attaches a granular inline policy scoped to exactly the AWS actions Tokonoma's setup and operations use (EKS, EC2/VPC, IAM for IRSA and OIDC provider, CloudFormation for eksctl, S3, ACM, Route53, Cognito, AutoScaling, ELB, Logs, KMS). You can review the policy at the top of the script before running.

Optionally lock the role to Tokonoma's egress IP (ask us for the current CIDR):

```bash
EXTERNAL_ID=$EXTERNAL_ID ./tokonoma-setup --strict --ip <tokonoma-egress-cidr>
```

The script prints the **role ARN** at the end. Save it.

### Offboarding

When you're done with Tokonoma, revoke access:

```bash
./tokonoma-setup --revoke
```

Detaches the policies and deletes the role. Tokonoma immediately loses all access to the account.

## Step 3 — Reply to your Tokonoma contact

Send the following over the out-of-band channel:

| Item | Example |
|---|---|
| Role ARN | `arn:aws:iam::123456789012:role/TokonomaDeploymentAccess` |
| External ID | `a3f8c1d2e4b5f6a7…` (from Step 1) |
| AWS account ID | `123456789012` |
| AWS region | `us-east-1` |
| MCP domain | `mcp.your-company.com` |
| Route53 hosted zone ID | `Z1234567890ABCDE` |
| Apps account ID | `123456789012` (often same as above) |

Optional: if you want Tokonoma's OTel collector inside your cluster to scope log collection to specific Kubernetes namespaces in the apps you'll be ingesting from later, send that list. Omit to collect everything.

Agree on authentication with Tokonoma before publishing the MCP endpoint.
For single sign-on, confirm the hostname with your operator. You create
and assign the SAML app in
[Google Workspace](https://github.com/tokonoma-ai/tokonoma-docs/blob/main/references/google-saml.md)
or [Okta](https://github.com/tokonoma-ai/tokonoma-docs/blob/main/references/okta-saml.md).
Tokonoma applies the settings and signing certificates.

Include these details in your reply to the operator.

- Identity provider (IdP) entity ID and single sign-on (SSO) URL
- IdP signing certificates
- Allowed email domains
- Service provider (SP) entity ID and hostname
- Google group or customer-ID attribute mappings, if used

## Step 4 — Tokonoma provisions the cluster

We run `terraform apply` on our side using the cross-account role. Takes ~20 minutes. We'll send you back:

- **MCP server URL** — `https://${TOKO_MCP_DOMAIN}/mcp/`
- **Cognito client ID and secret** only if Tokonoma enabled Cognito
- **Ingest VPC endpoint service name** — looks like `com.amazonaws.vpce.us-west-2.vpce-svc-…`. You plug this into Step 5.

## Step 5 — Apply the ingest-consumer module on your side

This is the one piece of Terraform you run yourself. Copy [examples/aws/ingest-consumer-only/main.tf](../examples/aws/ingest-consumer-only/main.tf), edit the `locals { }` block at the top, and apply:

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

Send logs and traces (OTLP gRPC, port 7281) to the endpoint output from Step 5:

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
