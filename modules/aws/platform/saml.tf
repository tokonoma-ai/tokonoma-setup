locals {
  google_saml_signing_certificates_secret_name = "toko-mcp-google-saml"
  google_saml_signing_certificates_secret_key  = "idp-signing-certificates.json"
  google_saml_signing_certificates_json = (
    var.google_saml == null ? null : jsonencode(var.google_saml.idp_signing_certificates)
  )
  google_saml_signing_certificates_checksum = (
    local.google_saml_signing_certificates_json == null
    ? null
    : sha256(local.google_saml_signing_certificates_json)
  )
}

# Google IdP certificates are public verification material, but keeping them in
# a Kubernetes Secret prevents the PEM payload from being copied into rendered
# Helm values and the Deployment environment specification.
resource "kubernetes_secret_v1" "google_saml_signing_certificates" {
  count = var.google_saml == null ? 0 : 1

  metadata {
    name      = local.google_saml_signing_certificates_secret_name
    namespace = kubernetes_namespace_v1.tokonoma.metadata[0].name
  }

  data = {
    (local.google_saml_signing_certificates_secret_key) = local.google_saml_signing_certificates_json
  }

  type = "Opaque"
}
