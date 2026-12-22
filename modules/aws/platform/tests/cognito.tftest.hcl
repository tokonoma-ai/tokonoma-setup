mock_provider "aws" {
  mock_data "aws_availability_zones" {
    defaults = { names = ["us-west-2a", "us-west-2b", "us-west-2c"] }
  }
  mock_data "aws_iam_policy_document" {
    defaults = { json = "{}" }
  }
  mock_resource "aws_cognito_user_pool" {
    override_during = plan
    defaults        = { id = "us-west-2_Example" }
  }
  mock_resource "aws_cognito_user_pool_client" {
    override_during = plan
    defaults        = { id = "example-client", client_secret = "mock-secret" }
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
  tokonoma_chart_version = "0.50.0"
}

run "cognito_disabled_by_default" {
  command = plan

  assert {
    condition = (
      length(aws_cognito_user_pool.toko_mcp) == 0 &&
      length(aws_cognito_resource_server.toko_mcp) == 0 &&
      length(aws_cognito_user_pool_domain.toko_mcp) == 0 &&
      length(aws_cognito_user_pool_client.default) == 0
    )
    error_message = "The default plan must omit all Cognito resources."
  }

  assert {
    condition = (
      output.cognito_user_pool_id == null &&
      output.cognito_token_endpoint == null &&
      output.cognito_default_client_id == null &&
      output.cognito_default_client_secret == null &&
      output.cognito_domain_prefix == null
    )
    error_message = "All Cognito outputs must be null by default."
  }
}

run "cognito_enabled" {
  command = plan

  variables {
    enable_cognito = true
  }

  assert {
    condition = (
      length(aws_cognito_user_pool.toko_mcp) == 1 &&
      length(aws_cognito_resource_server.toko_mcp) == 1 &&
      length(aws_cognito_user_pool_domain.toko_mcp) == 1 &&
      length(aws_cognito_user_pool_client.default) == 1
    )
    error_message = "Opting in must create one pool, resource server, domain and client."
  }

  assert {
    condition = (
      output.cognito_user_pool_id == "us-west-2_Example" &&
      output.cognito_token_endpoint == "https://toko-mcp-acme.auth.us-west-2.amazoncognito.com/oauth2/token" &&
      output.cognito_default_client_id == "example-client" &&
      output.cognito_default_client_secret == "mock-secret" &&
      output.cognito_domain_prefix == "toko-mcp-acme"
    )
    error_message = "Cognito outputs must identify the planned pool, domain and client."
  }
}

run "public_domain_without_cognito_warns" {
  command = plan

  variables {
    toko_mcp_domain = "mcp.example.com"
    hosted_zone_id  = "Z0123456789ABCDEFGHIJ"
  }

  override_resource {
    target          = aws_acm_certificate.toko_mcp
    override_during = plan
    values          = { domain_validation_options = [] }
  }

  expect_failures = [check.public_mcp_auth]

  assert {
    condition     = length(helm_release.lbc) == 1 && length(kubernetes_ingress_v1.toko_mcp) == 1
    error_message = "A public domain must install the controller and create the ingress."
  }
}
