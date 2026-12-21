output "vpc_endpoint_id" {
  value       = aws_vpc_endpoint.tokonoma_ingest.id
  description = "ID of the Interface VPC endpoint."
}

output "endpoint_dns_name" {
  value       = aws_vpc_endpoint.tokonoma_ingest.dns_entry[0].dns_name
  description = "Default AWS-generated DNS name for the endpoint. Use this, or a private Route53 CNAME, as the OTel exporter endpoint."
}

output "otel_exporter_endpoint" {
  # Mirror the gate on aws_route53_record.ingest's count: only return the
  # friendly DNS name when the CNAME was actually created. Otherwise fall
  # back to the AWS-generated endpoint DNS so the output is always reachable.
  value       = var.create_private_dns_record ? "${var.private_dns_name}:7281" : "${aws_vpc_endpoint.tokonoma_ingest.dns_entry[0].dns_name}:7281"
  description = "Full host:port to set as the OTel collector's OTLP gRPC exporter endpoint."
}
