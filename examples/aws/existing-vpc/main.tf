# Run from this checkout. Replace the example IDs with private subnets
# in your VPC. Each list below spans three availability zones.
module "tokonoma" {
  source = "../../../modules/aws/platform"

  customer               = "acme"
  aws_region             = "us-west-2"
  tokonoma_chart_version = "0.50.0"
  enable_telemetry       = false

  existing_vpc_id                   = "vpc-12345678"
  existing_control_plane_subnet_ids = ["subnet-10000001", "subnet-10000002", "subnet-10000003"]
  existing_workload_subnet_ids      = ["subnet-20000001", "subnet-20000002", "subnet-20000003"]
}

# bin/render --from-tf and the setup guide use the same outputs as self-managed.
output "customer" { value = module.tokonoma.customer }
output "cluster_name" { value = module.tokonoma.cluster_name }
output "cluster_region" { value = module.tokonoma.cluster_region }
output "namespace" { value = module.tokonoma.namespace }
output "tokonoma_chart_version" { value = module.tokonoma.tokonoma_chart_version }
output "kubeconfig_command" { value = module.tokonoma.kubeconfig_command }

output "s3_bucket" { value = module.tokonoma.s3_bucket }
output "attachments_bucket" { value = module.tokonoma.attachments_bucket }
output "ingest_vpc_endpoint_service_name" { value = module.tokonoma.ingest_vpc_endpoint_service_name }

output "toko_mcp_url" { value = module.tokonoma.toko_mcp_url }
output "google_saml_config" { value = module.tokonoma.google_saml_config }
output "google_saml_acs_url" { value = module.tokonoma.google_saml_acs_url }
output "google_saml_sp_entity_id" { value = module.tokonoma.google_saml_sp_entity_id }
output "cognito_user_pool_id" { value = module.tokonoma.cognito_user_pool_id }
output "cognito_domain_prefix" { value = module.tokonoma.cognito_domain_prefix }
output "cognito_default_client_id" { value = module.tokonoma.cognito_default_client_id }
output "cognito_default_client_secret" {
  value     = module.tokonoma.cognito_default_client_secret
  sensitive = true
}
