# Self-managed Tokonoma. Customer applies this module against their own
# AWS account and runs bin/deploy to install the workloads.
#
# Memory-only by default. For telemetry, set enable_telemetry = true
# and choose how your apps reach the indexer.
#
# - **Peered VPCs (recommended)**: apps in one VPC, Tokonoma cluster in
#   another VPC of the same account, connected by VPC peering. OTel
#   collectors target toko-indexer.tokonoma.svc.cluster.local:7281
#   over the peered route. Cheapest at high ingest volume; same-AZ
#   peered traffic is free, while PrivateLink processing fees can run
#   roughly $500–$1,000/mo at 1–2 TB/day. Set the peering connection up
#   outside this module (turnkey peering support is on the roadmap).
#   Pin both sides to one AZ (node_az_count = 1) for max cost benefit.
#   Requires non-overlapping CIDRs.
# - **Single VPC**: apps and cluster share one VPC. Same module config
#   as peered; no peering or routing needed. Unusual but supported.
# - **PrivateLink**: needed when peering doesn't fit (cross-account,
#   overlapping CIDRs, or many apps VPCs ingesting into one cluster).
#   Flip privatelink_enabled to true below and apply
#   examples/aws/ingest-consumer-only/ against your apps VPC, passing
#   the ingest_vpc_endpoint_service_name output from this module.

terraform {
  required_version = ">= 1.9.0"
}

locals {
  # Edit these for your deployment.
  customer   = "acme"
  aws_region = "us-west-2"
}

provider "aws" {
  region = local.aws_region
}

module "tokonoma" {
  source = "git::git@github.com:tokonoma-ai/tokonoma-setup.git//modules/aws/platform?ref=v0.19.0" # x-release-please-version

  customer               = local.customer
  aws_region             = local.aws_region
  tokonoma_chart_version = "0.49.1"

  # Optional. Public ingress or PrivateLink installs the controller automatically.
  # enable_telemetry     = true  # Create the Quickwit index bucket and grant access
  # enable_lb_controller = true  # Install the controller independently

  # Cognito is off by default. Enable it or secure MCP another way before
  # exposing the public API with toko_mcp_domain and hosted_zone_id.
  # enable_cognito  = true
  # toko_mcp_domain = "mcp.acme.example.com"
  # hosted_zone_id  = "Z0123..."

  # PrivateLink ingest requires enable_telemetry = true.
  # Leave false for memory-only, peered or single-VPC setups.
  # Flip to true and uncomment privatelink_allowed_principals if your
  # apps live in a different account, your CIDRs overlap, or you have
  # many apps VPCs fanning into one cluster. Then apply
  # examples/aws/ingest-consumer-only/ in the apps VPC.
  privatelink_enabled = false
  # privatelink_allowed_principals = ["arn:aws:iam::<account-id>:root"]

  # Sizing. Defaults are tuned for ≤ 500 GB/day ingest, see docs/costs.md.
  # node_type     = "m7g.xlarge"   # default, bump to m7g.2xlarge for ~1 TB/day (also raise indexer.replicaCount via overlay)
  # nodes_max     = 1              # default, raise for node-level HA
  # node_az_count = null           # default, set to 1 to pin to one AZ (peered traffic free intra-AZ, loses node-level HA)

  # Network. Change if 10.64.0.0/16 conflicts with your apps VPC.
  # vpc_cidr = "10.64.0.0/16"

  # Full list of variables: modules/aws/platform/variables.tf
}

# bin/render --from-tf=<dir> reads these to render the workload Helm values.
output "customer" {
  value = module.tokonoma.customer
}

output "cluster_name" {
  value = module.tokonoma.cluster_name
}

output "cluster_region" {
  value = module.tokonoma.cluster_region
}

output "s3_bucket" {
  value = module.tokonoma.s3_bucket
}

output "attachments_bucket" {
  value = module.tokonoma.attachments_bucket
}

output "namespace" {
  value = module.tokonoma.namespace
}

output "tokonoma_chart_version" {
  value = module.tokonoma.tokonoma_chart_version
}

output "toko_mcp_url" {
  value = module.tokonoma.toko_mcp_url
}

# bin/render needs both a user pool and public domain to enable Cognito.
# Cognito outputs are null unless enable_cognito = true.
output "cognito_user_pool_id" {
  value = module.tokonoma.cognito_user_pool_id
}

output "cognito_domain_prefix" {
  value = module.tokonoma.cognito_domain_prefix
}

output "google_saml_config" {
  value = module.tokonoma.google_saml_config
}

output "google_saml_acs_url" {
  value = module.tokonoma.google_saml_acs_url
}

output "google_saml_sp_entity_id" {
  value = module.tokonoma.google_saml_sp_entity_id
}

output "cognito_default_client_id" {
  value = module.tokonoma.cognito_default_client_id
}

output "cognito_default_client_secret" {
  value     = module.tokonoma.cognito_default_client_secret
  sensitive = true
}

output "kubeconfig_command" {
  value = module.tokonoma.kubeconfig_command
}

# Apps-side reference (when privatelink_enabled = true). Plug into
# tokonoma_service_name on the ingest-consumer-only example.
output "ingest_vpc_endpoint_service_name" {
  value = module.tokonoma.ingest_vpc_endpoint_service_name
}
