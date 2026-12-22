mock_provider "aws" {
  mock_data "aws_availability_zones" {
    defaults = { names = ["us-west-2a", "us-west-2b", "us-west-2c"] }
  }
  mock_data "aws_iam_policy_document" {
    defaults = { json = "{}" }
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

override_module {
  target = module.eks
  outputs = {
    cluster_name      = "acme"
    oidc_provider     = "oidc.example.com"
    oidc_provider_arn = "arn:aws:iam::123456789012:oidc-provider/oidc.example.com"
  }
}

variables {
  customer               = "acme"
  aws_region             = "us-west-2"
  tokonoma_chart_version = "0.49.1"
}

run "default_subnets" {
  command = plan

  assert {
    condition = (
      length(module.vpc) == 1 && length(aws_vpc_endpoint.s3) == 1 &&
      length(data.aws_subnet.existing) == 0 &&
      module.vpc[0].vpc_cidr_block == "10.64.0.0/16" &&
      length(module.vpc[0].natgw_ids) == 1
    )
    error_message = "The default plan must create one VPC, one NAT gateway and the S3 endpoint."
  }

  assert {
    condition = (
      module.vpc[0].public_subnets_cidr_blocks == tolist(["10.64.0.0/20", "10.64.16.0/20", "10.64.32.0/20"]) &&
      module.vpc[0].private_subnets_cidr_blocks == tolist(["10.64.128.0/20", "10.64.144.0/20", "10.64.160.0/20"])
    )
    error_message = "The default subnets changed."
  }
}

run "large_block_keeps_original_formula" {
  command = plan

  # AWS rejects VPCs larger than /16. Check only the subnet calculation.
  override_module {
    target  = module.vpc
    outputs = { vpc_id = "vpc-12345678" }
  }

  variables {
    vpc_cidr = "10.0.0.0/8"
  }

  assert {
    condition = (
      tolist(local.public_subnets) == tolist([for i in range(var.az_count) : cidrsubnet(var.vpc_cidr, 4, i)]) &&
      tolist(local.private_subnets) == tolist([for i in range(var.az_count) : cidrsubnet(var.vpc_cidr, 4, i + 8)])
    )
    error_message = "Large address blocks must keep the original offsets."
  }
}

run "two_zone_16" {
  command = plan

  variables {
    az_count = 2
  }

  assert {
    condition = (
      module.vpc[0].public_subnets_cidr_blocks == tolist(["10.64.0.0/20", "10.64.16.0/20"]) &&
      module.vpc[0].private_subnets_cidr_blocks == tolist(["10.64.128.0/20", "10.64.144.0/20"])
    )
    error_message = "Two zones must keep the first two subnets of each original range."
  }
}

run "two_zone_20" {
  command = plan

  variables {
    vpc_cidr = "10.0.0.0/20"
    az_count = 2
  }

  assert {
    condition = (
      module.vpc[0].public_subnets_cidr_blocks == tolist(["10.0.0.0/24", "10.0.1.0/24"]) &&
      module.vpc[0].private_subnets_cidr_blocks == tolist(["10.0.8.0/24", "10.0.9.0/24"])
    )
    error_message = "The original /24s must stay at offsets 0, 1, 8 and 9."
  }
}

run "three_zone_22" {
  command = plan

  variables {
    vpc_cidr = "10.0.0.0/22"
  }

  assert {
    condition = (
      module.vpc[0].public_subnets_cidr_blocks == tolist(["10.0.0.0/26", "10.0.0.64/26", "10.0.0.128/26"]) &&
      module.vpc[0].private_subnets_cidr_blocks == tolist(["10.0.2.0/26", "10.0.2.64/26", "10.0.2.128/26"])
    )
    error_message = "A /22 must keep the original /26s."
  }
}

run "three_zone_23" {
  command = plan

  variables {
    vpc_cidr = "10.0.0.0/23"
  }

  assert {
    condition = (
      module.vpc[0].public_subnets_cidr_blocks == tolist(["10.0.0.0/27", "10.0.0.32/27", "10.0.0.64/27"]) &&
      module.vpc[0].private_subnets_cidr_blocks == tolist(["10.0.1.0/27", "10.0.1.32/27", "10.0.1.64/27"])
    )
    error_message = "A /23 still fits the original /27s."
  }
}

run "two_zone_24" {
  command = plan

  variables {
    vpc_cidr = "10.0.0.0/24"
    az_count = 2
  }

  assert {
    condition = (
      module.vpc[0].private_subnets_cidr_blocks == tolist(["10.0.0.0/26", "10.0.0.64/26"]) &&
      module.vpc[0].public_subnets_cidr_blocks == tolist(["10.0.0.128/27", "10.0.0.160/27"])
    )
    error_message = "Expected two private /26s, two public /27s and a spare /26."
  }
}

run "three_zone_24" {
  command = plan

  variables {
    vpc_cidr = "10.0.0.0/24"
  }

  assert {
    condition = (
      module.vpc[0].private_subnets_cidr_blocks == tolist(["10.0.0.0/26", "10.0.0.64/26", "10.0.0.128/26"]) &&
      module.vpc[0].public_subnets_cidr_blocks == tolist(["10.0.0.192/28", "10.0.0.208/28", "10.0.0.224/28"])
    )
    error_message = "Expected three private /26s followed by three public /28s."
  }
}

run "two_zone_25" {
  command = plan

  variables {
    vpc_cidr = "10.0.0.128/25"
    az_count = 2
  }

  assert {
    condition = (
      module.vpc[0].private_subnets_cidr_blocks == tolist(["10.0.0.128/27", "10.0.0.160/27"]) &&
      module.vpc[0].public_subnets_cidr_blocks == tolist(["10.0.0.192/27", "10.0.0.224/27"])
    )
    error_message = "Two zones fit four /27s in the upper half of a /24."
  }
}

run "three_zones_do_not_fit_25" {
  command = plan

  variables {
    vpc_cidr = "10.0.0.0/25"
  }

  expect_failures = [var.vpc_cidr]
}

run "two_zones_do_not_fit_26" {
  command = plan

  variables {
    vpc_cidr = "10.0.0.0/26"
    az_count = 2
  }

  expect_failures = [var.vpc_cidr]
}

run "invalid_vpc" {
  command = plan

  variables {
    vpc_cidr = "invalid"
  }

  expect_failures = [var.vpc_cidr]
}

run "vpc_with_host_bits" {
  command = plan

  variables {
    vpc_cidr = "10.0.0.1/24"
  }

  expect_failures = [var.vpc_cidr]
}

run "ipv6_vpc" {
  command = plan

  variables {
    vpc_cidr = "2001::/16"
  }

  expect_failures = [var.vpc_cidr]
}

run "explicit_subnets_in_zone_order" {
  command = plan

  variables {
    vpc_cidr             = "10.0.0.0/24"
    az_count             = 2
    private_subnet_cidrs = ["10.0.0.128/26", "10.0.0.64/27"]
    public_subnet_cidrs  = ["10.0.0.32/28", "10.0.0.0/27"]
  }

  assert {
    condition = (
      module.vpc[0].private_subnets_cidr_blocks == var.private_subnet_cidrs &&
      module.vpc[0].public_subnets_cidr_blocks == var.public_subnet_cidrs
    )
    error_message = "Keep the exact override CIDRs and their order."
  }
}

run "missing_private" {
  command = plan

  variables {
    az_count            = 2
    public_subnet_cidrs = ["10.64.0.0/28", "10.64.0.16/28"]
  }

  expect_failures = [var.public_subnet_cidrs]
}

run "missing_public" {
  command = plan

  variables {
    az_count             = 2
    private_subnet_cidrs = ["10.64.0.0/26", "10.64.0.64/26"]
  }

  expect_failures = [var.public_subnet_cidrs]
}

run "wrong_count" {
  command = plan

  variables {
    az_count             = 2
    private_subnet_cidrs = ["10.64.0.0/26"]
    public_subnet_cidrs  = ["10.64.0.128/27", "10.64.0.160/27"]
  }

  expect_failures = [var.private_subnet_cidrs]
}

run "small_private" {
  command = plan

  variables {
    az_count             = 2
    private_subnet_cidrs = ["10.64.0.0/28", "10.64.0.64/26"]
    public_subnet_cidrs  = ["10.64.0.128/27", "10.64.0.160/27"]
  }

  expect_failures = [var.private_subnet_cidrs]
}

run "small_public" {
  command = plan

  variables {
    az_count             = 2
    private_subnet_cidrs = ["10.64.0.0/26", "10.64.0.64/26"]
    public_subnet_cidrs  = ["10.64.0.128/29", "10.64.0.160/27"]
  }

  expect_failures = [var.public_subnet_cidrs]
}

run "invalid_cidr" {
  command = plan

  variables {
    az_count             = 2
    private_subnet_cidrs = ["10.64.0.0/26", "10.64.0.64/26"]
    public_subnet_cidrs  = ["invalid", "10.64.0.160/27"]
  }

  expect_failures = [var.public_subnet_cidrs]
}

run "invalid_private_cidr" {
  command = plan

  variables {
    az_count             = 2
    private_subnet_cidrs = ["invalid", "10.64.0.64/26"]
    public_subnet_cidrs  = ["10.64.0.128/27", "10.64.0.160/27"]
  }

  expect_failures = [var.private_subnet_cidrs]
}

run "outside_vpc" {
  command = plan

  variables {
    az_count             = 2
    private_subnet_cidrs = ["10.64.0.0/26", "10.65.0.0/26"]
    public_subnet_cidrs  = ["10.64.0.128/27", "10.64.0.160/27"]
  }

  expect_failures = [var.vpc_cidr]
}

run "public_inside_private" {
  command = plan

  variables {
    az_count             = 2
    private_subnet_cidrs = ["10.64.0.0/26", "10.64.0.64/26"]
    public_subnet_cidrs  = ["10.64.0.32/27", "10.64.0.160/27"]
  }

  expect_failures = [var.vpc_cidr]
}

run "private_inside_public" {
  command = plan

  variables {
    az_count             = 2
    private_subnet_cidrs = ["10.64.0.32/27", "10.64.0.64/26"]
    public_subnet_cidrs  = ["10.64.0.0/26", "10.64.0.160/27"]
  }

  expect_failures = [var.vpc_cidr]
}

run "duplicate_subnet" {
  command = plan

  variables {
    az_count             = 2
    private_subnet_cidrs = ["10.64.0.0/26", "10.64.0.0/26"]
    public_subnet_cidrs  = ["10.64.0.128/27", "10.64.0.160/27"]
  }

  expect_failures = [var.vpc_cidr]
}
