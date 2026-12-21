# Apps-side counterpart to the platform module when PrivateLink is on.
# Customer runs this in their apps VPC, passing the ingest VPC endpoint
# service name from the platform apply (or from Tokonoma's handoff in
# BYOC).
#
# Use when:
# - **BYOC**: Tokonoma applies the platform module in your account and
#   sends you `tokonoma_service_name` to plug in below.
# - **Self-managed PrivateLink**: set `enable_telemetry = true` and
#   `privatelink_enabled = true` in examples/aws/self-managed/.
#   Apply this in your apps VPC
#   with `tokonoma_service_name` set to the
#   `ingest_vpc_endpoint_service_name` output of that root.

terraform {
  required_version = ">= 1.6.0"
}

locals {
  # Edit these for your deployment.
  aws_region   = "us-west-2"
  private_zone = "tokonoma.internal"

  # Apps VPC where your applications run. The ingest VPC endpoint's ENIs
  # are placed in apps_private_subnet_ids.
  apps_vpc_id             = "vpc-xxxxxxxx"
  apps_private_subnet_ids = ["subnet-xxxxxxxx", "subnet-xxxxxxxx"]

  # PrivateLink service name. From Tokonoma's handoff in BYOC, or from the
  # ingest_vpc_endpoint_service_name output of your platform apply for
  # self-managed. Looks like com.amazonaws.vpce.us-west-2.vpce-svc-xxxxx.
  tokonoma_service_name = "com.amazonaws.vpce.us-west-2.vpce-svc-xxxxx"
}

provider "aws" {
  region = local.aws_region
}

resource "aws_security_group" "otel_egress" {
  name        = "otel-ingest-egress"
  description = "OTel collector egress to Tokonoma ingest VPC endpoint."
  vpc_id      = local.apps_vpc_id

  ingress {
    description = "OTLP gRPC from apps VPC."
    from_port   = 7281
    to_port     = 7281
    protocol    = "tcp"
    cidr_blocks = ["10.0.0.0/8"] # tighten to apps-VPC CIDR in real usage
  }
}

resource "aws_route53_zone" "internal" {
  name = local.private_zone

  vpc {
    vpc_id = local.apps_vpc_id
  }
}

module "tokonoma_ingest" {
  source = "git::git@github.com:tokonoma-ai/tokonoma-setup.git//modules/aws/ingest-consumer?ref=v0.18.0" # x-release-please-version

  vpc_id                    = local.apps_vpc_id
  subnet_ids                = local.apps_private_subnet_ids
  tokonoma_service_name     = local.tokonoma_service_name
  security_group_ids        = [aws_security_group.otel_egress.id]
  private_hosted_zone_id    = aws_route53_zone.internal.id
  private_dns_name          = "ingest.${local.private_zone}"
  create_private_dns_record = true
}

output "otel_exporter_endpoint" {
  value = module.tokonoma_ingest.otel_exporter_endpoint
}
