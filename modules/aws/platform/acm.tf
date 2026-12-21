resource "aws_acm_certificate" "toko_mcp" {
  count = local.setup_domain ? 1 : 0

  domain_name       = var.toko_mcp_domain
  validation_method = "DNS"

  lifecycle {
    create_before_destroy = true
  }

  tags = local.tags
}

resource "aws_route53_record" "toko_mcp_validation" {
  for_each = local.setup_domain ? {
    for dvo in aws_acm_certificate.toko_mcp[0].domain_validation_options :
    dvo.domain_name => {
      name   = dvo.resource_record_name
      type   = dvo.resource_record_type
      record = dvo.resource_record_value
    }
  } : {}

  zone_id = var.hosted_zone_id
  name    = each.value.name
  type    = each.value.type
  ttl     = 300
  records = [each.value.record]

  allow_overwrite = true
}

resource "aws_acm_certificate_validation" "toko_mcp" {
  count = local.setup_domain ? 1 : 0

  certificate_arn         = aws_acm_certificate.toko_mcp[0].arn
  validation_record_fqdns = [for r in aws_route53_record.toko_mcp_validation : r.fqdn]
}
