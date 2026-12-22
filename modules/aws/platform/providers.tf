provider "aws" {
  region = var.aws_region

  dynamic "assume_role" {
    for_each = var.role_arn != null ? [1] : []
    content {
      role_arn     = var.role_arn
      external_id  = var.external_id
      session_name = "tokonoma-terraform"
    }
  }
}

# Internal clusters: refresh the EKS auth token on every kubernetes/helm call
# via `aws eks get-token`. Avoids the 15-min expiry on the cached
# aws_eks_cluster_auth data source — long applies (e.g. ~16 min when the
# ebs-csi addon takes ~5 min) otherwise hit Unauthorized on resources that
# create late, like the gp3 storage class.
#
# BYOC: aws eks get-token doesn't support --external-id, and threading the
# operator's assume-role chain through the kubernetes provider's exec is
# fragile. Fall back to the data source — it's resolved through the AWS
# terraform provider, which already has assume_role + external_id wired up.
data "aws_eks_cluster_auth" "this" {
  count = var.role_arn == null ? 0 : 1
  name  = module.eks.cluster_name
}

provider "kubernetes" {
  host                   = module.eks.cluster_endpoint
  cluster_ca_certificate = base64decode(module.eks.cluster_certificate_authority_data)
  token                  = var.role_arn == null ? null : data.aws_eks_cluster_auth.this[0].token

  dynamic "exec" {
    for_each = var.role_arn == null ? [1] : []
    content {
      api_version = "client.authentication.k8s.io/v1beta1"
      command     = "aws"
      args        = ["eks", "get-token", "--cluster-name", module.eks.cluster_name, "--region", var.aws_region]
    }
  }
}

# Helm provider 3: `kubernetes` is a nested object and `exec` an attribute, so
# the internal/BYOC switch is a conditional instead of a dynamic block.
provider "helm" {
  kubernetes = {
    host                   = module.eks.cluster_endpoint
    cluster_ca_certificate = base64decode(module.eks.cluster_certificate_authority_data)
    token                  = var.role_arn == null ? null : data.aws_eks_cluster_auth.this[0].token

    exec = var.role_arn == null ? {
      api_version = "client.authentication.k8s.io/v1beta1"
      command     = "aws"
      args        = ["eks", "get-token", "--cluster-name", module.eks.cluster_name, "--region", var.aws_region]
    } : null
  }
}

data "aws_caller_identity" "current" {}

moved {
  from = data.aws_availability_zones.available
  to   = data.aws_availability_zones.available[0]
}

data "aws_availability_zones" "available" {
  count = local.use_existing_vpc ? 0 : 1
  state = "available"
}
