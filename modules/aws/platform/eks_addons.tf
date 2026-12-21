# Core add-on versions per Kubernetes version, so a cluster_version bump moves
# them with the control plane. Values are the versions AWS marks as the default
# for each Kubernetes version (`aws eks describe-addon-versions`), except the
# EBS CSI driver, which uses the latest. Add a row before allowing a new
# cluster_version in variables.tf.
#
# vpc-cni, kube-proxy and coredns were installed by EKS as self-managed
# components on clusters created before this module managed them. Creating the
# add-on with OVERWRITE adopts the existing objects in place.
locals {
  core_addon_versions = {
    "1.35" = {
      vpc_cni    = "v1.22.4-eksbuild.14"
      kube_proxy = "v1.35.3-eksbuild.64"
      coredns    = "v1.13.2-eksbuild.68"
      ebs_csi    = "v1.67.2-eksbuild.1"
    }
    "1.36" = {
      vpc_cni    = "v1.22.4-eksbuild.14"
      kube_proxy = "v1.36.0-eksbuild.60"
      coredns    = "v1.14.7-eksbuild.28"
      ebs_csi    = "v1.67.2-eksbuild.1"
    }
    "1.37" = {
      vpc_cni    = "v1.22.4-eksbuild.14"
      kube_proxy = "v1.37.0-eksbuild.34"
      coredns    = "v1.14.7-eksbuild.28"
      ebs_csi    = "v1.67.2-eksbuild.1"
    }
  }
  addon_versions = local.core_addon_versions[var.cluster_version]
}

# The CNI keeps using the node role's AmazonEKS_CNI_Policy, as the
# self-managed aws-node DaemonSet did.
resource "aws_eks_addon" "vpc_cni" {
  cluster_name  = module.eks.cluster_name
  addon_name    = "vpc-cni"
  addon_version = local.addon_versions.vpc_cni

  resolve_conflicts_on_create = "OVERWRITE"
  resolve_conflicts_on_update = "OVERWRITE"

  tags = local.tags
}

resource "aws_eks_addon" "kube_proxy" {
  cluster_name  = module.eks.cluster_name
  addon_name    = "kube-proxy"
  addon_version = local.addon_versions.kube_proxy

  resolve_conflicts_on_create = "OVERWRITE"
  resolve_conflicts_on_update = "OVERWRITE"

  tags = local.tags
}

resource "aws_eks_addon" "coredns" {
  cluster_name  = module.eks.cluster_name
  addon_name    = "coredns"
  addon_version = local.addon_versions.coredns

  resolve_conflicts_on_create = "OVERWRITE"
  resolve_conflicts_on_update = "OVERWRITE"

  tags = local.tags
}

resource "aws_eks_addon" "pod_identity_agent" {
  cluster_name = module.eks.cluster_name
  addon_name   = "eks-pod-identity-agent"

  resolve_conflicts_on_create = "OVERWRITE"
  resolve_conflicts_on_update = "OVERWRITE"

  tags = local.tags
}

# AmazonEBSCSIDriverEKSClusterScopedPolicy relies on session tags
# (eks-cluster-name, kubernetes-namespace) that only Pod Identity injects.
# IRSA leaves those tags empty and every attach/detach gets denied.
data "aws_iam_policy_document" "ebs_csi_trust" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRole", "sts:TagSession"]
    principals {
      type        = "Service"
      identifiers = ["pods.eks.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "ebs_csi" {
  name               = local.ebs_csi_role_name
  assume_role_policy = data.aws_iam_policy_document.ebs_csi_trust.json
  tags               = local.tags
}

resource "aws_iam_role_policy_attachment" "ebs_csi" {
  role       = aws_iam_role.ebs_csi.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonEBSCSIDriverEKSClusterScopedPolicy"
}

# Create the Pod Identity association BEFORE the addon. The EKS API stores
# associations against (namespace, service_account, cluster) — it doesn't
# require the SA to actually exist yet; it just kicks in when one shows up.
# So creating the association first means the addon's controller pods get
# their credentials at admission via the Pod Identity webhook on the very
# first start, no crashloop, no rollout-restart needed.
resource "aws_eks_pod_identity_association" "ebs_csi" {
  cluster_name    = module.eks.cluster_name
  namespace       = "kube-system"
  service_account = "ebs-csi-controller-sa"
  role_arn        = aws_iam_role.ebs_csi.arn

  depends_on = [
    aws_eks_addon.pod_identity_agent,
    aws_iam_role_policy_attachment.ebs_csi,
  ]
}

resource "aws_eks_addon" "ebs_csi" {
  cluster_name  = module.eks.cluster_name
  addon_name    = "aws-ebs-csi-driver"
  addon_version = local.addon_versions.ebs_csi

  configuration_values = "{}"

  resolve_conflicts_on_create = "OVERWRITE"
  resolve_conflicts_on_update = "OVERWRITE"

  depends_on = [aws_eks_pod_identity_association.ebs_csi]

  tags = local.tags
}
