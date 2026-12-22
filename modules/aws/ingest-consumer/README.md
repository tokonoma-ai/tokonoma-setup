# ingest-consumer (AWS)

Customer-side companion to the [platform module](../platform/). Creates an
Interface VPC endpoint in the customer's apps VPC that points at the ingest
VPC endpoint service exposed by the platform module, plus an optional private
Route53 CNAME.

Used in the PrivateLink topologies: self-managed when CIDRs overlap or
apps live in a different account, and BYOC. Not needed for self-managed
peered (or single-VPC) setups, which use cluster-internal DNS instead.
See [docs/topologies.md](../../../docs/topologies.md).

## Inputs

| Variable | Required | Purpose |
| --- | --- | --- |
| `vpc_id` | yes | The customer's apps VPC |
| `subnet_ids` | yes | Private subnets for the endpoint ENIs |
| `tokonoma_service_name` | yes | `ingest_vpc_endpoint_service_name` output from the platform module |
| `security_group_ids` | yes | SGs for the endpoint ENIs — allow ingress on 7281 from the OTel collectors |
| `private_hosted_zone_id` | no | Optional private Route53 zone to put the CNAME in |
| `private_dns_name` | no | Optional CNAME like `ingest.tokonoma.<customer>.internal` |
| `create_private_dns_record` | no | Default `false`. Set to `true` to create the private Route53 CNAME (must also set the two vars above). Required as an explicit flag because Terraform can't evaluate `count` from a not-yet-known resource attribute at plan time. |
| `tags` | no | Extra tags to apply to the VPC endpoint and Route53 record. |

## Outputs

| Output | Purpose |
| --- | --- |
| `vpc_endpoint_id` | The `vpce-xxx` ID |
| `endpoint_dns_name` | Default AWS-generated DNS name for the endpoint |
| `otel_exporter_endpoint` | Full `host:7281` for the OTel collector config |

## Example

```hcl
module "tokonoma_ingest" {
  source = "git::git@github.com:tokonoma-ai/tokonoma-setup.git//modules/aws/ingest-consumer?ref=v0.18.1" # x-release-please-version

  vpc_id                 = aws_vpc.apps.id
  subnet_ids             = aws_subnet.apps_private[*].id
  tokonoma_service_name  = "com.amazonaws.vpce.us-west-2.vpce-svc-xxxxx"
  security_group_ids     = [aws_security_group.otel_egress.id]

  private_hosted_zone_id    = aws_route53_zone.internal.id
  private_dns_name          = "ingest.tokonoma.acme.internal"
  create_private_dns_record = true
}
```

See [examples/aws/ingest-consumer-only/](../../../examples/aws/ingest-consumer-only/)
for a full runnable root.
