# Getting started

The default self-managed deployment runs in memory-only mode. Terraform
creates a VPC, EKS with core add-ons, the `tokonoma` namespace and a `gp3`
StorageClass. For an existing cluster, [check the upgrade settings](#upgrading)
before applying.

## 1. Prerequisites

On the machine you'll run `terraform apply` from:

- Terraform `>= 1.9.0` (not 1.15.0, which fails to initialize the module)
- AWS CLI v2, authenticated for the target account (`aws sts get-caller-identity`
  should return the account you intend to deploy into)
- `kubectl` on `PATH` — required by `bin/deploy` (workload install, see step 6)
  and by the platform module on destroy (the
  `auto_cleanup_tokonoma_pvcs_on_destroy` hook, on by default, deletes
  `tokonoma`-namespace PVCs before the cluster is torn down). Also used
  by the module during apply when `privatelink_enabled = true` to wait
  for the ingest NLB

In the AWS account itself:

- Permissions to create EKS clusters, security groups and IAM roles.
  For a new network, add VPC creation permissions. For an
  [existing VPC](../modules/aws/platform/README.md#use-an-existing-vpc),
  allow `ec2:DescribeSubnets`. Add S3 bucket
  permissions for telemetry or attachments, Cognito if enabled, ACM and
  Route53 for public MCP, and VPC endpoint services for PrivateLink.

## 2. Pick a topology

Skip to step 3 for memory-only mode. For self-managed telemetry in one
AWS account, we recommend **peered VPCs** to reduce ingest costs.

| Topology | When to use | What you apply | PrivateLink |
| --- | --- | --- | --- |
| Self-managed, peered VPCs *(recommended)* | Apps and cluster in the same account, non-overlapping CIDRs | `platform` only (you set up the peering connection separately) | Off |
| Self-managed, PrivateLink | Apps in a different account, overlapping CIDRs, or many app-VPCs fanning into one cluster | `platform` and `ingest-consumer` | On |
| Tokonoma-operated BYOC | You want Tokonoma to run the cluster for you via cross-account access | `ingest-consumer` only (Tokonoma applies `platform`) | On |

If you picked **Tokonoma-operated BYOC**, the rest of this doc is mostly
background, since you only run the small `ingest-consumer` piece on your
side. Skip to [byoc-customer-setup.md](byoc-customer-setup.md) for the
abridged BYOC walkthrough (External ID generation, the cross-account
role, and what to send Tokonoma). The script uses a scoped inline policy
by default. You can add `--ip` to limit access by source address.

Detailed diagrams and the decision tree live in
[topologies.md](topologies.md); cost line items are in
[costs.md](costs.md).

## 3. Create a root module

For an existing VPC, replace the IDs in the [private subnet example](../examples/aws/existing-vpc/main.tf).
It uses a local module path. Run Terraform in `examples/aws/existing-vpc`
in this checkout, including steps 4 and 5.
Use your pipeline role. The cross-account `bin/create-role-example` script
also grants permissions to create a VPC and its network resources.

For a new VPC, pick a directory outside this repo (e.g. `infra/tokonoma/`).
Create a `main.tf`. Copy
[examples/aws/self-managed/main.tf](../examples/aws/self-managed/main.tf)
as a starting point. `enable_cognito`, `enable_telemetry` and
`enable_lb_controller` all default to `false`. A public domain or
PrivateLink installs the AWS Load Balancer Controller automatically.
For PrivateLink, enable both telemetry and PrivateLink before applying
the platform. See [step 8](#option-b-privatelink) for the settings.

```hcl
terraform {
  required_version = ">= 1.9.0"
}

locals {
  # Edit these for your deployment.
  customer   = "acme"      # short identifier; drives cluster name + S3 bucket name
  aws_region = "us-west-2"
}

provider "aws" {
  region = local.aws_region
}

module "tokonoma" {
  source = "git::git@github.com:tokonoma-ai/tokonoma-setup.git//modules/aws/platform?ref=v0.19.0" # x-release-please-version

  customer               = local.customer
  aws_region             = local.aws_region
  tokonoma_chart_version = "0.50.0"    # all-in-one tokonoma chart pin; bin/deploy reads this from the matching tf output
  # attachments_enabled  = true       # S3 bucket for toko-mcp memory attachments; off by default
  # enable_cognito       = true       # Optional OAuth client for MCP, off by default
  # enable_telemetry     = true       # Quickwit index bucket and access
  # enable_lb_controller = true       # Install even without a domain or PrivateLink
}

# bin/render --from-tf=<dir> reads these to render the chart values overlay.
output "customer"               { value = module.tokonoma.customer }
output "cluster_name"           { value = module.tokonoma.cluster_name }
output "cluster_region"         { value = module.tokonoma.cluster_region }
output "s3_bucket"              { value = module.tokonoma.s3_bucket }
output "attachments_bucket"     { value = module.tokonoma.attachments_bucket }
output "namespace"              { value = module.tokonoma.namespace }
output "tokonoma_chart_version" { value = module.tokonoma.tokonoma_chart_version }
output "toko_mcp_url"           { value = module.tokonoma.toko_mcp_url }
output "cognito_user_pool_id"   { value = module.tokonoma.cognito_user_pool_id }
output "cognito_domain_prefix"  { value = module.tokonoma.cognito_domain_prefix }
output "google_saml_config"     { value = module.tokonoma.google_saml_config }
output "google_saml_acs_url"    { value = module.tokonoma.google_saml_acs_url }
output "google_saml_sp_entity_id" {
  value = module.tokonoma.google_saml_sp_entity_id
}
output "kubeconfig_command"     { value = module.tokonoma.kubeconfig_command }
```

Pin to a tagged release (`?ref=vX.Y.Z`). `main` is not a stable interface.

### Optional: configure remote state

Local state is fine for a first apply. For shared use, add a backend block to
`main.tf` *before* the first `terraform init` — switching backends later
requires a state migration.

```hcl
terraform {
  backend "s3" {
    bucket = "your-tfstate-bucket"
    key    = "tokonoma/acme.tfstate"
    region = "us-west-2"
  }
}
```

## 4. Apply

```sh
terraform init
terraform apply
```

First apply takes 15–25 minutes — most of it is the EKS control plane and the
managed node group coming up.

## 5. Verify the cluster

The `kubeconfig_command` output is a ready-to-run `aws eks update-kubeconfig`
invocation:

```sh
$(terraform output -raw kubeconfig_command) &&
  kubectl get nodes &&
  kubectl get ns tokonoma
```

You should see one node `Ready` and the `tokonoma` namespace present. The
namespace is empty at this point — workload installation happens in the next
step.

## 6. Install the workloads

After Terraform creates the infrastructure, `bin/deploy` installs
`toko-mcp`, PostgreSQL and Ollama from the
[`tokonoma` Helm chart](https://gallery.ecr.aws/tokonoma/charts/tokonoma).
An index bucket enables Quickwit. The self-monitoring OTel collector,
Prometheus and Grafana are off by default. To install them, put this
in the `tokonoma.values.yaml` you pass with `--values-overrides-dir` (Grafana
needs amd64 nodes):

```yaml
otelCollector:
  enabled: true
prometheus:
  enabled: true
grafana:
  enabled: true
```

Two scripts install it:

- `bin/render` reads Terraform outputs and writes `tokonoma.values.yaml` and
  `manifest.json` in `config/`. If `--values-overrides-dir` contains
  `tokonoma.values.yaml`, it copies that file to `config/tokonoma.overlay.yaml`.
  To deploy from another machine, check these files for secrets and commit
  them to your deployment repo, including the overlay when present.
- `bin/deploy` reads `manifest.json`, fetches cluster credentials into a
  temporary kubeconfig (your `~/.kube/config` and current context are left
  alone), and `helm upgrade --install`s the chart. It can run `bin/render` for
  you.

Prerequisites on the apply host: `kubectl`, `helm` (v3.8+ for OCI), and `aws`.

### One-shot

Run `bin/deploy` and `bin/render` from the repository root. For the existing
VPC example, use this command and keep the same `--from-tf` path wherever
steps 6 and 7 show `../infra/tokonoma`.

```sh
./bin/deploy --from-tf=examples/aws/existing-vpc
```

For a new VPC in the sibling directory from step 3, run

```sh
./bin/deploy --from-tf=../infra/tokonoma
```

This renders `./config` from Terraform outputs and installs the chart.
Re-running the command upgrades the release.

### Two-step (inspect, then apply)

```sh
./bin/render --from-tf=../infra/tokonoma   # writes ./config/tokonoma.values.yaml, prints the helm command
less config/tokonoma.values.yaml            # review
./bin/deploy                                # applies ./config
```

`bin/render` also prints the exact `helm upgrade --install` command, so you can
skip `bin/deploy` and run helm yourself.

### Memory-only

```sh
./bin/deploy --from-tf=../infra/tokonoma --memory-only
```

When `s3_bucket` is missing, null or empty, both scripts select memory-only
mode automatically. The flag forces this mode even with a bucket. Memory
attachments work independently.

To add telemetry later, set `enable_telemetry = true`, run `terraform apply`
and rerun `bin/deploy --from-tf=../infra/tokonoma --telemetry`. The
`--telemetry` flag requires an index bucket from `--s3-bucket`,
`S3_BUCKET` or Terraform, in that order.

### Per-cluster overrides

Pass a directory containing `tokonoma.values.yaml` with
`--values-overrides-dir=<dir>`. Helm applies `tokonoma.overlay.yaml` last,
including any copy left in a reused config directory. Keep `telemetryPlatform`
out of the overlay so the deployed mode matches `manifest.json`.
For example, increase indexer replicas when you size up the node.

```yaml
# overrides/tokonoma.values.yaml
quickwit:
  indexer:
    replicaCount: 2
```

### Operating someone else's cluster (BYOC / demo)

Render into another repo's tree, commit there, apply from a `tokonoma-setup`
clone:

```sh
./bin/render --from-tf=../deployments/acme/infra \
             --out=../deployments/acme/config
# later, from a tokonoma-setup clone:
./bin/deploy --config=../deployments/acme/config
```

### Flags

`bin/deploy` forwards render flags to `bin/render` when present, then applies.

| Flag | Effect |
| --- | --- |
| `--from-tf=<dir>` | Read customer, region, buckets, namespace, Cognito, domain, and chart version from that terraform state. |
| `--memory-only` | Skip the telemetry stack (`telemetryPlatform=false`). |
| `--telemetry` | Require an index bucket. Cannot be combined with `--memory-only`. |
| `--chart-version=<v>` | Override the chart version (default: the `tokonoma_chart_version` tf output). |
| `--mcp-image-tag=<tag>` | Override just the `toko-mcp` image tag (hotfix), without bumping the chart. |
| `--mcp-domain=<domain>` | Public MCP hostname. Defaults to the host in `toko_mcp_url` with `--from-tf`. Cognito also requires a user pool. |
| `--storage-class=<class>` | PVC StorageClass for all stateful components. Default `gp3` (the module creates it). |
| `--values-overrides-dir=<dir>` | Extra `tokonoma.values.yaml` overlay, applied last. |
| `--out=<dir>` *(render)* / `--config=<dir>` *(deploy)* | Where the config is written / read. Default `./config`. |
| `--customer=`, `--cluster=`, `--region=` | Override individual TF outputs. |
| `--skip-namespace-check` *(deploy)* | Skip the pre-flight that the target namespace exists. |

Alerting is off by default (the bundled Prometheus ships no receiver). To wire
alerts, add a Prometheus alertmanager receiver via `--values-overrides-dir`.

## 7. Optional: expose the toko-mcp API publicly

**Secure MCP before exposing it.** Terraform creates public ingress even when
Cognito is disabled (the default). Without a pool, `bin/render` omits
`mcp.auth.cognito` and sets `mcp.auth.provider` to `none`. Terraform,
`bin/render` and `bin/deploy` warn but continue. Verify another authentication
method if you leave Cognito off.

For a new cluster using Cognito, set these values before step 4.

```hcl
enable_cognito  = true
toko_mcp_domain = "mcp.acme.example.com"
hosted_zone_id  = "Z0123456789ABCDEFGHIJ"  # Route53 zone you control
```

For an existing internal service, applying the domain settings first would
publish the running service before Helm configures authentication.

1. Apply `enable_cognito = true` with both domain settings unset.
2. Run `./bin/deploy --from-tf=../infra/tokonoma --mcp-domain=mcp.acme.example.com`
   with your Terraform directory and planned hostname.
3. Verify that MCP rejects unauthenticated requests from inside the cluster.
4. Apply `toko_mcp_domain` and `hosted_zone_id` to create the certificate,
   public ingress and DNS record. Future deploys read the host from `toko_mcp_url`.

### Google Workspace SAML

Once the public domain is ready, follow the
[Google Workspace SAML guide](google-saml.md) to set up login.

## 8. Connect apps VPC to cluster VPC

Skip this step for memory-only mode. For telemetry from another VPC,
choose one of these options.

### Option A: VPC peering (recommended for self-managed)

Set up a VPC peering connection between your apps VPC and the cluster
VPC (`module.tokonoma.vpc_id`), accept it, and add route table entries
on both sides. The OTel collector in your apps VPC then targets the
indexer at its cluster-internal DNS over the peered route:

```yaml
exporters:
  otlp:
    endpoint: dns:///toko-indexer.tokonoma.svc.cluster.local:7281
    tls:
      insecure: true
```

Requirements:
- Same AWS account. Cross-account peering works but adds an accept step
  and IAM coordination.
- Non-overlapping CIDRs between apps VPC (`10.0.0.0/16`, etc.) and the
  cluster VPC (defaults to `10.64.0.0/16`; change with `vpc_cidr`).
- For maximum cost benefit, set `node_az_count = 1` on the platform
  module and put your apps in the same AZ. That makes the cross-VPC
  traffic intra-AZ, which is free. Cross-AZ peered traffic is $0.02/GB,
  which usually exceeds PrivateLink's $0.01/GB at high volume; see
  [costs.md](costs.md).

The peering connection itself is not provisioned by these modules today.
Turnkey peering support is on the roadmap; for now, set it up alongside
this module in your own Terraform.

### Option B: PrivateLink

Use PrivateLink when peering doesn't fit, e.g. apps in a different
account, overlapping CIDRs, or many apps VPCs ingesting into one
cluster. Set on the platform module:

```hcl
enable_telemetry               = true
privatelink_enabled            = true
privatelink_allowed_principals = ["arn:aws:iam::${data.aws_caller_identity.current.account_id}:root"]
```

Then apply
[examples/aws/ingest-consumer-only/main.tf](../examples/aws/ingest-consumer-only/main.tf)
in your apps VPC, passing the
`ingest_vpc_endpoint_service_name` output from your platform apply as
the `tokonoma_service_name` input. The example also provisions a
security group, an optional private Route53 zone, and the
`otel_exporter_endpoint` your apps' OTel collectors target.

PrivateLink data charges add up at scale: roughly $500/mo at 1 TB/day
vs same-AZ peering, almost all of it AWS networking fees. Worth the
simplicity for cross-account and many-VPC fan-in cases; not worth it
for a single-account same-region setup.

## Upgrading

Before upgrading to v0.18.0, set `enable_cognito = true` to keep Cognito
and `enable_telemetry = true` to keep the index bucket and its contents.
Without a public domain or PrivateLink, set `enable_lb_controller = true`
to keep the controller. Terraform deletes disabled resources. Review the
plan before applying.

**Before upgrading an existing cluster to v0.18.1**, check which other roles
trust the cluster's EKS OpenID Connect (OIDC) provider. Terraform deletes
the provider if no feature uses IAM roles for service accounts (IRSA).
Telemetry, attachments, the AWS Load Balancer Controller, a public domain
and PrivateLink each enable IRSA. If Terraform plans to delete the provider,
move any roles that trust it to another access method before you apply.

Two pins live in your root module and bump independently:

- `?ref=vX.Y.Z` on the module `source` — covers the Terraform module (cluster
  shape, IAM, Cognito, ingress). Bump and re-`terraform apply`.
- `tokonoma_chart_version` — the all-in-one `tokonoma` chart `bin/deploy`
  installs. Bump and re-run `./bin/deploy --from-tf=...`; no `terraform apply`
  needed for a chart-only update.

Breaking changes for either are called out in release notes.

## Tearing down

```sh
terraform destroy
```

The `gp3` StorageClass uses `reclaim_policy = Retain` during normal
operation (protects workload PVs from accidental deletion), so PVCs need
to be cleaned up *while the cluster is still alive* on teardown —
otherwise the EBS volumes orphan when `terraform destroy` removes the
cluster.

The module handles this for you by default:
`auto_cleanup_tokonoma_pvcs_on_destroy = true` wires a `when = destroy`
provisioner that patches PV reclaim policies and deletes the
`tokonoma`-namespace PVCs before the cluster goes away.

If you want to preserve stateful data — e.g. snapshot the volumes before
they're gone — set `auto_cleanup_tokonoma_pvcs_on_destroy = false` and
run the cleanup yourself before destroy:

```sh
bash modules/aws/platform/scripts/cleanup-tokonoma-volumes.sh \
  <cluster-name> <aws-region>
terraform destroy
```

## Troubleshooting

- **Cognito hosted-domain creation fails with a uniqueness error** — the
  default prefix is `toko-mcp-<customer>`, which is globally unique per
  region. Override with `cognito_domain_prefix = "..."` if it collides.
- **ACM cert stays in `PENDING_VALIDATION`** — DNS validation needs the
  `hosted_zone_id` to be the zone that actually serves `toko_mcp_domain`.
  Double-check the zone ID and that the domain is a subdomain of the zone.
