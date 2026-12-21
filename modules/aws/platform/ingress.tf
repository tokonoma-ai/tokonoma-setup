# The ingress can expose a running service before bin/render configures auth.
check "public_mcp_auth" {
  assert {
    condition     = !local.setup_domain || var.enable_cognito
    error_message = "The public MCP ingress may allow unauthenticated access. Set enable_cognito = true and deploy with Cognito, or verify other authentication before exposing the service."
  }
}

resource "kubernetes_ingress_v1" "toko_mcp" {
  count = local.setup_domain ? 1 : 0

  metadata {
    name      = "toko-mcp"
    namespace = kubernetes_namespace_v1.tokonoma.metadata[0].name

    annotations = {
      "kubernetes.io/ingress.class"                = "alb"
      "alb.ingress.kubernetes.io/scheme"           = "internet-facing"
      "alb.ingress.kubernetes.io/target-type"      = "ip"
      "alb.ingress.kubernetes.io/listen-ports"     = jsonencode([{ HTTPS = 443 }])
      "alb.ingress.kubernetes.io/ssl-redirect"     = "443"
      "alb.ingress.kubernetes.io/certificate-arn"  = aws_acm_certificate.toko_mcp[0].arn
      "alb.ingress.kubernetes.io/healthcheck-path" = "/health"
      "alb.ingress.kubernetes.io/target-group-attributes" = join(",", [
        "stickiness.enabled=true",
        "stickiness.type=app_cookie",
        "stickiness.app_cookie.cookie_name=TOKO_MCP_AFFINITY",
        "stickiness.app_cookie.duration_seconds=86400",
      ])
    }
  }

  spec {
    rule {
      host = var.toko_mcp_domain
      http {
        # The runner's Datadog webhook rides this Ingress: a second Ingress on
        # an ALB without a group is a second load balancer with no hostname or
        # certificate Datadog would accept. Exact, and placed ahead of the
        # MCP's Prefix `/` so it wins the match - this is the one runner path
        # exposed; its Alertmanager, health and metrics paths stay in-cluster
        # and on this host fall through to the MCP. The endpoint is bearer-token
        # authenticated by the runner, which registers it only once its token
        # is configured (`runner.sources.datadog.tokenSecretRef` in the chart,
        # chart >= 0.29.0, toko-mcp >= 0.64.0) - until then the route is a 404. Datadog does not
        # sign webhooks, and on this shared ALB an `inbound-cidrs` allowlist
        # cannot be scoped to one path without also blocking MCP users; put a
        # WAF rule in front of the ALB to admit /webhooks/datadog from
        # Datadog's published webhook ranges only.
        dynamic "path" {
          for_each = var.runner_datadog_webhook ? [1] : []
          content {
            path      = "/webhooks/datadog"
            path_type = "Exact"
            backend {
              service {
                name = var.runner_service_name
                port {
                  number = var.runner_service_port
                }
              }
            }
          }
        }

        path {
          path      = "/"
          path_type = "Prefix"
          backend {
            service {
              name = "toko-mcp"
              port {
                number = 8000
              }
            }
          }
        }
      }
    }
  }

  wait_for_load_balancer = true

  depends_on = [
    helm_release.lbc,
    aws_acm_certificate_validation.toko_mcp,
  ]
}
