# Deployment topologies

The three diagrams below assume `enable_telemetry = true`. The default
[memory-only deployment](#memory-only-no-ingest) needs no ingest connection.

Tokonoma's apps and cluster live in separate VPCs in nearly all real
deployments. The two choices you're left with are how those VPCs are
connected (peering or PrivateLink), and who operates the cluster
(self-managed by you, or Tokonoma-operated BYOC). That gives three shapes.

A quick read on cost. PrivateLink data charges add up fast at high ingest
volume (NLB LCUs plus $0.01/GB processed). VPC peering is free intra-AZ
and $0.02/GB cross-AZ, so a same-AZ peered setup is meaningfully cheaper.
See [costs.md](costs.md) for line-by-line numbers. Peering is the
**recommended default for self-managed** when you can coordinate CIDRs
and AZs; PrivateLink is required for cross-account setups, overlapping
CIDRs, or many-to-one fan-in.

## Self-managed, peered VPCs (recommended)

![Peered topology](architecture.png)

- Customer applies the platform module against their own account.
- Customer creates a VPC peering connection between their apps VPC and the
  cluster VPC, plus the matching route table entries on both sides.
- OTel collectors reach the indexer via cluster-internal DNS
  (`toko-indexer.tokonoma.svc.cluster.local:7281`) over the peered
  route; no NLB, no VPC endpoint service.
- `privatelink_enabled = false` (default).

Requirements:
- Same AWS account. Peering across accounts works but adds an accept step
  and IAM coordination, usually not worth it.
- Non-overlapping CIDRs between apps VPC and cluster VPC.

The peering connection itself is set up outside this repo's modules today.
Turnkey peering support is on the roadmap.

If apps and cluster do happen to share a single VPC (unusual), the same
`privatelink_enabled = false` config covers that case; see
[examples/aws/self-managed/](../examples/aws/self-managed/).

## Self-managed, PrivateLink

![PrivateLink topology](architecture-privatelink.png)

- Customer applies **both** modules:
  1. `modules/aws/platform` in the cluster VPC with `enable_telemetry = true` and `privatelink_enabled = true`.
  2. `modules/aws/ingest-consumer` in the apps VPC, referencing the
     service name exported by the platform module.
- Connection is customer-initiated only: apps VPC to cluster VPC.
  Tokonoma has no reachability back into the apps VPC.

When to pick this over peering:
- Apps and cluster live in **different AWS accounts**.
- VPC CIDRs **overlap**; peering requires non-overlapping CIDRs.
- You expect **many** apps VPCs ingesting into one cluster; PrivateLink
  scales to N consumer endpoints from a single service.
- You want strict one-way connectivity by construction.

Cost note: at 1 TB/day, PrivateLink adds roughly $500/mo over a peered
setup (NLB LCUs plus VPCe hourly plus $0.01/GB processing). Numbers in
[costs.md](costs.md).

## Tokonoma-operated BYOC

![Tokonoma-operated BYOC topology](architecture-byoc.png)

- Tokonoma applies the platform module via cross-account access, using
  `role_arn` and `external_id`.
- State lives in Tokonoma's S3 backend, one key per customer.
- The customer applies `ingest-consumer` in their apps VPC; Tokonoma's
  cross-account role scopes only to the Tokonoma-provisioned VPC and
  cannot create resources in the customer's apps VPC.
- Typical handoff: Tokonoma provides the customer with the
  `ingest_vpc_endpoint_service_name` output and the `toko_mcp_url`, and
  the customer runs the ingest-consumer module with those as inputs.

PrivateLink is used here rather than peering because Tokonoma's access
stops at the cluster VPC boundary; peering would require Tokonoma to
also touch the customer's apps VPC, which would defeat the cross-account
isolation. Operational simplicity matters more here than the
data-transfer cost.

## Memory-only (no ingest)

By default, Terraform skips the index bucket and `bin/deploy` installs
PostgreSQL, Ollama and toko-mcp. To add Quickwit later, apply
`enable_telemetry = true` and rerun `bin/deploy --from-tf=...`.

See the [Memory-only mode](../README.md#memory-only-mode) section of the
root README for the walkthrough.

## Quick decision tree

- Will Tokonoma operate the cluster?
  - **Yes** → BYOC (PrivateLink, customer applies ingest-consumer).
  - **No, customer self-managed** →
    - Need only the team-shared memory layer (your team has its own
      telemetry stack)? → memory-only. Skip the peering/PrivateLink
      decision entirely.
    - Same AWS account, non-overlapping CIDRs, AZs can be aligned?
      - **Yes** → peered. Cheapest. Set up the peering yourself; leave
        `privatelink_enabled = false`.
      - **No** → self-managed PrivateLink. Customer applies both
        modules, sets `privatelink_enabled = true`.

## What the telemetry topologies share

- OTel collector → OTLP gRPC on port 7281 (the toko-indexer service).
- Logs-only fallback works: traces are optional.
- Indexer storage is the customer's own S3 bucket in their account.
- Cognito is off by default. Set `enable_cognito = true` and supply a public
  MCP domain to use OAuth `client_credentials`. Without a pool, the base
  provider is `none` even on a public domain. Verify authentication before
  exposing MCP. [Google SAML](google-saml.md) is configured separately.

## What differs

| | Peered (self-managed) | PrivateLink (self-managed) | BYOC |
| --- | --- | --- | --- |
| `privatelink_enabled` | false | true | true |
| Who applies `platform` | customer | customer | Tokonoma |
| Who applies `ingest-consumer` | n/a | customer | customer |
| `role_arn` on platform | unset | unset | set |
| State backend | customer-owned | customer-owned | Tokonoma-owned |
| Upgrade cadence | customer's pace | customer's pace | Tokonoma's release cadence |
| Cost relative to peered baseline | — | +~$500/mo at 1 TB/day | +~$500/mo at 1 TB/day |
