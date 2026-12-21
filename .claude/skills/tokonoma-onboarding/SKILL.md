---
name: tokonoma-onboarding
description: Deploy Tokonoma to AWS using the tokonoma-setup repo. Covers self-managed (customer applies platform — peered VPCs recommended, or PrivateLink — and installs workloads via bin/render + bin/deploy) and Tokonoma-operated BYOC (customer provisions a cross-account role and applies ingest-consumer after handoff). Use when the user wants to set up, deploy, install, onboard with, or get started with Tokonoma, or asks how to use this repo.
---

# Tokonoma onboarding

You're helping a customer deploy Tokonoma to AWS using the modules in this
repo. In self-managed deployments, the customer applies the platform
module. In BYOC, Tokonoma applies it via cross-account access.
Self-managed deployments default to memory-only mode.

Authoritative docs:
- [docs/getting-started.md](../../../docs/getting-started.md) — self-managed walkthrough.
- [docs/byoc-customer-setup.md](../../../docs/byoc-customer-setup.md) — BYOC.
- [docs/topologies.md](../../../docs/topologies.md) — diagrams + decision tree.
- [docs/costs.md](../../../docs/costs.md) — cost line items + worked examples.

This file gives you the playbook for guiding a user through them. All paths
below are relative to the repo root.

## Start by asking who operates the cluster

This gates everything else. Use **`AskUserQuestion`** with a single-select:

- "Self-managed" — customer applies the platform module themselves.
- "Tokonoma-operated (BYOC)" — Tokonoma applies via cross-account access;
  customer only applies `ingest-consumer` after Tokonoma's handoff.

If they're unsure, send them to [docs/topologies.md](../../../docs/topologies.md).

If they picked **Tokonoma-operated BYOC**, jump to the BYOC walkthrough
below. Otherwise continue with the self-managed flow.

## Walk them through it (self-managed)

The customer runs `terraform apply` against the platform module. Whether
they additionally apply `ingest-consumer` depends on the cross-VPC
connectivity choice.

### Confirm whether they need telemetry

Skip connectivity for memory-only deployments. For Quickwit, set
`enable_telemetry = true`. On upgrade, omitting it deletes the index bucket
and its contents. A public domain or PrivateLink installs the AWS Load
Balancer Controller automatically. Otherwise set `enable_lb_controller = true`
to install or retain it.

For telemetry, ask how they want the two VPCs connected. Use **`AskUserQuestion`**:

- "VPC peering (recommended)" — same AWS account, non-overlapping CIDRs.
  Cheapest at high ingest volume; saves ~$500/mo at 1 TB/day vs
  PrivateLink. They set up the peering connection
  themselves outside these modules (turnkey peering support is on the
  roadmap). Set `node_az_count = 1` and put apps in the same AZ for max
  cost benefit (cross-AZ peering is $0.02/GB).
- "PrivateLink" — required for cross-account, overlapping CIDRs, or many
  apps VPCs fanning into one cluster. Customer applies both `platform`
  and `ingest-consumer`; the platform module sets `privatelink_enabled = true`.
- "Same VPC" — unusual but supported; apps and cluster share a single VPC.

### Gather the rest of the inputs

Use **`AskUserQuestion`** for the remaining choices (one batched call — up to
4 questions per call, each with 2–4 options; "Other" is added automatically):

- **Public MCP endpoint** — "Yes, expose publicly" / "No, internal only".
- **Remote state** — "Local state for first apply" / "S3 backend now". Flag
  that switching backends after the first `terraform init` requires a state
  migration, so settle this *before* `init` runs.

Then ask in chat for the free-form values:

- **AWS region** (e.g. `us-west-2`).
- **Customer identifier** — short, alphanumeric. Drives cluster name and the
  optional S3 bucket names (which must be globally unique).
- If they chose "Yes, expose publicly": the domain and the Route53 hosted
  zone ID that serves it.
- If they chose PrivateLink: the apps VPC ID and private subnet IDs (for
  the `ingest-consumer` apply).

For public MCP, confirm how access will be authenticated before applying.
Cognito is off by default. Set `enable_cognito = true` to use it or to
keep existing Cognito resources on upgrade. Otherwise Terraform destroys them.

### Walk them through the apply

1. Pick a working directory outside this repo (e.g. `infra/tokonoma/`).
2. Copy [examples/aws/self-managed/main.tf](../../../examples/aws/self-managed/main.tf)
   as `main.tf`. Enable telemetry if requested. For PrivateLink, also
   set `privatelink_enabled = true` and uncomment `privatelink_allowed_principals`.
3. Edit the `locals { }` block at the top — set `customer` (short alphanumeric
   identifier) and `aws_region`. Set `tokonoma_chart_version` on the
   module call (the toko-mcp Helm chart pin — surfaced as a TF output that
   `bin/render` reads), and pin `?ref=vX.Y.Z` to the latest tagged release.
   For peered setups, also set `node_az_count = 1` if they're aligning AZs
   for cost savings.
4. `terraform init && terraform apply` — first apply takes 15–25 minutes
   (mostly the EKS control plane + node group coming up).
5. Install the workloads. Two scripts: [bin/render](../../../bin/render) writes
   a single `./config/tokonoma.values.yaml` (the chart values overlay) (with all placeholders
   resolved) plus a `manifest.json`, and prints the literal `helm`/`kubectl`
   commands you'd run; [bin/deploy](../../../bin/deploy) applies that
   `config/` to the cluster. The simplest invocation does both:
   ```sh
   ./bin/deploy --from-tf=../infra/tokonoma
   ```
   This installs PostgreSQL, Ollama and `toko-mcp`. It adds Quickwit only
   when an index bucket is available. Use `--telemetry` to fail if the
   bucket is missing. Self-monitoring components are off by default.

   For inspect-then-apply, run render and deploy separately:
   ```sh
   ./bin/render --from-tf=../infra/tokonoma   # writes ./config + prints helm cmds
   ./bin/deploy                                # applies ./config
   ```
   `bin/render` also prints the exact `helm upgrade --install`
   command to stdout — copy it to run by hand.
6. For peered setups: set up the VPC peering connection between the apps
   VPC and the Tokonoma cluster VPC (`module.tokonoma.vpc_id`), accept
   the connection, and add route table entries on both sides. The OTel
   collector in the apps VPC then targets
   `toko-indexer.tokonoma.svc.cluster.local:7281` over the peered route.
7. Verify:
   ```sh
   $(terraform output -raw kubeconfig_command)
   kubectl get nodes
   kubectl get pods -n tokonoma
   ```

## Walk them through it (BYOC)

The customer doesn't apply the platform module — Tokonoma does, via
cross-account `assume_role`. The customer's job is: provision a cross-account
IAM role, hand Tokonoma a few values, then apply the small `ingest-consumer`
module on their side once Tokonoma sends back the service name.
Authoritative walkthrough:
[docs/byoc-customer-setup.md](../../../docs/byoc-customer-setup.md).

Before they start they'll need: an AWS account dedicated to Tokonoma (or
permission to create one — see the appendix in the doc above for an AWS
Organizations subaccount recipe), a domain for the MCP endpoint
(e.g. `mcp.acme.example.com`), and a Route53 hosted zone that serves it.

1. **Generate an External ID** — a shared secret bound to the role's trust
   policy:
   ```sh
   export EXTERNAL_ID=$(openssl rand -hex 16)
   ```
   Save it; they'll send it to Tokonoma. Treat like a password — share via
   an out-of-band channel (encrypted email, password manager).
2. **Create the cross-account role** with
   [bin/create-role-example](../../../bin/create-role-example):
   ```sh
   curl -fsSL -o tokonoma-setup \
     https://raw.githubusercontent.com/tokonoma-ai/tokonoma-setup/main/bin/create-role-example
   chmod +x tokonoma-setup
   less tokonoma-setup            # review before running
   EXTERNAL_ID=$EXTERNAL_ID ./tokonoma-setup
   ```
   Default attaches `PowerUserAccess + IAMFullAccess`. For a granular inline
   policy scoped to just the AWS actions Tokonoma uses (EKS, EC2/VPC, IAM
   for IRSA + OIDC provider, CloudFormation for eksctl, S3, ACM, Route53,
   Cognito, AutoScaling, ELB, Logs, KMS), add `--strict`.
   Add `--ip <cidr>` to lock the role to Tokonoma's egress CIDR (ask
   Tokonoma for the current value). Script prints the role ARN at the end.
3. **Reply to Tokonoma** with: role ARN, External ID, AWS account ID, AWS
   region, MCP domain, Route53 hosted zone ID, and apps account ID (often
   the same as the dedicated account).
4. **Wait for the handoff.** Tokonoma runs `terraform apply` on their side
   (~20 minutes) and sends the MCP URL and ingest VPC endpoint service name
   (`com.amazonaws.vpce.<region>.vpce-svc-...`). They send a client ID and
   secret only if they enabled Cognito.
5. **Apply ingest-consumer in the apps VPC.** Copy
   [examples/aws/ingest-consumer-only/main.tf](../../../examples/aws/ingest-consumer-only/main.tf)
   into a working directory and edit the `locals { }` block at the top:
   set `tokonoma_service_name` to the value from step 4, and
   `apps_vpc_id` + `apps_private_subnet_ids` for the apps VPC. Pin
   `?ref=vX.Y.Z` to the latest tagged release. Then:
   ```sh
   terraform init && terraform apply
   ```
6. **Connect AI tools** to the MCP URL using the agreed sign-in method.
   For Claude Code:
   ```sh
   claude mcp add --transport http toko-mcp <mcp-url>
   ```
   With Cognito, use the client ID and secret from step 4 when prompted.
7. **Point your apps' OTel collectors** at
   `module.tokonoma_ingest.otel_exporter_endpoint` (port 7281, OTLP gRPC,
   `tls.insecure: true` — PrivateLink keeps traffic inside AWS).

To revoke access later: `./tokonoma-setup --revoke` detaches the policies
and deletes the role; Tokonoma immediately loses all access. Tokonoma
handles destroying the platform-side resources.

## Prerequisites to confirm before they apply

For self-managed, on the apply host:
- Terraform `>= 1.9.0`
- AWS CLI v2, authenticated (`aws sts get-caller-identity` should return the
  target account)
- `kubectl` on `PATH` — required by `bin/deploy` (workload install) and
  by the platform module on destroy (the
  `auto_cleanup_tokonoma_pvcs_on_destroy` hook, on by default, deletes
  `tokonoma`-namespace PVCs before the cluster is torn down). Also used
  during apply when `privatelink_enabled = true` to wait for the ingest NLB
- For `bin/deploy`: also `helm >= 3.8` (for OCI) and `openssl`
- `python3` on `PATH` — `bin/render` uses it to parse `terraform output`,
  and `bin/deploy` uses it to read `config/manifest.json`

Self-managed deployments need VPC, EKS and IAM permissions. Add S3 bucket
permissions for telemetry or attachments, Cognito if enabled, ACM and
Route53 for public MCP, and VPC endpoint services for PrivateLink.

For BYOC, on the customer side, the prereqs are much smaller:
- AWS CLI v2, authenticated to the dedicated Tokonoma account, with IAM
  permissions to create roles
- `openssl` + `curl` + `bash` for the External ID and role-creation script
- Terraform `>= 1.6.0` for the small `ingest-consumer` apply

## Optional add-ons (self-managed)

**Public `toko-mcp` API with Cognito**. For a running service, follow
[step 7](../../../docs/getting-started.md#7-optional-expose-the-toko-mcp-api-publicly)
to deploy authentication before opening ingress. For a new cluster, set

```hcl
enable_cognito  = true
toko_mcp_domain = "mcp.acme.example.com"
hosted_zone_id  = "Z0123456789ABCDEFGHIJ"
```

Run `./bin/deploy --from-tf=...` after applying. Without a pool, a public
domain triggers a warning and the base values use `mcp.auth.provider: none`.
Verify another authentication method before exposing MCP in that case.

**PrivateLink** — set on the platform module (skip for peered setups):

```hcl
enable_telemetry               = true
privatelink_enabled            = true
privatelink_allowed_principals = ["arn:aws:iam::<account-id>:root"]
```

Then in the apps VPC, run `modules/aws/ingest-consumer`, passing
`module.tokonoma.ingest_vpc_endpoint_service_name` as its
`tokonoma_service_name` input.

## Common mistakes to flag

- **Pinning to `main`.** `main` is not a stable interface — always use
  `?ref=vX.Y.Z`.
- **Skipping `bin/deploy`** after `terraform apply`. The cluster is empty
  until then — the `tokonoma` namespace exists but no workloads run.
- **`kubectl` missing on the apply host.** Required by `bin/deploy` in
  step 5, and by the platform module itself when PrivateLink is enabled
  (the module waits for the ingest NLB via `kubectl`).
- **Hand-editing the rendered `config/`.** Re-rendering overwrites it, so
  per-cluster overrides
  belong in `--values-overrides-dir=<dir>/tokonoma.values.yaml` (copied
  into the rendered `config/` as `tokonoma.overlay.yaml` and applied last
  by helm, so it wins).
- **Cognito hosted-domain collision.** The default prefix
  `toko-mcp-<customer>` is globally unique per region. If creation
  fails, set `cognito_domain_prefix = "..."`.
- **ACM cert stuck `PENDING_VALIDATION`.** `hosted_zone_id` must be the zone
  that actually serves `toko_mcp_domain`.
- **Defaulting to PrivateLink when peering would work.** PrivateLink data
  fees add ~$500/mo at 1 TB/day. If apps and cluster live in the same
  account with non-overlapping CIDRs, peer instead.

## Tearing down

**Self-managed:** `terraform destroy` is enough. The module ships a
`when = destroy` provisioner (gated by `auto_cleanup_tokonoma_pvcs_on_destroy`,
on by default) that patches PV reclaim policies and deletes the
`tokonoma`-namespace PVCs before the cluster goes away, so EBS volumes
don't orphan. The `gp3` StorageClass uses `reclaim_policy = Retain`
during normal operation; the hook handles the teardown case.

To preserve stateful data — e.g. snapshot the volumes before they're
gone — set `auto_cleanup_tokonoma_pvcs_on_destroy = false` and run
`modules/aws/platform/scripts/cleanup-tokonoma-volumes.sh <cluster>
<region>` manually before `terraform destroy`.

**BYOC:** the customer revokes the cross-account role with
`./tokonoma-setup --revoke`; Tokonoma handles destroying the platform side.
The customer also runs `terraform destroy` on their `ingest-consumer` root
module to remove the VPC endpoint.

## When to redirect to the docs

Send the user to:
- [docs/getting-started.md](../../../docs/getting-started.md) — full
  self-managed walkthrough, including remote state setup and detailed
  troubleshooting.
- [docs/byoc-customer-setup.md](../../../docs/byoc-customer-setup.md) —
  BYOC end-to-end, with the role-creation script reference and the
  optional dedicated-subaccount appendix.
- [docs/topologies.md](../../../docs/topologies.md) — diagrams, the decision
  tree, and what's invariant vs. what differs across topologies.
- [docs/costs.md](../../../docs/costs.md) — cost line items, the
  peering-vs-PrivateLink delta, and telemetry examples at ≤ 500 GB/day and 1 TB/day.
