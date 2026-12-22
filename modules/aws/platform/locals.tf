locals {
  enable_irsa  = local.s3_access_enabled || local.install_lb_controller
  cluster_name = coalesce(var.cluster_name, var.customer)
  bucket_name  = coalesce(var.s3_bucket_name, "${var.customer}-tokonoma-indexes")
  # Memory attachments live in their own bucket, separate from Quickwit's
  # indexes (different lifecycle / ops blast radius).
  attachments_bucket_name = "${var.customer}-tokonoma-attachments"
  cognito_domain_prefix   = coalesce(var.cognito_domain_prefix, "toko-mcp-${var.customer}")
  namespace               = var.namespace
  nodegroup_name          = "workers"

  indexer_sa_name     = "tokonoma-sa"
  indexer_policy_name = "TokonomaS3Access-${local.cluster_name}"
  indexer_role_name   = "TokonomaS3AccessRole-${local.cluster_name}"
  ebs_csi_role_name   = "AmazonEKS_EBS_CSI_DriverRole_${local.cluster_name}"
  lbc_policy_name     = "AWSLoadBalancerControllerIAMPolicy-${local.cluster_name}"
  cognito_pool_name   = "toko-mcp-users"

  use_existing_vpc         = var.existing_vpc_id != null
  vpc_id                   = local.use_existing_vpc ? var.existing_vpc_id : module.vpc[0].vpc_id
  workload_subnet_ids      = local.use_existing_vpc ? var.existing_workload_subnet_ids : module.vpc[0].private_subnets
  control_plane_subnet_ids = local.use_existing_vpc ? var.existing_control_plane_subnet_ids : local.workload_subnet_ids

  # Keep the caller's zone order, including multiple workload subnets in one zone.
  azs = local.use_existing_vpc ? [
    for id in var.existing_workload_subnet_ids : data.aws_subnet.existing[id].availability_zone
  ] : slice(data.aws_availability_zones.available[0].names, 0, var.az_count)
  workload_zones = distinct(local.azs)
  node_subnet_ids = var.node_az_count == null ? local.workload_subnet_ids : [
    for i, id in local.workload_subnet_ids : id if index(local.workload_zones, local.azs[i]) < var.node_az_count
  ]

  # Leave the input null so an explicit default CIDR still conflicts with an existing VPC.
  default_vpc_cidr = "10.64.0.0/16"
  vpc_cidr         = coalesce(var.vpc_cidr, local.default_vpc_cidr)

  # Keep the original offsets while each subnet is at least a /27.
  vpc_prefix = tonumber(split("/", local.vpc_cidr)[1])
  compact    = local.vpc_prefix > 23

  # Pack private quarters first, then public /27s (two zones) or /28s (three).
  public_bits = (var.az_count == 2 ? 27 : 28) - local.vpc_prefix
  packed_subnets = local.compact ? cidrsubnets(local.vpc_cidr, concat(
    [for i in range(var.az_count) : 2],
    [for i in range(var.az_count) : local.public_bits]
  )...) : []

  private_subnets = var.private_subnet_cidrs != null ? var.private_subnet_cidrs : [
    for i in range(var.az_count) : local.compact ? local.packed_subnets[i] : cidrsubnet(local.vpc_cidr, 4, i + 8)
  ]
  public_subnets = var.public_subnet_cidrs != null ? var.public_subnet_cidrs : [
    for i in range(var.az_count) : local.compact ? local.packed_subnets[var.az_count + i] : cidrsubnet(local.vpc_cidr, 4, i)
  ]

  subnet_overrides = var.public_subnet_cidrs == null ? [] : [
    for cidr in concat(var.private_subnet_cidrs, var.public_subnet_cidrs) : {
      address = cidrhost(cidr, 0)
      prefix  = tonumber(split("/", cidr)[1])
    }
  ]

  tags = {
    Customer  = var.customer
    Cluster   = local.cluster_name
    ManagedBy = "terraform"
  }

  # ---------------------------------------------------------------------------
  # Shared preamble for `local-exec` provisioners that need a working kubeconfig
  # against this cluster. Sets a module-local KUBECONFIG (so the user's global
  # one isn't overwritten), and, for BYOC, assumes the customer role — the AWS
  # provider assumes it inside TF, but local-exec inherits only the ambient
  # shell env, so we re-do it here.
  #
  # Callers pass CLUSTER_NAME, AWS_REGION, ROLE_ARN, EXTERNAL_ID via `environment`.
  # ---------------------------------------------------------------------------
  kubeconfig_setup = <<-EOT
    set -euo pipefail
    command -v kubectl >/dev/null 2>&1 || { echo "kubectl not on PATH" >&2; exit 1; }
    command -v aws     >/dev/null 2>&1 || { echo "aws not on PATH"     >&2; exit 1; }

    export KUBECONFIG="${path.module}/.kubeconfig-$${CLUSTER_NAME}"
    trap 'rm -f "$KUBECONFIG"' EXIT

    if [[ -n "$${ROLE_ARN:-}" ]]; then
      EXT_ID_ARG=()
      if [[ -n "$${EXTERNAL_ID:-}" ]]; then
        EXT_ID_ARG=(--external-id "$EXTERNAL_ID")
      fi
      CREDS=$(aws sts assume-role \
        --role-arn "$ROLE_ARN" \
        --role-session-name tokonoma-tf-local-exec \
        "$${EXT_ID_ARG[@]}" \
        --query 'Credentials.[AccessKeyId,SecretAccessKey,SessionToken]' \
        --output text)
      AWS_ACCESS_KEY_ID=$(echo "$CREDS" | cut -f1)
      AWS_SECRET_ACCESS_KEY=$(echo "$CREDS" | cut -f2)
      AWS_SESSION_TOKEN=$(echo "$CREDS" | cut -f3)
      export AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY AWS_SESSION_TOKEN
    fi

    aws eks update-kubeconfig \
      --name "$CLUSTER_NAME" \
      --region "$AWS_REGION" \
      --kubeconfig "$KUBECONFIG" >/dev/null
  EOT
}
