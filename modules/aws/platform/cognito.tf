resource "aws_cognito_user_pool" "toko_mcp" {
  count = var.enable_cognito ? 1 : 0
  name  = local.cognito_pool_name
  tags  = local.tags
}

resource "aws_cognito_resource_server" "toko_mcp" {
  count        = var.enable_cognito ? 1 : 0
  user_pool_id = aws_cognito_user_pool.toko_mcp[0].id
  identifier   = "toko-mcp"
  name         = "Toko MCP API"

  scope {
    scope_name        = "query"
    scope_description = "Query logs."
  }
}

# Hosted domain prefixes are globally unique per region. If this errors on
# apply with InvalidParameterException, pick a unique prefix via tfvars.
resource "aws_cognito_user_pool_domain" "toko_mcp" {
  count        = var.enable_cognito ? 1 : 0
  user_pool_id = aws_cognito_user_pool.toko_mcp[0].id
  domain       = local.cognito_domain_prefix
}

resource "aws_cognito_user_pool_client" "default" {
  count        = var.enable_cognito ? 1 : 0
  name         = "default"
  user_pool_id = aws_cognito_user_pool.toko_mcp[0].id

  generate_secret                      = true
  allowed_oauth_flows_user_pool_client = true
  allowed_oauth_flows                  = ["client_credentials"]
  allowed_oauth_scopes                 = ["${aws_cognito_resource_server.toko_mcp[0].identifier}/query"]

  depends_on = [aws_cognito_resource_server.toko_mcp[0]]
}

locals {
  cognito_token_endpoint = var.enable_cognito ? "https://${local.cognito_domain_prefix}.auth.${var.aws_region}.amazoncognito.com/oauth2/token" : null
}

# Keep existing resources when deployments opt in before upgrading.
moved {
  from = aws_cognito_user_pool.toko_mcp
  to   = aws_cognito_user_pool.toko_mcp[0]
}

moved {
  from = aws_cognito_resource_server.toko_mcp
  to   = aws_cognito_resource_server.toko_mcp[0]
}

moved {
  from = aws_cognito_user_pool_domain.toko_mcp
  to   = aws_cognito_user_pool_domain.toko_mcp[0]
}

moved {
  from = aws_cognito_user_pool_client.default
  to   = aws_cognito_user_pool_client.default[0]
}
