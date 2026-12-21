# The AWS LB Controller tags each ALB it provisions with the cluster name and
# the owning ingress (stack = namespace/name). We look it up by those tags so
# we don't have to list-and-filter every ALB in the account.
data "aws_lb" "toko_mcp" {
  count = local.setup_domain ? 1 : 0

  tags = {
    "elbv2.k8s.aws/cluster" = module.eks.cluster_name
    "ingress.k8s.aws/stack" = "${local.namespace}/toko-mcp"
  }

  # wait_for_load_balancer on the ingress resource blocks until the ALB is
  # reconciled, so the tag lookup is guaranteed to find it.
  depends_on = [kubernetes_ingress_v1.toko_mcp]
}

resource "aws_route53_record" "toko_mcp" {
  count = local.setup_domain ? 1 : 0

  zone_id = var.hosted_zone_id
  name    = var.toko_mcp_domain
  type    = "A"

  alias {
    name                   = data.aws_lb.toko_mcp[0].dns_name
    zone_id                = data.aws_lb.toko_mcp[0].zone_id
    evaluate_target_health = true
  }
}
