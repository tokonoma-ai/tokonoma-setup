# Configure direct Google Workspace SAML login

Use the [Google Workspace SAML guide](https://github.com/tokonoma-ai/tokonoma-docs/blob/main/references/google-saml.md)
to create and assign the app, set a stable NameID and collect the signing certificate.
If Tokonoma operates your cluster, follow the
[handoff instructions](byoc-customer-setup.md#step-3--reply-to-your-tokonoma-contact).

## Self-managed Terraform setup

Set `toko_mcp_domain` and `hosted_zone_id` on the platform module.
[`google_saml`](../modules/aws/platform/variables.tf) requires five fields.

- Set `idp_entity_id` and `idp_sso_url` to Google's Entity ID and SSO URL.
- Set `sp_entity_id` to the service provider entity ID configured in the app.
- Supply nonempty lists for `idp_signing_certificates` and `allowed_domains`.

The optional `session_max_seconds` defaults to its maximum of 86,400 seconds.
Do not use the provider-neutral `saml` input or `saml_*` outputs until a
release includes them.

1. Run `terraform apply` in your Terraform directory. The module stores the
   signing certificates in a Kubernetes Secret.
2. Check that `google_saml_acs_url` and `google_saml_sp_entity_id` match the app.
3. From the repo root, run `./bin/render --from-tf=<dir>` with that Terraform
   directory. It reads the `google_saml_config` output.
4. Review `mcp.auth.saml` in `config/tokonoma.values.yaml` and run `./bin/deploy`.
5. In your MCP client, choose **Continue with Google Workspace** and confirm
   an assigned user can sign in.
