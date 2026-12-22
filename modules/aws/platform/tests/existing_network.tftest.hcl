mock_provider "aws" {
  mock_data "aws_iam_session_context" {
    defaults = { issuer_arn = "arn:aws:iam::123456789012:role/test" }
  }
  mock_data "aws_partition" {
    defaults = { partition = "aws" }
  }
  mock_data "aws_caller_identity" {
    defaults = { arn = "arn:aws:iam::123456789012:role/test" }
  }
  mock_data "aws_availability_zones" {
    defaults = { names = ["us-west-2a", "us-west-2b", "us-west-2c"] }
  }
  mock_data "aws_iam_policy_document" {
    defaults = { json = "{}" }
  }
  mock_data "aws_subnet" {
    defaults = { vpc_id = "vpc-12345678", availability_zone = "us-west-2a" }
  }
}

mock_provider "http" {
  mock_data "http" {
    defaults = { response_body = "{}" }
  }
}
mock_provider "helm" {}
mock_provider "kubernetes" {}
mock_provider "null" {}
mock_provider "tls" {}

override_data {
  target = data.aws_subnet.existing["subnet-10000002"]
  values = { vpc_id = "vpc-12345678", availability_zone = "us-west-2b" }
}

override_data {
  target = data.aws_subnet.existing["subnet-10000003"]
  values = { vpc_id = "vpc-12345678", availability_zone = "us-west-2c" }
}

override_data {
  target = data.aws_subnet.existing["subnet-20000002"]
  values = { vpc_id = "vpc-12345678", availability_zone = "us-west-2b" }
}

override_data {
  target = data.aws_subnet.existing["subnet-20000003"]
  values = { vpc_id = "vpc-12345678", availability_zone = "us-west-2c" }
}

variables {
  customer                          = "acme"
  aws_region                        = "us-west-2"
  tokonoma_chart_version            = "0.50.0"
  enable_telemetry                  = false
  existing_vpc_id                   = "vpc-12345678"
  existing_control_plane_subnet_ids = ["subnet-10000001", "subnet-10000002", "subnet-10000003"]
  existing_workload_subnet_ids      = ["subnet-20000003", "subnet-20000001", "subnet-20000002"]
}

run "private_cluster_in_existing_network" {
  command = plan

  assert {
    condition     = length(module.vpc) == 0 && length(aws_vpc_endpoint.s3) == 0
    error_message = "An existing network must skip the VPC module and the S3 gateway endpoint."
  }

  assert {
    condition = (
      output.vpc_id == "vpc-12345678" &&
      local.control_plane_subnet_ids == var.existing_control_plane_subnet_ids &&
      local.workload_subnet_ids == var.existing_workload_subnet_ids &&
      local.node_subnet_ids == var.existing_workload_subnet_ids
    )
    error_message = "Use the supplied VPC, separate control plane subnets and all workload subnets for workers."
  }

  assert {
    condition = (
      length(helm_release.lbc) == 0 && length(kubernetes_ingress_v1.toko_mcp) == 0 &&
      length(kubernetes_service_v1.ingest) == 0 && length(aws_vpc_endpoint_service.ingest) == 0 &&
      output.s3_bucket == null && output.toko_mcp_url == null
    )
    error_message = "A private install must skip telemetry, ingress, the controller and PrivateLink."
  }
}

run "first_two_workload_zones" {
  command = plan

  variables {
    existing_workload_subnet_ids = ["subnet-20000001", "subnet-20000004", "subnet-20000003", "subnet-20000002"]
    node_az_count                = 2
  }

  assert {
    condition = (
      local.workload_subnet_ids == var.existing_workload_subnet_ids &&
      tolist(local.node_subnet_ids) == tolist(["subnet-20000001", "subnet-20000004", "subnet-20000003"])
    )
    error_message = "Limit only workers to the first two distinct zones in workload list order."
  }
}

run "two_zones_without_az_count" {
  command = plan

  variables {
    existing_control_plane_subnet_ids = ["subnet-10000001", "subnet-10000002"]
    existing_workload_subnet_ids      = ["subnet-20000003", "subnet-20000002"]
  }

  assert {
    condition     = local.node_subnet_ids == var.existing_workload_subnet_ids
    error_message = "The default az_count must not require three existing zones."
  }
}

run "optional_load_balancers_without_managed_network" {
  command = plan

  variables {
    enable_telemetry    = true
    privatelink_enabled = true
    enable_cognito      = true
    toko_mcp_domain     = "mcp.example.com"
    hosted_zone_id      = "Z0123456789ABCDEFGHIJ"
  }

  override_resource {
    target          = aws_acm_certificate.toko_mcp
    override_during = plan
    values          = { domain_validation_options = [] }
  }

  assert {
    condition = (
      length(module.vpc) == 0 && length(aws_vpc_endpoint.s3) == 0 &&
      length(helm_release.lbc) == 1 && length(kubernetes_ingress_v1.toko_mcp) == 1 &&
      length(kubernetes_service_v1.ingest) == 1 && length(aws_vpc_endpoint_service.ingest) == 1 &&
      length(null_resource.drain_ingest_on_destroy) == 1 && length(null_resource.pvc_cleanup_on_destroy) == 1
    )
    error_message = "Ingress and PrivateLink must keep both cleanup hooks without creating a VPC or S3 endpoint."
  }
}

run "managed_workers_in_one_zone" {
  command = plan

  override_module {
    target = module.vpc
    outputs = {
      vpc_id                  = "vpc-12345678"
      private_subnets         = ["subnet-10000001", "subnet-10000002", "subnet-10000003"]
      private_route_table_ids = ["rtb-12345678"]
    }
  }

  variables {
    existing_vpc_id                   = null
    existing_control_plane_subnet_ids = null
    existing_workload_subnet_ids      = null
    node_az_count                     = 1
  }

  assert {
    condition = (
      output.vpc_id == "vpc-12345678" &&
      aws_vpc_endpoint.s3[0].route_table_ids == toset(["rtb-12345678"]) &&
      tolist(local.control_plane_subnet_ids) == tolist(["subnet-10000001", "subnet-10000002", "subnet-10000003"]) &&
      tolist(local.node_subnet_ids) == tolist(["subnet-10000001"])
    )
    error_message = "Pin workers to the first private subnet and keep the control plane in all zones."
  }
}

run "missing_vpc" {
  command = plan
  variables {
    existing_vpc_id = null
  }
  expect_failures = [var.existing_vpc_id]
}

run "missing_control_plane" {
  command = plan
  variables {
    existing_control_plane_subnet_ids = null
  }
  expect_failures = [var.existing_vpc_id]
}

run "missing_workloads" {
  command = plan
  variables {
    existing_workload_subnet_ids = null
  }
  expect_failures = [var.existing_vpc_id]
}

run "empty_workloads" {
  command = plan
  variables {
    existing_workload_subnet_ids = []
  }
  expect_failures = [var.existing_workload_subnet_ids]
}

run "one_control_plane_zone" {
  command = plan
  variables {
    existing_control_plane_subnet_ids = ["subnet-10000001", "subnet-10000004"]
  }
  expect_failures = [var.existing_vpc_id]
}

run "workload_outside_vpc" {
  command = plan
  override_data {
    target = data.aws_subnet.existing["subnet-20000001"]
    values = { vpc_id = "vpc-87654321", availability_zone = "us-west-2a" }
  }
  expect_failures = [var.existing_vpc_id]
}

run "control_plane_outside_vpc" {
  command = plan
  override_data {
    target = data.aws_subnet.existing["subnet-10000001"]
    values = { vpc_id = "vpc-87654321", availability_zone = "us-west-2a" }
  }
  expect_failures = [var.existing_vpc_id]
}

run "explicit_default_vpc_cidr_conflicts" {
  command = plan
  variables {
    vpc_cidr = "10.64.0.0/16"
  }
  expect_failures = [var.vpc_cidr]
}

run "subnet_cidrs_conflict" {
  command = plan
  variables {
    private_subnet_cidrs = ["10.64.0.0/20", "10.64.16.0/20", "10.64.32.0/20"]
    public_subnet_cidrs  = ["10.64.128.0/20", "10.64.144.0/20", "10.64.160.0/20"]
  }
  expect_failures = [var.public_subnet_cidrs]
}

run "private_cidrs_alone_conflict" {
  command = plan
  variables {
    private_subnet_cidrs = ["10.64.0.0/20", "10.64.16.0/20", "10.64.32.0/20"]
  }
  expect_failures = [var.public_subnet_cidrs]
}

run "public_cidrs_alone_conflict" {
  command = plan
  variables {
    public_subnet_cidrs = ["10.64.128.0/20", "10.64.144.0/20", "10.64.160.0/20"]
  }
  expect_failures = [var.public_subnet_cidrs]
}

run "too_many_node_zones" {
  command = plan
  variables {
    existing_workload_subnet_ids = ["subnet-20000001", "subnet-20000004"]
    node_az_count                = 2
  }
  expect_failures = [var.node_az_count]
}

run "private_api_only" {
  command = plan
  variables {
    enable_public_eks_api = false
    private_eks_api_cidrs = ["10.0.8.0/24"]
  }
}

run "private_api_without_cidrs" {
  command = plan
  variables {
    enable_public_eks_api = false
  }
  expect_failures = [var.enable_public_eks_api]
}

run "invalid_private_api_cidr" {
  command = plan
  variables {
    private_eks_api_cidrs = ["10.0.8.0"]
  }
  expect_failures = [var.private_eks_api_cidrs]
}
