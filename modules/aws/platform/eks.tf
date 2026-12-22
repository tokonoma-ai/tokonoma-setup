module "eks" {
  source  = "terraform-aws-modules/eks/aws"
  version = "~> 21.0"

  name               = local.cluster_name
  kubernetes_version = var.cluster_version

  vpc_id                   = local.vpc_id
  subnet_ids               = local.workload_subnet_ids
  control_plane_subnet_ids = local.control_plane_subnet_ids

  endpoint_public_access = var.enable_public_eks_api

  # EKS opens the private endpoint only to the cluster and its nodes.
  security_group_additional_rules = length(var.private_eks_api_cidrs) == 0 ? {} : {
    ingress_private_api = {
      description = "EKS private API access"
      type        = "ingress"
      from_port   = 443
      to_port     = 443
      protocol    = "tcp"
      cidr_blocks = var.private_eks_api_cidrs
    }
  }

  # Admin identity. By default the EKS module grants cluster-admin to whoever
  # runs `terraform apply` (caller identity) and likewise makes that caller the
  # KMS key administrator — so the access entry + KMS policy churn every time a
  # different operator applies. When cluster_admin_principal_arns is set, pin
  # both to that explicit list instead (no caller dependency). Empty list keeps
  # the legacy caller-derived behavior, replicating the module's own default.
  enable_cluster_creator_admin_permissions = length(var.cluster_admin_principal_arns) == 0

  access_entries = {
    for arn in var.cluster_admin_principal_arns : arn => {
      principal_arn = arn
      policy_associations = {
        cluster_admin = {
          policy_arn   = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSClusterAdminPolicy"
          access_scope = { type = "cluster" }
        }
      }
    }
  }

  kms_key_administrators = length(var.cluster_admin_principal_arns) > 0 ? var.cluster_admin_principal_arns : [data.aws_caller_identity.current.arn]

  # No CloudWatch. Cluster activity is observed through the in-cluster OTel /
  # Quickwit pipeline; the EKS module's default control-plane log group adds
  # cost without giving Tokonoma anything it needs.
  enabled_log_types           = []
  create_cloudwatch_log_group = false

  enable_irsa = local.enable_irsa

  # The EKS module v20 default `node_security_group` only self-allows TCP
  # 1025-65535 between nodes. That blocks pod-to-pod traffic on privileged
  # ports (notably HTTP/80, which sock-shop microservices use) whenever the
  # pods land on different nodes. SGs drop at the hypervisor, so the symptom
  # looks like silent VPC packet loss. Open all-TCP self-ingress to restore
  # the pre-v20 behavior most clusters expect.
  node_security_group_additional_rules = {
    ingress_self_all_tcp = {
      description = "Pod-to-pod all-TCP across nodes (privileged + ephemeral)"
      type        = "ingress"
      from_port   = 0
      to_port     = 65535
      protocol    = "tcp"
      self        = true
    }
  }

  eks_managed_node_groups = {
    (local.nodegroup_name) = {
      ami_type       = var.node_ami_type
      instance_types = [var.node_type]
      subnet_ids     = local.node_subnet_ids

      min_size     = var.nodes_min
      max_size     = var.nodes_max
      desired_size = var.nodes_desired

      # v21 defaults the node group to the newest AMI release, which would
      # replace every node on the next apply. AMI updates stay a deliberate
      # change: bump the release version on purpose, not as a side effect.
      use_latest_ami_release_version = false

      # Keep the IMDS hop limit at 2 (v21 defaults to 1). At 1, pods on the pod
      # network cannot reach instance metadata; the AWS Load Balancer Controller
      # looks up its VPC ID there unless given vpcId. Moving to 1 is a separate
      # hardening change.
      metadata_options = {
        http_endpoint               = "enabled"
        http_tokens                 = "required"
        http_put_response_hop_limit = 2
      }

      # No EC2 detailed monitoring — same reasoning as the no-CloudWatch
      # comment above. The module default is true, which switches the launch
      # template to 1-min metrics and bills against CloudWatch's free-tier
      # MetricMonitorUsage line. Basic 5-min hypervisor metrics stay on (and
      # remain free).
      enable_monitoring = false
    }
  }

  tags = local.tags
}
