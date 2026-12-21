# The controller chart and its IAM policy move together: bump lbc_version and
# both follow. The policy is fetched at plan time from the matching tag.
locals {
  install_lb_controller = var.enable_lb_controller || local.setup_domain || var.privatelink_enabled
  lbc_version           = "3.5.0"
}

data "http" "lbc_policy" {
  count = local.install_lb_controller ? 1 : 0
  url   = "https://raw.githubusercontent.com/kubernetes-sigs/aws-load-balancer-controller/v${local.lbc_version}/docs/install/iam_policy.json"
}

resource "aws_iam_policy" "lbc" {
  count  = local.install_lb_controller ? 1 : 0
  name   = local.lbc_policy_name
  policy = data.http.lbc_policy[0].response_body
  tags   = local.tags
}

data "aws_iam_policy_document" "lbc_trust" {
  count = local.install_lb_controller ? 1 : 0

  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [module.eks.oidc_provider_arn]
    }

    condition {
      test     = "StringEquals"
      variable = "${module.eks.oidc_provider}:sub"
      values   = ["system:serviceaccount:kube-system:aws-load-balancer-controller"]
    }

    condition {
      test     = "StringEquals"
      variable = "${module.eks.oidc_provider}:aud"
      values   = ["sts.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "lbc" {
  count              = local.install_lb_controller ? 1 : 0
  name               = "AmazonEKSLoadBalancerControllerRole-${local.cluster_name}"
  assume_role_policy = data.aws_iam_policy_document.lbc_trust[0].json
  tags               = local.tags
}

resource "aws_iam_role_policy_attachment" "lbc" {
  count      = local.install_lb_controller ? 1 : 0
  role       = aws_iam_role.lbc[0].name
  policy_arn = aws_iam_policy.lbc[0].arn
}

resource "kubernetes_service_account_v1" "lbc" {
  count = local.install_lb_controller ? 1 : 0

  metadata {
    name      = "aws-load-balancer-controller"
    namespace = "kube-system"

    annotations = {
      "eks.amazonaws.com/role-arn" = aws_iam_role.lbc[0].arn
    }
  }

  depends_on = [module.eks]
}

resource "helm_release" "lbc" {
  count      = local.install_lb_controller ? 1 : 0
  name       = "aws-load-balancer-controller"
  repository = "https://aws.github.io/eks-charts"
  chart      = "aws-load-balancer-controller"
  version    = local.lbc_version
  namespace  = "kube-system"

  set = [
    {
      name  = "clusterName"
      value = module.eks.cluster_name
    },
    {
      name  = "serviceAccount.create"
      value = "false"
    },
    {
      name  = "serviceAccount.name"
      value = "aws-load-balancer-controller"
    },
  ]

  depends_on = [
    kubernetes_service_account_v1.lbc,
    aws_iam_role_policy_attachment.lbc,
  ]
}

moved {
  from = aws_iam_policy.lbc
  to   = aws_iam_policy.lbc[0]
}

moved {
  from = aws_iam_role.lbc
  to   = aws_iam_role.lbc[0]
}

moved {
  from = aws_iam_role_policy_attachment.lbc
  to   = aws_iam_role_policy_attachment.lbc[0]
}

moved {
  from = kubernetes_service_account_v1.lbc
  to   = kubernetes_service_account_v1.lbc[0]
}

moved {
  from = helm_release.lbc
  to   = helm_release.lbc[0]
}
