# Cost reference

Rough monthly AWS cost estimates for a Tokonoma cluster, us-west-2 on-demand
prices with `enable_telemetry = true`. For the default deployment, see
[memory-only mode](#memory-only-mode). Actual costs vary with region,
log compressibility, retention, traffic patterns, AZ alignment and savings plans.

## What's deployed

**AWS infrastructure** (provisioned by [`modules/aws/platform`](../modules/aws/platform/)):

- VPC (10.64.0.0/16), 3 AZs, public and private subnets, 1 NAT gateway,
  S3 gateway endpoint
- EKS 1.37 control plane and managed node group (default 1× m7g.xlarge,
  which is 4 vCPU / 16 GiB Graviton)
- S3 bucket for Quickwit log and trace indexes when telemetry is enabled
- Optional Cognito user pool and OAuth client for `toko-mcp` (off by
  default, opt in with `enable_cognito = true`)
- *Conditional:* ACM cert, ALB Ingress, and a Route53 A-alias (when
  `toko_mcp_domain` is set, for the public toko-mcp HTTPS endpoint)
- *Conditional:* Internal NLB and VPC endpoint service (when
  `privatelink_enabled = true`)

**In-cluster workloads** (installed by [`bin/deploy`](../bin/deploy)):

- With telemetry, Quickwit runs 1× searcher, 1× indexer, 1× metastore, 1× control plane,
  1× janitor (at the default node size; raise `indexer.replicaCount`
  to scale ingestion throughput when you size up `node_type`)
- PostgreSQL, Ollama and `toko-mcp`. The self-monitoring OTel collector,
  Prometheus and Grafana are optional.
- ~50 GiB of EBS gp3 across PVCs

**Customer-side** (provisioned by [`modules/aws/ingest-consumer`](../modules/aws/ingest-consumer/),
PrivateLink topologies only):

- Interface VPC endpoint pointing at the cluster's PrivateLink service
- Optional Route53 private CNAME

## Fixed costs (data-volume independent)

At the default `node_type = m7g.xlarge`:

| Item | $/mo (rough) |
| --- | --- |
| EKS control plane | $73 |
| 1× m7g.xlarge worker | $120 |
| NAT gateway (hourly; S3 traffic uses the free gateway endpoint) | $33 |
| EBS gp3 (~50 GiB across PVCs) | $4 |
| ALB (only if public toko-mcp endpoint is enabled) | $17 |
| Route53 + ACM | $2 |
| **Subtotal** | **$250** |

Scaling up the node adds to that baseline: m7g.2xlarge is +$120/mo
(total ~$370 baseline, the previous default, sized for ~1 TB/day).

## Connectivity adders

| Connectivity | Hourly fees | Per-GB | Notes |
| --- | --- | --- | --- |
| **Peered, same-AZ** | $0 | $0 | Cheapest. Requires non-overlapping CIDRs and AZ alignment. |
| **Peered, cross-AZ** | $0 | $0.02/GB | $0.01 each side. Often worse than PrivateLink at high volume. |
| **PrivateLink** | $40 (NLB base + customer VPCe across 3 AZs) | $0.01/GB processed + NLB LCUs | Required for cross-account, overlapping CIDRs, or many app-VPCs. |

## Variable costs (scale with ingest volume)

Assume Quickwit compresses ~3–4× and you keep 30 days of indexes in S3.

| Item | Rate | At ≤ 500 GB/day | At 1 TB/day |
| --- | --- | --- | --- |
| S3 standard storage | $0.023/GB-mo | $90 | $180 |
| NLB LCUs (PrivateLink only, throughput dim.) | $0.006/LCU-hr | $92 | $184 |
| VPCe data processing (PrivateLink only) | $0.01/GB | $154 | $307 |
| Cross-AZ peering data (if not same-AZ) | $0.02/GB | $307 | $614 |

The default m7g.xlarge node handles up to 500 GB/day; m7g.2xlarge is
sized for ~1 TB/day. Stepping up the node frees headroom for more
indexer replicas; raise `indexer.replicaCount` in your overlay to scale
ingestion throughput.

## Worked examples

| Line item | ≤ 500 GB/day, peered | ≤ 500 GB/day, PrivateLink | 1 TB/day, peered | 1 TB/day, PrivateLink |
| --- | ---: | ---: | ---: | ---: |
| Fixed baseline (m7g.xlarge default) | $250 | $250 | $250 | $250 |
| Node upgrade over default | — | — | $120 (m7g.2xlarge) | $120 (m7g.2xlarge) |
| PrivateLink hourly fees | — | $40 | — | $40 |
| S3 storage | $90 | $90 | $180 | $180 |
| NLB LCUs | — | $92 | — | $184 |
| VPCe data processing | — | $154 | — | $307 |
| **Total** | **$340** | **$625** | **$550** | **$1,080** |

The peering vs PrivateLink delta is roughly **$285/mo at 500 GB/day**
and **$500/mo at 1 TB/day**. Almost all of
that delta is AWS networking fees, not Tokonoma-specific.

## Knobs

- **`node_type`**: defaults to `m7g.xlarge` (4 vCPU / 16 GiB, sized for
  up to 500 GB/day). Bump to `m7g.2xlarge` for ~1 TB/day. When you size
  up, raise `indexer.replicaCount` in your Quickwit values overlay to
  scale ingestion throughput.
- **`nodes_max`**: adds capacity and redundancy. The default is `1`; set
  higher when you want node-level HA.
- **`node_az_count = 1`**: pin nodes to one AZ. Required if you want
  same-AZ peering to be free of cross-AZ data transfer charges. Trades
  AZ-level redundancy for cost.
- **Index retention**: set `retentionDays` per index in the chart's
  `telemetryIndexes` values (e.g. `{ name: acme-logs, schema: logs,
  retentionDays: 14 }`). Halve retention to roughly halve S3 storage.
- **Compute Savings Plans**: typically reduce on-demand EC2 by 30–40%.

## Memory-only mode

The default deployment still pays for EKS, workers, the NAT gateway and
workload volumes. It skips Quickwit index storage and ingest traffic.
Attachments add their own S3 costs if enabled. Using `--memory-only`
on a telemetry deployment keeps existing infrastructure and storage charges.

## What's not included

- Customer-side OTel collector running in the apps cluster. Small
  footprint that depends on the apps cluster topology.
- Cross-region transfer charges (if cluster region differs from apps
  region).
- Any Tokonoma platform fee (depends on your contract).
