# tokonoma-setup

Infrastructure to deploy Tokonoma into your AWS account. This README
walks through the **self-managed** path: what gets deployed, what it
costs, and the steps you'll follow.

> [!NOTE]
> **Tokonoma-operated BYOC**
>
> If Tokonoma is operating the cluster on your behalf via cross-account
> access, the setup script installs one scoped inline policy by default.
> Follow
> [docs/byoc-customer-setup.md](docs/byoc-customer-setup.md). The rest
> of this README is for self-managed deployments where you apply the
> platform module yourself.

**Self-managed setup takes around 60 to 90 minutes end-to-end.**

Estimate excludes deploying your application logs OTel collectors,
delegating a domain to Route53, securing deploy permissions, and the
like.

> **Before upgrading to v0.18.0**, set `enable_cognito = true` to keep
> Cognito and `enable_telemetry = true` to keep the index bucket and its
> contents. Terraform deletes disabled resources. Without a public domain
> or PrivateLink, set `enable_lb_controller = true` to keep the controller.

## AI-assisted onboarding

If you use Codex, Cursor, or Claude Code, this repo bundles skills that walk
through the deployment with you. They auto-discover when you open the
repo:

- Codex: [.agents/skills/tokonoma-onboarding/](.agents/skills/tokonoma-onboarding/)
- Cursor: [.cursor/skills/tokonoma-onboarding/](.cursor/skills/tokonoma-onboarding/)
- Claude Code: [.claude/skills/tokonoma-onboarding/](.claude/skills/tokonoma-onboarding/)

Ask your AI to help you deploy Tokonoma, and it picks up the skill.

## What gets deployed

By default, Terraform creates a VPC (`10.64.0.0/16`, three zones, one NAT
gateway and an S3 gateway endpoint), an EKS cluster with one `m7g.xlarge`
worker, core add-ons, the `tokonoma` namespace and a `gp3` StorageClass.
`bin/deploy` installs toko-mcp, PostgreSQL and Ollama in memory-only mode.

To use your own VPC and private subnets, see the
[network requirements](modules/aws/platform/README.md#use-an-existing-vpc)
and [three-zone example](examples/aws/existing-vpc/main.tf).

| Platform option | Default | What it adds |
| --- | --- | --- |
| `enable_cognito` | `false` | A user pool and OAuth client for MCP. |
| `enable_telemetry` | `false` | An S3 index bucket and access for Quickwit. Required for PrivateLink ingest. |
| `enable_lb_controller` | `false` | The AWS Load Balancer Controller. A public domain or PrivateLink installs it automatically. |

Memory attachments have a separate opt-in, `attachments_enabled = true`.
Only telemetry or attachments create the `tokonoma-sa` service account.

## What it may cost

These monthly estimates assume telemetry and on-demand pricing in
us-west-2. See [docs/costs.md](docs/costs.md) for the breakdown.

| Ingest volume | Peered, same-AZ | PrivateLink |
| --- | --- | --- |
| ≤ 500 GB/day | $340/mo | $625/mo |
| 1 TB/day | $550/mo | $1,080/mo |

The 1 TB/day row assumes `node_type = m7g.2xlarge` with
`indexer.replicaCount` raised in your Quickwit values overlay —
ingestion throughput scales with indexer replicas.

The peering vs PrivateLink delta is almost entirely AWS networking
fees (NLB LCUs plus $0.01/GB processed). VPC peering is free intra-AZ;
choose peering when apps and cluster share an AWS account with
non-overlapping CIDRs, and PrivateLink for cross-account, overlapping
CIDR, or many-VPC scenarios.

Levers that change the bill: `node_type`, `nodes_max`, `node_az_count`,
index retention (defaults to 30 days), and Compute Savings Plans
(typically reduce on-demand EC2 by 30 to 40%).

## Steps to manually deploy

1. **Prereqs.**

   On the apply host:
   - Terraform `>= 1.9` (not 1.15.0, which fails to initialize the module)
   - AWS CLI v2 authenticated to your target account
   - `kubectl`
   - `helm >= 3.8`
   - `openssl`
   - `python3`

   In the AWS account, permissions for:
   - VPC creation for a new network, or subnet reads for an existing VPC
   - EKS and its security groups
   - IAM
   - S3 buckets (telemetry or attachments only)
   - Cognito (only if enabled)
   - ACM
   - Route 53 (for the `toko-mcp` record and ACM DNS validation)

   An admin role is fine for a first deploy.
2. **Identify the cross-VPC connectivity you'll use.**

   For [memory-only mode](#memory-only-mode), skip this step.

   Peering is cheaper at high ingest; use PrivateLink for
   cross-account, overlapping CIDRs, or many apps VPCs. The rest of
   this walkthrough uses PrivateLink, which these modules provision
   end-to-end. If you're peering, you'll need to set up the peering
   connection yourself today (turnkey support is on the roadmap); the
   platform apply and workload install below still apply. See
   [docs/topologies.md](docs/topologies.md).
3. **Apply the platform module.**

   Clone this repo and copy the example into a sibling working
   directory:
   ```sh
   git clone git@github.com:tokonoma-ai/tokonoma-setup.git
   mkdir -p infra/tokonoma
   cp tokonoma-setup/examples/aws/self-managed/main.tf infra/tokonoma/
   cd infra/tokonoma
   ```

   Now **edit `main.tf`** and set:
   - `customer` (a short alphanumeric identifier for the cluster and any
     S3 buckets, whose names must be globally unique)
   - `aws_region`
   - `enable_telemetry = true` for Quickwit log and trace indexing
   - For public MCP, [configure authentication before opening ingress](docs/getting-started.md#7-optional-expose-the-toko-mcp-api-publicly).
     A domain alone leaves the default provider set to `none`.
   - `privatelink_enabled = true` only for telemetry over PrivateLink
     - if `true`, also uncomment `privatelink_allowed_principals` and
       set it to `["arn:aws:iam::<your-apps-account-id>:root"]` so
       your apps account is authorized to create the consumer
       endpoint

   Then apply:
   ```sh
   terraform init && terraform apply
   ```

   First apply takes 15 to 25 minutes.
4. **Install the workloads.**

   From the cloned repo, run `bin/deploy` against the working directory
   from step 3:
   ```sh
   cd ../../tokonoma-setup
   ./bin/deploy --from-tf=../infra/tokonoma
   ```

   This installs toko-mcp, PostgreSQL and Ollama via Helm. An index
   bucket enables Quickwit.
   About 10 minutes on first run; re-runs are idempotent. The chart's
   self-monitoring OTel collector, Prometheus and Grafana are off by
   default; see [docs/getting-started.md](docs/getting-started.md#6-install-the-workloads)
   to turn them on.
5. **Connect apps VPC to cluster VPC.**

   Skip this step and the collector setup in step 6 for memory-only mode.

   **For peering**: set up a VPC peering connection between your apps
   VPC and the cluster VPC, accept it, and add route table entries on
   both sides. This happens outside these modules today. See
   [docs/getting-started.md#option-a-vpc-peering-recommended-for-self-managed](docs/getting-started.md#option-a-vpc-peering-recommended-for-self-managed)
   for the requirements (CIDR coordination, AZ pinning) and the
   matching OTel collector config.

   **For PrivateLink**, copy the ingest-consumer example into a sibling
   working directory:
   ```sh
   cd ..   # back to the parent that holds tokonoma-setup/ and infra/
   mkdir -p infra/tokonoma-ingest
   cp tokonoma-setup/examples/aws/ingest-consumer-only/main.tf infra/tokonoma-ingest/
   cd infra/tokonoma-ingest
   ```

   Now **edit `main.tf`** and set the values in the `locals { }` block at
   the top:
   - `apps_vpc_id` and `apps_private_subnet_ids` for your apps VPC
   - `tokonoma_service_name` to the value of
     `terraform output -raw ingest_vpc_endpoint_service_name` from
     step 3's working directory

   Then apply:
   ```sh
   terraform init && terraform apply
   ```

   Your apps' OTel collectors then point at
   `module.tokonoma_ingest.otel_exporter_endpoint` (port 7281, OTLP
   gRPC, `tls.insecure: true`).
6. **Connect your apps and AI tools.**

   **Apps' OTel collector** ships logs and traces to the indexer. The
   endpoint depends on the connectivity you set up in step 5:

   ```yaml
   exporters:
     otlp:
       # Peering: cluster-internal DNS, requires DNS resolution from
       # your apps VPC into the cluster VPC (e.g. Route53 Resolver
       # outbound endpoint).
       endpoint: dns:///toko-indexer.tokonoma.svc.cluster.local:7281
       # PrivateLink: use the otel_exporter_endpoint output from
       # step 5 (e.g. ingest.tokonoma.internal:7281).
       # endpoint: dns:///<otel_exporter_endpoint>
       tls:
         insecure: true
   ```

   **AI tools with Cognito**. Follow these steps only if you enabled
   Cognito and configured a public MCP domain. Read the URL and OAuth
   credentials from your step 3 working directory.
   ```sh
   terraform output -raw toko_mcp_url
   terraform output -raw cognito_default_client_id
   terraform output -raw cognito_default_client_secret
   ```

   For Codex:
   ```sh
   codex mcp add --url "$(terraform output -raw toko_mcp_url)" toko-mcp
   ```

   For Claude Code:
   ```sh
   claude mcp add --transport http toko-mcp $(terraform output -raw toko_mcp_url)
   ```

   For Cursor, add to `~/.cursor/mcp.json`:
   ```json
   {
     "mcpServers": {
       "toko-mcp": { "url": "<toko_mcp_url from above>" }
     }
   }
   ```

   On first use the AI tool discovers the OAuth endpoint from the MCP
   URL and prompts for the Cognito Client ID and Secret. Tokens are
   short-lived and refreshed automatically.

Full walkthrough with troubleshooting and optional add-ons:
[docs/getting-started.md](docs/getting-started.md).

## Memory-only mode

Without an index bucket, `bin/render` and `bin/deploy --from-tf=...`
select memory-only mode. Quickwit and telemetry tools stay off. No
peering or PrivateLink is needed.

To add telemetry later, apply `enable_telemetry = true` and rerun
`./bin/deploy --from-tf=../infra/tokonoma`. Use `--telemetry` to fail
if the bucket is missing, or `--memory-only` to skip Quickwit while
keeping the bucket.

## Versioning

Tagged SemVer (`v0.1.0`, `v0.2.0`, ...). Pin two versions in your root
module:

```hcl
module "tokonoma" {
  source = "git::git@github.com:tokonoma-ai/tokonoma-setup.git//modules/aws/platform?ref=v0.19.0" # x-release-please-version

  tokonoma_chart_version = "0.50.0"
  # ...
}
```

`?ref=vX.Y.Z` pins this Terraform module; `tokonoma_chart_version` pins the
all-in-one [`tokonoma` Helm chart](https://gallery.ecr.aws/tokonoma/charts/tokonoma)
that [bin/deploy](bin/deploy) installs. The two bump independently.

For a chart-only update: edit `tokonoma_chart_version`, run `terraform apply`
(a no-op for AWS resources; refreshes the `tokonoma_chart_version` output that
`bin/deploy` reads), then `./bin/deploy --from-tf=...`. Or skip the apply and
pass `--chart-version=X.Y.Z` directly to `bin/deploy`.

## Tearing down

```sh
terraform destroy
```

The module ships a `when = destroy` provisioner that patches PV reclaim
policies and deletes the `tokonoma`-namespace PVCs before the cluster
goes away, so EBS volumes don't orphan. It's enabled by default
(`auto_cleanup_tokonoma_pvcs_on_destroy = true`).

To preserve stateful data — e.g. snapshot the volumes before destroy —
set `auto_cleanup_tokonoma_pvcs_on_destroy = false` and run the cleanup
yourself. See
[docs/getting-started.md#tearing-down](docs/getting-started.md#tearing-down).
