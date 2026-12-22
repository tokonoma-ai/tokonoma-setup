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

override_resource {
  target          = module.eks.aws_iam_openid_connect_provider.oidc_provider
  override_during = plan
  values          = { arn = "arn:aws:iam::123456789012:oidc-provider/oidc.example.com" }
}

override_resource {
  target          = aws_s3_bucket.indexes
  override_during = plan
  values          = { arn = "arn:aws:s3:::acme-tokonoma-indexes" }
}

override_resource {
  target          = aws_s3_bucket.attachments
  override_during = plan
  values          = { arn = "arn:aws:s3:::acme-tokonoma-attachments" }
}

override_resource {
  target          = aws_iam_role.indexer
  override_during = plan
  values          = { arn = "arn:aws:iam::123456789012:role/TokonomaS3AccessRole-acme" }
}

variables {
  customer               = "acme"
  aws_region             = "us-west-2"
  tokonoma_chart_version = "0.50.0"
}

run "minimal_by_default" {
  command = plan

  assert {
    condition = (
      module.eks.oidc_provider_arn == null &&
      length(aws_s3_bucket.indexes) == 0 &&
      length(aws_s3_bucket.attachments) == 0 &&
      length(aws_iam_policy.tokonoma_s3) == 0 &&
      length(aws_iam_role.indexer) == 0 &&
      length(aws_iam_role_policy_attachment.indexer) == 0 &&
      length(kubernetes_service_account_v1.indexer) == 0 &&
      output.s3_bucket == null && output.attachments_bucket == null && output.indexer_role_arn == null
    )
    error_message = "The default plan must omit the OIDC provider, both buckets, their permissions and tokonoma-sa."
  }

  assert {
    condition = (
      length(data.http.lbc_policy) == 0 &&
      length(aws_iam_policy.lbc) == 0 &&
      length(aws_iam_role.lbc) == 0 &&
      length(aws_iam_role_policy_attachment.lbc) == 0 &&
      length(kubernetes_service_account_v1.lbc) == 0 &&
      length(helm_release.lbc) == 0
    )
    error_message = "The default plan must skip the load balancer controller and its policy download."
  }
}

run "telemetry_only" {
  command = plan

  variables {
    enable_telemetry = true
  }

  assert {
    condition = (
      module.eks.oidc_provider_arn != null &&
      output.s3_bucket == "acme-tokonoma-indexes" && output.attachments_bucket == null &&
      output.indexer_role_arn == "arn:aws:iam::123456789012:role/TokonomaS3AccessRole-acme" &&
      kubernetes_service_account_v1.indexer[0].metadata[0].name == "tokonoma-sa" &&
      one(data.aws_iam_policy_document.tokonoma_s3[0].statement).resources == toset([
        "arn:aws:s3:::acme-tokonoma-indexes", "arn:aws:s3:::acme-tokonoma-indexes/*"
      ]) &&
      length(helm_release.lbc) == 0
    )
    error_message = "Telemetry alone must enable IRSA, grant access only to the indexes bucket and skip the controller."
  }
}

run "attachments_only" {
  command = plan

  variables {
    attachments_enabled = true
  }

  assert {
    condition = (
      module.eks.oidc_provider_arn != null &&
      output.s3_bucket == null && output.indexer_role_arn == null &&
      output.attachments_bucket == "acme-tokonoma-attachments" &&
      length(aws_iam_policy.tokonoma_s3) == 1 &&
      length(aws_iam_role.indexer) == 1 &&
      length(aws_iam_role_policy_attachment.indexer) == 1 &&
      kubernetes_service_account_v1.indexer[0].metadata[0].name == "tokonoma-sa" &&
      one(data.aws_iam_policy_document.tokonoma_s3[0].statement).resources == toset([
        "arn:aws:s3:::acme-tokonoma-attachments", "arn:aws:s3:::acme-tokonoma-attachments/*"
      ])
    )
    error_message = "Attachments alone must enable IRSA, grant tokonoma-sa access only to attachments and hide the indexer outputs."
  }
}

run "both_buckets" {
  command = plan

  variables {
    enable_telemetry    = true
    attachments_enabled = true
  }

  assert {
    condition = (
      length(aws_iam_role.indexer) == 1 &&
      toset(data.aws_iam_policy_document.tokonoma_s3[0].statement[*].sid) == toset(["IndexesBucket", "AttachmentsBucket"])
    )
    error_message = "Both buckets must share one role with a statement for each bucket."
  }
}

run "controller_only" {
  command = plan

  variables {
    enable_lb_controller = true
  }

  assert {
    condition = (
      module.eks.oidc_provider_arn != null &&
      length(aws_iam_policy.lbc) == 1 &&
      length(aws_iam_role.lbc) == 1 &&
      length(aws_iam_role_policy_attachment.lbc) == 1 &&
      length(kubernetes_service_account_v1.lbc) == 1 &&
      length(helm_release.lbc) == 1 &&
      length(kubernetes_ingress_v1.toko_mcp) == 0 &&
      length(kubernetes_service_v1.ingest) == 0
    )
    error_message = "The controller must enable IRSA even without a public domain or PrivateLink."
  }
}

run "privatelink_requires_telemetry" {
  command = plan

  variables {
    privatelink_enabled = true
  }

  expect_failures = [var.privatelink_enabled]
}

run "privatelink_installs_controller" {
  command = plan

  variables {
    enable_telemetry    = true
    privatelink_enabled = true
  }

  assert {
    condition     = length(helm_release.lbc) == 1 && length(kubernetes_service_v1.ingest) == 1
    error_message = "PrivateLink must install the controller and the ingest service."
  }
}
