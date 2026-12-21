resource "aws_vpc_endpoint" "tokonoma_ingest" {
  vpc_id            = var.vpc_id
  service_name      = var.tokonoma_service_name
  vpc_endpoint_type = "Interface"

  subnet_ids         = var.subnet_ids
  security_group_ids = var.security_group_ids

  # The platform module's VPC endpoint service does not expose a private
  # DNS name (that would require ACM cert domain ownership verification,
  # which the platform module doesn't set up). Consumers either use the
  # default endpoint DNS or create their own private Route53 CNAME.
  private_dns_enabled = false

  tags = merge(var.tags, {
    Name = "tokonoma-ingest"
  })
}

resource "aws_route53_record" "ingest" {
  count = var.create_private_dns_record ? 1 : 0

  zone_id = var.private_hosted_zone_id
  name    = var.private_dns_name
  type    = "CNAME"
  ttl     = 300
  records = [aws_vpc_endpoint.tokonoma_ingest.dns_entry[0].dns_name]
}
