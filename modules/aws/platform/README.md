# modules/aws/platform

The default platform creates a VPC, EKS with core add-ons, the `tokonoma`
namespace and a `gp3` StorageClass. `enable_cognito`, `enable_telemetry`
and `enable_lb_controller` all default to `false`.

> **Before upgrading to v0.18.0**, set `enable_cognito = true` to keep
> Cognito and `enable_telemetry = true` to keep the index bucket and its
> contents. Without a public domain or PrivateLink, set
> `enable_lb_controller = true` to keep the controller. Terraform moves
> enabled resources to `[0]` automatically and destroys disabled resources.

Topology-level guidance lives in [docs/topologies.md](../../../docs/topologies.md).

## Use an existing VPC

For a **new cluster**, set `existing_vpc_id`, `existing_control_plane_subnet_ids`
and `existing_workload_subnet_ids` together. Omit `vpc_cidr`, `private_subnet_cidrs`
and `public_subnet_cidrs`. See the [three-zone example](../../../examples/aws/existing-vpc/main.tf).
Do not switch a running cluster to this mode. Terraform would remove the
network it manages.

Supply IDs that Terraform knows at plan time. It reads each subnet with
`ec2:DescribeSubnets`. It does not change or tag the VPC or subnets.
It creates no routes, gateways or S3 endpoint.
EKS still needs its own security groups and network interfaces.

- Use control plane subnets in at least two availability zones. Keep at
  least [6 free IP addresses per subnet](https://docs.aws.amazon.com/eks/latest/userguide/network-reqs.html).
  AWS recommends 16. Reserve space in each workload subnet for nodes, pods and upgrades.
- Workers can use all workload subnets. `node_az_count` selects the first
  N distinct zones in list order. `az_count` sizes only a new VPC.
  Keep a worker in each zone where you need to mount an existing EBS volume.
- Enable VPC DNS resolution and hostnames. Give nodes outbound internet
  access through a NAT gateway or equivalent. Route S3 traffic through a
  gateway endpoint or NAT. Keep these routes until cleanup finishes.
- For the private example, leave `enable_telemetry` and `privatelink_enabled`
  off. Omit `toko_mcp_domain` and `hosted_zone_id`. No load balancer tags
  are needed. The EKS API still has a public endpoint; see
  [Private EKS API](#private-eks-api) to turn it off.
- If you enable load balancers, the [controller discovers subnets](https://kubernetes-sigs.github.io/aws-load-balancer-controller/latest/deploy/subnet_discovery/)
  across the VPC. Have the network owner tag public subnets in two or more
  zones with `kubernetes.io/role/elb=1` for public ingress. For PrivateLink,
  use `kubernetes.io/role/internal-elb=1` on private subnets. Keep 8 free
  IP addresses per load balancer subnet.

### Private EKS API

The [EKS API](https://docs.aws.amazon.com/eks/latest/userguide/cluster-endpoint.html)
has a public and a private endpoint by default. Both require AWS credentials.
To keep only the private one:

```hcl
enable_public_eks_api = false
private_eks_api_cidrs = ["10.0.8.0/24"] # where Terraform and kubectl run
```

Run `terraform apply`, `terraform destroy`, `bin/deploy` and `kubectl` from a
network in that list with a route to the VPC, such as a VPN or a runner inside
it. Terraform creates the namespace and StorageClass through this endpoint, so
an apply from anywhere else creates the cluster and then times out. You can
change both settings on a running cluster.

### Test subnet placement

From `modules/aws/platform`, run `terraform init -backend=false` and
`terraform test`. Then run `python3 tests/check_eks_subnets.py` to check the
cluster and worker subnets and the API access in the mock plans. Terraform
assertions cannot read those resources inside the EKS module.

## Deployment topologies

These ingest options require `enable_telemetry = true`. Skip them for
memory-only deployments. PrivateLink is needed for cross-account
ingest, overlapping CIDRs, or many-to-one fan-in; otherwise peering or
single-VPC is cheaper.

| Topology | Who applies | `privatelink_enabled` |
| --- | --- | --- |
| Self-managed, apps in a peered or single VPC *(recommended)* | Customer | `false` (default) |
| Self-managed, apps in a separate account or with overlapping CIDRs | Customer | `true` |
| BYOC, Tokonoma runs the cluster cross-account | Tokonoma (`role_arn` set) | `true` |

When PrivateLink is off, OTel collectors reach the indexer at
`toko-indexer.tokonoma.svc.cluster.local:7281` over the peered (or
local) route; no NLB, no VPC endpoint service, no customer-side
endpoint. The peering connection itself is set up outside this module
today.

## What this provisions

### Core resources

- Unless you supply a VPC, a new VPC (default `10.64.0.0/16` across 3 zones), public and private subnets, one NAT gateway and an S3 gateway endpoint
- EKS cluster (1.37 by default) with `workers` managed node group
- Managed add-ons: vpc-cni, kube-proxy, coredns, and the EBS CSI driver (via EKS Pod Identity)
- OIDC provider for IAM roles for service accounts when a bucket or the load balancer controller is enabled
- `gp3` StorageClass and `tokonoma` namespace

### Optional resources

- `enable_telemetry = true` creates the Quickwit index bucket. Otherwise
  `s3_bucket` and `indexer_role_arn` are null, even with attachments.
- `attachments_enabled = true` creates a separate memory attachments bucket.
  Either bucket enables `tokonoma-sa` and its IAM role. The role grants
  access only to the enabled buckets.
- `enable_lb_controller = true` installs the AWS Load Balancer Controller
  and its IAM resources. A public domain or PrivateLink installs it automatically.
- `enable_cognito = true` creates the user pool, hosted domain, resource
  server and default OAuth client. All five `cognito_*` outputs are null
  when disabled.

Setting both `toko_mcp_domain` and `hosted_zone_id` adds public ingress.

- ACM certificate (DNS-validated via Route53)
- ALB Ingress for `toko-mcp`
- Route53 A-alias pointing `toko_mcp_domain` at the ALB
- With `runner_datadog_webhook = true`: an Exact `/webhooks/datadog` path on
  that Ingress, routed to the runner Service ahead of the MCP's `/`

**Public ingress does not enforce authentication.** `bin/render` sets
`mcp.auth.cognito.*` only with both a pool and a public domain. Otherwise
it sets `mcp.auth.provider` to `none`. For a public domain without a pool,
Terraform and the scripts warn but continue. [Secure a running service before
opening ingress](../../../docs/getting-started.md#7-optional-expose-the-toko-mcp-api-publicly).

PrivateLink requires both `privatelink_enabled = true` and `enable_telemetry = true`.

- Internal NLB fronting the Quickwit indexer on port 7281 (OTLP gRPC)
- VPC endpoint service authorizing principals in `privatelink_allowed_principals`
- Apply-time waiter that polls AWS until the NLB reaches `State.Code = active`
  (up to 12 min total) before the VPC endpoint service is created
- Destroy-time `kubectl delete svc` hook that clears the AWS LB Controller's
  finalizer on the ingest Service before the NAT gateway is torn down

## Subnet sizing

For a new VPC, each availability zone gets one private and one public subnet. Set
`az_count` to 2 or 3. A `/23` or larger VPC keeps the original subnet
addresses. Smaller VPCs reserve a quarter of the block per private subnet.

| `vpc_cidr` size | Zones | Private per zone | Public per zone |
| --- | --- | --- | --- |
| `/24` | 2 | `/26` | `/27` |
| `/24` | 3 | `/26` | `/28` |
| `/25` | 2 | `/27` | `/27` |

If your VPC is smaller than `/23`, **plan for subnet replacement before
upgrading the module**. Automatic sizing assigns different addresses than
earlier versions, so Terraform recreates the affected subnets. Changing
`az_count` on a `/24` also moves the public subnets.

Nodes and pods share private addresses. A private subnet needs at least
a `/27` (27 usable addresses). A `/26` gives 59. Public subnets can be as
small as `/28`. For an Application Load Balancer, [AWS recommends](https://docs.aws.amazon.com/elasticloadbalancing/latest/application/application-load-balancers.html#subnets-load-balancer)
a `/27` or larger subnet with at least eight free addresses per zone.

To choose the addresses, set both `private_subnet_cidrs` and
`public_subnet_cidrs`. Supply one IPv4 network per zone in the same order
in both lists. All networks must fit inside `vpc_cidr` without overlap.
Leave both lists null for automatic sizing.

## Datadog webhook (runner)

The all-in-one chart's alert-triggered runner accepts Datadog monitor
notifications at `POST /webhooks/datadog` on its ClusterIP Service. Datadog
is SaaS, so that path has to be public. The chart can add it to its own MCP
Ingress (`runner.ingress.enabled`), but installs managed by this module get
their MCP Ingress from here, so the same path is a module option:

| Variable | Default | Purpose |
| --- | --- | --- |
| `runner_datadog_webhook` | `false` | Add Exact `/webhooks/datadog` -> runner to the MCP Ingress, ahead of the MCP's Prefix `/`. Requires `toko_mcp_domain` + `hosted_zone_id`. |
| `runner_service_name` | `"toko-runner"` | The chart's runner Service: `<fullname>-runner`, where fullname is the static `toko` regardless of release name. Override only if you set the chart's `fullnameOverride`/`nameOverride`. |
| `runner_service_port` | `8080` | The chart's `runner.service.port`. |

Only that one Exact path is exposed; the runner's Alertmanager, health and
metrics paths stay in-cluster (on the public host they fall through to the
MCP). The endpoint is bearer-token authenticated by the runner, which
registers it only once `runner.sources.datadog.tokenSecretRef` is set in the
chart (chart >= 0.29.0, toko-mcp >= 0.64.0) - leave `runner.ingress.enabled=false` there, since
this module owns the Ingress. Datadog does not sign webhooks and the ALB is
shared with MCP users, so an `inbound-cidrs` allowlist cannot be scoped to
this path; use a WAF rule admitting `/webhooks/datadog` from Datadog's
published webhook ranges only.

## Ingest path (customer-side)

With PrivateLink enabled, the customer creates an `aws_vpc_endpoint` in their
account pointing at `ingest_vpc_endpoint_service_name` (an output of this
module). That provisions an ENI in their VPC; their OTel collector exports
to `<vpce-dns>:7281` — or a private Route53 CNAME they own
(e.g. `ingest.tokonoma.<customer>.internal`) pointing at the vpce DNS.

Connections are one-way: the customer initiates, Tokonoma never reaches into
the customer's VPC. No CIDR coordination, no peering accept step.

Customer TF snippet:

```hcl
resource "aws_vpc_endpoint" "tokonoma_ingest" {
  vpc_id              = var.my_vpc_id
  service_name        = "com.amazonaws.vpce.us-west-2.vpce-svc-xxxxx"  # ingest_vpc_endpoint_service_name output
  vpc_endpoint_type   = "Interface"
  subnet_ids          = var.my_private_subnet_ids
  security_group_ids  = [aws_security_group.otel_egress.id]
  private_dns_enabled = false
}
```

## Usage

This module is consumed from a root module. Start with
[examples/aws/self-managed/](../../../examples/aws/self-managed/).
With no index bucket, `bin/render` defaults to memory-only mode. The apps-side
counterpart for PrivateLink and BYOC is
[examples/aws/ingest-consumer-only/](../../../examples/aws/ingest-consumer-only/).

Typical flow:

```sh
terraform init
terraform apply          # first run may omit toko_mcp_domain/hosted_zone_id
terraform apply          # add the domain only after securing any running service
```

BYOC: set `role_arn` and `external_id`; the AWS provider assumes the role
before every call.

Teardown:

```sh
terraform destroy
```

The `gp3` StorageClass uses `reclaim_policy=Retain`, which is deliberate during
normal operation (protects workload PVs from accidental deletion). On teardown,
though, PVCs need to be deleted *while the cluster is still alive* so the EBS
CSI driver can reclaim the backing volumes — otherwise `terraform destroy`
removes the cluster first and the volumes orphan.

By default the module handles this for you: `auto_cleanup_tokonoma_pvcs_on_destroy`
is `true`, wiring a `when = destroy` provisioner that runs the cleanup script
before the node group, the NAT gateway, the `tokonoma` namespace and the
cluster are removed — the EBS CSI controller needs a node to run on and egress
to the EC2 API to reclaim the volumes. Requires `aws` and `kubectl` on the
apply host. If the provisioner still fails (it is `on_failure = continue`, so
destroy proceeds), look for orphans with
`aws ec2 describe-volumes --region <region> --filters Name=tag:kubernetes.io/cluster/<cluster>,Values=owned`.

To preserve stateful data — e.g. inspect or snapshot volumes before they're
gone — set `auto_cleanup_tokonoma_pvcs_on_destroy = false` and run the
cleanup manually before `terraform destroy`:

```sh
bash modules/aws/platform/scripts/cleanup-tokonoma-volumes.sh \
  <cluster-name> <aws-region> [role-arn] [external-id] [namespace]
terraform destroy
```

With `privatelink_enabled = true`, the module additionally runs a
`when = destroy` `kubectl delete svc` against the ingest Service before
NAT and the LBC are torn down. This is automatic and not opt-in: it
deletes only the Service the module itself created, and without it
`terraform destroy` would hang ~20 min on the LBC's stuck finalizer.
If the cluster is already unreachable when destroy runs, the hook fails
softly (`on_failure = continue`) and destroy proceeds.

## Not covered here

This module provisions the cluster and supporting AWS infrastructure. It does
not install the Tokonoma workloads themselves (PostgreSQL, Ollama, Quickwit,
OTel collector, Prometheus, Grafana, `toko-mcp`). Run
[`bin/deploy`](../../../bin/deploy) from the repo root after `terraform apply`
to install them — see [docs/getting-started.md](../../../docs/getting-started.md)
step 6.

If you enable Cognito, manage individual users via the AWS CLI or console.

## Backend

Defaults to local state. For shared use, configure an S3 backend in
`backend.tf` (not committed). One state file per deployment is recommended —
use `terraform workspace` or separate working directories.

## Pinned versions

- EKS 1.37 by default (`var.cluster_version`; 1.35 and 1.36 are also allowed, so existing clusters can step up one minor version per apply)
- EKS-managed add-ons vpc-cni, kube-proxy, coredns and aws-ebs-csi-driver, with versions chosen per Kubernetes version in `local.core_addon_versions` (`eks_addons.tf`)
- Optional AWS Load Balancer Controller Helm chart and IAM policy, both pinned by `local.lbc_version` in `lb_controller.tf`
- All-in-one `tokonoma` Helm chart — pinned by the customer via `var.tokonoma_chart_version` (required) and surfaced as the `tokonoma_chart_version` output. The chart itself is installed by [`bin/deploy`](../../../bin/deploy), not this module; exposing the pin here keeps it visible in the customer's `main.tf` and decouples chart bumps from module-ref bumps.
- Optional Google Workspace SAML configuration via `var.google_saml`. The
  module creates the `toko-mcp-google-saml` Kubernetes Secret, then exports a
  chart-shaped `google_saml_config` containing only its name, key, and checksum,
  plus the ACS URL and SP entity ID. `bin/render` includes that reference under
  `mcp.auth.saml` in `tokonoma.values.yaml`; the checksum rolls the MCP pod when
  certificates rotate. This setting is independent of `enable_cognito`.
