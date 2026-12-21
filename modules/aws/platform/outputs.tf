output "customer" {
  value       = var.customer
  description = "Customer identifier — drives index names and the cluster name."
}

output "cluster_name" {
  value       = module.eks.cluster_name
  description = "Name of the EKS cluster."
}

output "namespace" {
  value       = local.namespace
  description = "Kubernetes namespace the workloads run in."
}

output "cluster_endpoint" {
  value       = module.eks.cluster_endpoint
  description = "EKS cluster API endpoint URL."
}

output "cluster_region" {
  value       = var.aws_region
  description = "AWS region the cluster runs in."
}

output "vpc_id" {
  value       = module.vpc.vpc_id
  description = "ID of the VPC the module creates."
}

output "s3_bucket" {
  value       = one(aws_s3_bucket.indexes[*].bucket)
  description = "Quickwit index bucket, null when telemetry is disabled."
}

output "attachments_bucket" {
  value       = one(aws_s3_bucket.attachments[*].bucket)
  description = "S3 bucket toko-mcp uses for memory attachments (screenshots, PDFs); null unless attachments_enabled."
}

output "indexer_role_arn" {
  value       = var.enable_telemetry ? aws_iam_role.indexer[0].arn : null
  description = "Quickwit indexer role ARN, null when telemetry is disabled."
}

output "cognito_user_pool_id" {
  value       = one(aws_cognito_user_pool.toko_mcp[*].id)
  description = "Cognito user pool ID."
}

output "cognito_token_endpoint" {
  value       = local.cognito_token_endpoint
  description = "Cognito OAuth2 token endpoint for client_credentials grants."
}

output "cognito_default_client_id" {
  value       = one(aws_cognito_user_pool_client.default[*].id)
  description = "Client ID of the default OAuth app client."
}

output "cognito_default_client_secret" {
  value       = one(aws_cognito_user_pool_client.default[*].client_secret)
  description = "Client secret of the default OAuth app client."
  sensitive   = true
}

output "cognito_domain_prefix" {
  value       = one(aws_cognito_user_pool_domain.toko_mcp[*].domain)
  description = "Cognito hosted-UI domain prefix. `bin/render` maps it to mcp.auth.cognito.domainPrefix so the chart renders the server's auth env directly (no toko-mcp-auth ConfigMap)."
}

output "toko_mcp_url" {
  value       = local.setup_domain ? "https://${var.toko_mcp_domain}" : null
  description = "Public URL of the toko-mcp API. Null unless toko_mcp_domain and hosted_zone_id are both set."
}

output "tokonoma_chart_version" {
  value       = var.tokonoma_chart_version
  description = "All-in-one `tokonoma` chart version. `bin/deploy --from-tf=...` reads this to pin the `helm upgrade --install` it runs."
}

output "google_saml_config" {
  value = var.google_saml == null ? null : {
    enabled     = true
    idpEntityId = var.google_saml.idp_entity_id
    idpSsoUrl   = var.google_saml.idp_sso_url
    idpSigningCertificatesSecret = {
      name     = kubernetes_secret_v1.google_saml_signing_certificates[0].metadata[0].name
      key      = local.google_saml_signing_certificates_secret_key
      checksum = local.google_saml_signing_certificates_checksum
    }
    spEntityId           = var.google_saml.sp_entity_id
    emailAttribute       = var.google_saml.email_attribute
    displayNameAttribute = var.google_saml.display_name_attribute
    groupAttribute       = var.google_saml.group_attribute
    allowedDomains       = var.google_saml.allowed_domains
    customerIdAttribute  = var.google_saml.customer_id_attribute
    allowedCustomerId    = var.google_saml.allowed_customer_id
    sessionMaxSeconds    = var.google_saml.session_max_seconds
    clockSkewSeconds     = var.google_saml.clock_skew_seconds
  }
  description = "Chart-shaped Google SAML configuration rendered under mcp.auth.saml by bin/render. Contains only the signing-certificate Secret reference and checksum, never the PEM payload. Null when SAML is disabled."
}

output "google_saml_acs_url" {
  value       = var.google_saml == null ? null : "https://${var.toko_mcp_domain}/oauth/saml/acs"
  description = "ACS URL to enter in the Google Workspace custom SAML application."
}

output "google_saml_sp_entity_id" {
  value       = var.google_saml == null ? null : var.google_saml.sp_entity_id
  description = "SP entity ID to enter in the Google Workspace custom SAML application."
}

output "kubeconfig_command" {
  value       = "aws eks update-kubeconfig --name ${module.eks.cluster_name} --region ${var.aws_region}"
  description = "Shell command to merge this cluster into your local kubeconfig."
}

# ----------------------------------------------------------------------------
# Ingest path (PrivateLink). Pass these to the customer so they can create a
# VPC endpoint in their account.
# ----------------------------------------------------------------------------

output "ingest_vpc_endpoint_service_name" {
  value       = local.ingest_enabled ? aws_vpc_endpoint_service.ingest[0].service_name : null
  description = "com.amazonaws.vpce.<region>.vpce-svc-xxxxx — what the customer specifies when creating their VPC endpoint."
}

output "ingest_port" {
  value       = local.ingest_enabled ? local.ingest_port : null
  description = "TCP port for the OTLP gRPC ingest endpoint (7281)."
}

output "ingest_nlb_dns_name" {
  value       = local.ingest_enabled ? data.aws_lb.ingest[0].dns_name : null
  description = "Internal NLB DNS — not reachable from outside the cluster VPC. Customer connects via their VPC endpoint."
}
