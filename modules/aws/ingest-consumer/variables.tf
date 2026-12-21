variable "vpc_id" {
  type        = string
  description = "VPC where the interface endpoint's ENIs will be placed (the apps VPC, not the cluster VPC)."
}

variable "subnet_ids" {
  type        = list(string)
  description = "Private subnets — one per AZ the endpoint should be available in."
}

variable "tokonoma_service_name" {
  type        = string
  description = "com.amazonaws.vpce.<region>.vpce-svc-xxxxx — the ingest_vpc_endpoint_service_name output from the platform module."
}

variable "security_group_ids" {
  type        = list(string)
  description = "SGs for the endpoint's ENIs. Typically allow ingress on 7281/tcp from the apps' OTel collectors."
}

variable "private_hosted_zone_id" {
  type        = string
  default     = null
  description = "Optional: Route53 private zone ID for the stable CNAME (e.g. the zone `tokonoma.<customer>.internal`)."
}

variable "private_dns_name" {
  type        = string
  default     = null
  description = "Optional: CNAME to create in the private zone (e.g. `ingest.tokonoma.<customer>.internal`)."
}

variable "create_private_dns_record" {
  type        = bool
  default     = false
  description = "Create the private Route53 CNAME for the ingest endpoint. Set to true (and pass private_hosted_zone_id + private_dns_name) to opt in. Kept as an explicit bool — not derived from the other two — so Terraform can evaluate count at plan time when the zone id is a not-yet-known resource attribute."

  validation {
    condition     = !var.create_private_dns_record || (var.private_hosted_zone_id != null && var.private_dns_name != null)
    error_message = "create_private_dns_record = true requires both private_hosted_zone_id and private_dns_name to be set."
  }
}

variable "tags" {
  type        = map(string)
  default     = {}
  description = "Extra tags to apply to the VPC endpoint and Route53 record."
}
