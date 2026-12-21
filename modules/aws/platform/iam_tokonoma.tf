locals {
  s3_access_enabled = var.enable_telemetry || var.attachments_enabled
}

data "aws_iam_policy_document" "tokonoma_s3" {
  count = local.s3_access_enabled ? 1 : 0

  # Quickwit and memory attachments share tokonoma-sa.
  dynamic "statement" {
    for_each = concat(
      [for bucket in aws_s3_bucket.indexes : { sid = "IndexesBucket", arn = bucket.arn }],
      [for bucket in aws_s3_bucket.attachments : { sid = "AttachmentsBucket", arn = bucket.arn }],
    )
    content {
      sid    = statement.value.sid
      effect = "Allow"
      actions = [
        "s3:GetObject",
        "s3:PutObject",
        "s3:DeleteObject",
        "s3:ListBucket",
        "s3:GetBucketLocation",
      ]
      resources = [
        statement.value.arn,
        "${statement.value.arn}/*",
      ]
    }
  }
}

resource "aws_iam_policy" "tokonoma_s3" {
  count  = local.s3_access_enabled ? 1 : 0
  name   = local.indexer_policy_name
  policy = data.aws_iam_policy_document.tokonoma_s3[0].json
  tags   = local.tags
}

data "aws_iam_policy_document" "indexer_trust" {
  count = local.s3_access_enabled ? 1 : 0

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
      values   = ["system:serviceaccount:${local.namespace}:${local.indexer_sa_name}"]
    }

    condition {
      test     = "StringEquals"
      variable = "${module.eks.oidc_provider}:aud"
      values   = ["sts.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "indexer" {
  count              = local.s3_access_enabled ? 1 : 0
  name               = local.indexer_role_name
  assume_role_policy = data.aws_iam_policy_document.indexer_trust[0].json
  tags               = local.tags
}

resource "aws_iam_role_policy_attachment" "indexer" {
  count      = local.s3_access_enabled ? 1 : 0
  role       = aws_iam_role.indexer[0].name
  policy_arn = aws_iam_policy.tokonoma_s3[0].arn
}

resource "kubernetes_service_account_v1" "indexer" {
  count = local.s3_access_enabled ? 1 : 0

  metadata {
    name      = local.indexer_sa_name
    namespace = kubernetes_namespace_v1.tokonoma.metadata[0].name

    annotations = {
      "eks.amazonaws.com/role-arn" = aws_iam_role.indexer[0].arn
    }
  }
}

moved {
  from = aws_iam_policy.tokonoma_s3
  to   = aws_iam_policy.tokonoma_s3[0]
}

moved {
  from = aws_iam_role.indexer
  to   = aws_iam_role.indexer[0]
}

moved {
  from = aws_iam_role_policy_attachment.indexer
  to   = aws_iam_role_policy_attachment.indexer[0]
}

moved {
  from = kubernetes_service_account_v1.indexer
  to   = kubernetes_service_account_v1.indexer[0]
}
