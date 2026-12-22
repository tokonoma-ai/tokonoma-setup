data "aws_subnet" "existing" {
  for_each = toset(concat(
    coalesce(var.existing_control_plane_subnet_ids, []),
    coalesce(var.existing_workload_subnet_ids, [])
  ))
  id = each.key
}

moved {
  from = module.vpc
  to   = module.vpc[0]
}

module "vpc" {
  count   = local.use_existing_vpc ? 0 : 1
  source  = "terraform-aws-modules/vpc/aws"
  version = "~> 6.0"

  name = local.cluster_name
  cidr = local.vpc_cidr

  azs             = local.azs
  public_subnets  = local.public_subnets
  private_subnets = local.private_subnets

  # Leave AWS defaults unmanaged so the role cannot claim untagged resources.
  manage_default_security_group = false
  manage_default_route_table    = false
  manage_default_network_acl    = false

  enable_nat_gateway   = true
  single_nat_gateway   = true
  enable_dns_hostnames = true

  # EKS + LB controller need these subnet tags to place the ALB in public
  # subnets and cluster-internal ELBs in private ones.
  public_subnet_tags = {
    "kubernetes.io/role/elb" = 1
  }
  private_subnet_tags = {
    "kubernetes.io/role/internal-elb" = 1
  }

  tags = local.tags
}

moved {
  from = aws_vpc_endpoint.s3
  to   = aws_vpc_endpoint.s3[0]
}

# Gateway VPC endpoint for S3. Quickwit reads/writes splits to S3 from the
# cluster; without this the traffic flows through the NAT Gateway and accrues
# data-processing charges. Gateway endpoints are free and route directly over
# the AWS backbone.
resource "aws_vpc_endpoint" "s3" {
  count             = length(module.vpc)
  vpc_id            = module.vpc[0].vpc_id
  service_name      = "com.amazonaws.${var.aws_region}.s3"
  vpc_endpoint_type = "Gateway"
  route_table_ids   = module.vpc[0].private_route_table_ids

  tags = merge(local.tags, {
    Name = "${local.cluster_name}-s3-gateway"
  })
}
