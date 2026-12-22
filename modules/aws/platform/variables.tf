variable "customer" {
  type        = string
  description = "Short identifier; drives cluster name, S3 bucket, Cognito prefix."
}

variable "aws_region" {
  type        = string
  description = "AWS region (e.g. us-west-2)."
}

variable "cluster_name" {
  type        = string
  default     = null
  description = "EKS cluster name. Defaults to `<customer>`."
}

variable "namespace" {
  type        = string
  default     = "tokonoma"
  description = "Kubernetes namespace for platform workloads. Override only when adopting an existing installation in another namespace, such as `platform`."
}

variable "enable_telemetry" {
  type        = bool
  default     = false
  description = "Create the Quickwit index bucket and grant tokonoma-sa access. Disabling this deletes the bucket and its contents."
}

variable "s3_bucket_name" {
  type        = string
  default     = null
  description = "Index bucket name. Defaults to `<customer>-tokonoma-indexes`."
}

variable "enable_cognito" {
  type        = bool
  default     = false
  description = "Create the Cognito user pool, hosted domain, resource server, and default OAuth client for MCP client_credentials auth. Disabled by default; set true to opt in."
}

variable "cognito_domain_prefix" {
  type        = string
  default     = null
  description = "Cognito hosted-domain prefix. Defaults to `toko-mcp-<customer>`. Globally unique per region."
}

variable "node_type" {
  type        = string
  default     = "m7g.xlarge"
  description = "EC2 instance type for the EKS managed node group. The default (m7g.xlarge, 4 vCPU / 16 GiB Graviton) is sized for up to 500 GB/day of ingest; bump to m7g.2xlarge for ~1 TB/day or m7g.4xlarge for ~2 TB/day, and raise Quickwit searcher/indexer replicaCount via --values-overrides-dir when you do."
}

variable "node_ami_type" {
  type        = string
  default     = "AL2023_ARM_64_STANDARD"
  description = "EKS managed node group AMI type. Use AL2023_x86_64_STANDARD for Intel/AMD instance types (e.g. m7i*); leave at the default for Graviton (e.g. m7g*)."
}

variable "az_count" {
  type        = number
  default     = 3
  description = "Number of availability zones for a new VPC. Existing subnets determine their own zones."
  validation {
    condition     = contains([2, 3], var.az_count)
    error_message = "az_count must be 2 or 3."
  }
}

variable "node_az_count" {
  type        = number
  default     = null
  description = "Use the first N distinct zones in workload subnet order for workers. Defaults to all workload zones. Set to 1 to pin workers to the first zone."
  validation {
    condition = var.node_az_count == null ? true : (
      var.node_az_count >= 1 && var.node_az_count <= length(local.workload_zones) && floor(var.node_az_count) == var.node_az_count
    )
    error_message = "node_az_count must be a positive whole number no greater than the number of workload zones."
  }
}

variable "nodes_desired" {
  type        = number
  default     = 1
  description = "Desired size of the EKS managed node group."
}

variable "nodes_min" {
  type        = number
  default     = 1
  description = "Minimum size of the EKS managed node group."
}

variable "nodes_max" {
  type        = number
  default     = 1
  description = "Maximum size of the EKS managed node group."
}

variable "cluster_version" {
  type        = string
  default     = "1.37"
  description = <<-EOT
    EKS Kubernetes version. EKS upgrades one minor version per apply, so an
    existing cluster moves to the next version only (1.35 -> 1.36 -> 1.37).
    Existing clusters should set this explicitly so a module upgrade never
    changes it. The core add-on versions follow from this value (see
    local.core_addon_versions in eks_addons.tf).
  EOT

  validation {
    condition     = contains(["1.35", "1.36", "1.37"], var.cluster_version)
    error_message = "cluster_version must be one of 1.35, 1.36, 1.37 (the versions with add-on pins in eks_addons.tf)."
  }
}

variable "enable_public_eks_api" {
  type        = bool
  default     = true
  description = "Give the EKS API a public endpoint beside its private one. Every request still needs AWS credentials. If false, run Terraform, bin/deploy and kubectl from a network that reaches the VPC, and list it in private_eks_api_cidrs."

  validation {
    condition     = var.enable_public_eks_api || length(var.private_eks_api_cidrs) > 0
    error_message = "enable_public_eks_api = false requires private_eks_api_cidrs. Without it, Terraform cannot reach the cluster to finish the install."
  }
}

variable "private_eks_api_cidrs" {
  type        = list(string)
  default     = []
  nullable    = false
  description = "IPv4 CIDRs allowed to reach the private EKS API on port 443, such as a VPN or CI runner subnet."

  validation {
    condition     = alltrue([for cidr in var.private_eks_api_cidrs : can(cidrnetmask(cidr))])
    error_message = "Each private_eks_api_cidrs entry must be an IPv4 CIDR, such as 10.0.8.0/24."
  }
}

variable "existing_vpc_id" {
  type        = string
  default     = null
  description = "ID of the existing VPC to use for a new EKS cluster."

  validation {
    condition = (
      (var.existing_vpc_id == null) == (var.existing_control_plane_subnet_ids == null) &&
      (var.existing_vpc_id == null) == (var.existing_workload_subnet_ids == null)
    )
    error_message = "Set existing_vpc_id, existing_control_plane_subnet_ids and existing_workload_subnet_ids together or omit all three."
  }

  validation {
    condition     = var.existing_vpc_id == null || alltrue([for subnet in data.aws_subnet.existing : subnet.vpc_id == var.existing_vpc_id])
    error_message = "All control plane and workload subnets must belong to existing_vpc_id."
  }

  validation {
    condition = var.existing_vpc_id == null || length(distinct([
      for id in coalesce(var.existing_control_plane_subnet_ids, []) : data.aws_subnet.existing[id].availability_zone
    ])) >= 2
    error_message = "Supply control plane subnets in at least two different availability zones."
  }
}

variable "existing_control_plane_subnet_ids" {
  type        = list(string)
  default     = null
  description = "Subnets for EKS control plane network interfaces in the existing VPC."

  validation {
    condition = var.existing_control_plane_subnet_ids == null ? true : alltrue([
      for id in var.existing_control_plane_subnet_ids : try(trimspace(id) != "", false)
    ])
    error_message = "Each control plane subnet ID must be nonempty."
  }
}

variable "existing_workload_subnet_ids" {
  type        = list(string)
  default     = null
  description = "Subnets for worker nodes in the existing VPC, in order of zone preference."

  validation {
    condition = var.existing_workload_subnet_ids == null ? true : (
      length(var.existing_workload_subnet_ids) > 0 && alltrue([for id in var.existing_workload_subnet_ids : try(trimspace(id) != "", false)])
    )
    error_message = "Supply at least one workload subnet ID. Each ID must be nonempty."
  }
}

variable "vpc_cidr" {
  type        = string
  default     = null
  description = "IPv4 CIDR block for a new VPC. Defaults to 10.64.0.0/16."

  validation {
    condition     = var.existing_vpc_id == null || var.vpc_cidr == null
    error_message = "Omit vpc_cidr when you use an existing VPC."
  }

  validation {
    condition = var.vpc_cidr == null ? true : try(
      can(cidrnetmask(var.vpc_cidr)) && cidrsubnet(var.vpc_cidr, 0, 0) == var.vpc_cidr &&
      tonumber(split("/", var.vpc_cidr)[1]) >= 8 &&
      tonumber(split("/", var.vpc_cidr)[1]) <= (var.az_count == 2 ? 25 : 24),
      false
    )
    error_message = "Use an IPv4 network CIDR for vpc_cidr. The module accepts /8 to /25 for two zones or /8 to /24 for three zones. AWS allows VPC CIDRs from /16 to /28."
  }

  validation {
    # Two networks overlap if either network address falls inside the other.
    condition = try(alltrue([
      for i, subnet in local.subnet_overrides :
      subnet.prefix >= tonumber(split("/", coalesce(var.vpc_cidr, local.default_vpc_cidr))[1]) &&
      cidrhost("${subnet.address}/${split("/", coalesce(var.vpc_cidr, local.default_vpc_cidr))[1]}", 0) ==
      cidrhost(coalesce(var.vpc_cidr, local.default_vpc_cidr), 0) &&
      alltrue([
        for j, other in local.subnet_overrides :
        cidrhost("${subnet.address}/${other.prefix}", 0) != other.address if i != j
      ])
    ]), false)
    error_message = "All public and private subnets must be inside vpc_cidr and must not overlap."
  }
}

variable "public_subnet_cidrs" {
  type        = list(string)
  default     = null
  description = "Public IPv4 subnets in availability zone order, one per zone."

  validation {
    condition = var.existing_vpc_id == null ? (
      (var.public_subnet_cidrs == null) == (var.private_subnet_cidrs == null)
    ) : (var.public_subnet_cidrs == null && var.private_subnet_cidrs == null)
    error_message = "Set public_subnet_cidrs and private_subnet_cidrs together for a new VPC. Omit both for an existing VPC."
  }

  validation {
    condition = var.public_subnet_cidrs == null ? true : try(
      length(var.public_subnet_cidrs) == var.az_count && alltrue([
        for cidr in var.public_subnet_cidrs :
        can(cidrnetmask(cidr)) && cidrsubnet(cidr, 0, 0) == cidr && tonumber(split("/", cidr)[1]) <= 28
      ]), false
    )
    error_message = "Provide one public IPv4 network CIDR per zone, each a /28 or larger block."
  }
}

variable "private_subnet_cidrs" {
  type        = list(string)
  default     = null
  description = "Private IPv4 subnets in availability zone order, one per zone."

  validation {
    condition = var.private_subnet_cidrs == null ? true : try(
      length(var.private_subnet_cidrs) == var.az_count && alltrue([
        for cidr in var.private_subnet_cidrs :
        can(cidrnetmask(cidr)) && cidrsubnet(cidr, 0, 0) == cidr && tonumber(split("/", cidr)[1]) <= 27
      ]), false
    )
    error_message = "Provide one private IPv4 network CIDR per zone, each a /27 or larger block for nodes and pods."
  }
}

variable "tokonoma_chart_version" {
  type        = string
  nullable    = false
  description = "All-in-one `tokonoma` Helm chart version (oci://public.ecr.aws/tokonoma/charts/tokonoma). Read by `bin/deploy` from the matching output, so the chart pin lives in your root module and can be bumped independently of the module ref."
}

variable "google_saml" {
  type = object({
    idp_entity_id            = string
    idp_sso_url              = string
    idp_signing_certificates = list(string)
    sp_entity_id             = string
    email_attribute          = optional(string, "email")
    display_name_attribute   = optional(string, "display_name")
    group_attribute          = optional(string, "groups")
    allowed_domains          = list(string)
    customer_id_attribute    = optional(string, "")
    allowed_customer_id      = optional(string, "")
    session_max_seconds      = optional(number, 86400)
    clock_skew_seconds       = optional(number, 300)
  })
  default     = null
  description = "Optional Google Workspace SAML connection. Terraform stores the signing certificates in a Kubernetes Secret and renders only its reference under mcp.auth.saml. Null keeps SAML disabled."

  validation {
    condition = var.google_saml == null ? true : (
      var.toko_mcp_domain != null &&
      var.hosted_zone_id != null &&
      length(var.google_saml.idp_signing_certificates) > 0 &&
      length(var.google_saml.allowed_domains) > 0 &&
      var.google_saml.session_max_seconds >= 1 &&
      var.google_saml.session_max_seconds <= 86400 &&
      var.google_saml.clock_skew_seconds >= 0 &&
      var.google_saml.clock_skew_seconds <= 300 &&
      (
        (var.google_saml.customer_id_attribute == "" && var.google_saml.allowed_customer_id == "") ||
        (var.google_saml.customer_id_attribute != "" && var.google_saml.allowed_customer_id != "")
      )
    )
    error_message = "google_saml requires toko_mcp_domain and hosted_zone_id, signing certificates, allowed domains, a session maximum of 1-86400 seconds, clock skew of 0-300 seconds, and paired customer-ID fields."
  }
}

variable "enable_lb_controller" {
  type        = bool
  default     = false
  description = "Install the AWS Load Balancer Controller even without a public domain or PrivateLink."
}

variable "toko_mcp_domain" {
  type        = string
  default     = null
  description = "Public hostname for toko-mcp. Set with hosted_zone_id to wire up ACM + ALB Ingress + Route53."
}

variable "hosted_zone_id" {
  type        = string
  default     = null
  description = "Route53 zone ID for toko_mcp_domain."
}

# ----------------------------------------------------------------------------
# Datadog webhook — the all-in-one chart's alert-triggered runner accepts
# Datadog monitor notifications at POST /webhooks/datadog on its ClusterIP
# Service. Datadog is SaaS, so that one path has to be public; it rides the
# MCP Ingress above as an Exact path ahead of the MCP's Prefix `/`.
# ----------------------------------------------------------------------------

variable "runner_datadog_webhook" {
  type        = bool
  default     = false
  description = "Route `POST /webhooks/datadog` (Exact) on the MCP Ingress to the runner Service, so Datadog can deliver monitor notifications to it. Requires toko_mcp_domain + hosted_zone_id, a runner with `runner.sources.datadog.tokenSecretRef` configured (chart >= 0.29.0, toko-mcp >= 0.64.0), and `runner.ingress.enabled=false` in the chart - this module owns the Ingress here."

  validation {
    condition     = var.runner_datadog_webhook == false || (var.toko_mcp_domain != null && var.hosted_zone_id != null)
    error_message = "runner_datadog_webhook requires toko_mcp_domain and hosted_zone_id: the webhook path is a rule on the MCP Ingress, which only exists with both set."
  }
}

variable "runner_service_name" {
  type        = string
  default     = "toko-runner"
  description = "Name of the chart's runner Service. The chart derives it as `<fullname>-runner`, where fullname is the static `toko` (not the Helm release name) unless `fullnameOverride`/`nameOverride` is set - so the default fits every install that leaves those alone; override only if you set them."
}

variable "runner_service_port" {
  type        = number
  default     = 8080
  description = "Port of the chart's runner Service (`runner.service.port`)."
}

variable "role_arn" {
  type        = string
  default     = null
  description = "BYOC: role to assume in the customer account. Must be set with external_id."
}

variable "external_id" {
  type        = string
  default     = null
  description = "BYOC: external ID for the assumed role."
  sensitive   = true
}

# ----------------------------------------------------------------------------
# Ingest path — OTLP gRPC (port 7281) to the Quickwit indexer via PrivateLink.
# The customer creates a VPC endpoint in their account pointing at the service
# name this module exposes; their OTel collector targets <vpce-dns>:7281 or a
# private Route53 name they control (e.g. ingest.tokonoma.<customer>.internal).
# ----------------------------------------------------------------------------

variable "privatelink_enabled" {
  type        = bool
  default     = false
  description = "Expose the Quickwit OTLP ingest endpoint via PrivateLink (internal NLB + VPC endpoint service)."

  validation {
    condition     = !var.privatelink_enabled || var.enable_telemetry
    error_message = "privatelink_enabled = true requires enable_telemetry = true because PrivateLink exposes Quickwit OTLP ingest."
  }
}

variable "privatelink_allowed_principals" {
  type        = list(string)
  default     = []
  description = "AWS account ARNs (e.g. arn:aws:iam::123456789012:root) allowed to create VPC endpoints against the service."
}

variable "privatelink_acceptance_required" {
  type        = bool
  default     = false
  description = "If true, each customer endpoint connection must be manually accepted in the AWS console / CLI before it connects."
}

variable "quickwit_release_name" {
  type        = string
  default     = "tokonoma"
  description = "Helm release name of the all-in-one `tokonoma` chart. Drives the app.kubernetes.io/instance selector label on the ingest Service, which must match the release name used by your deploy step (bin/deploy defaults to `tokonoma`)."
}

variable "auto_cleanup_tokonoma_pvcs_on_destroy" {
  type        = bool
  default     = true
  description = "If true, `terraform destroy` runs scripts/cleanup-tokonoma-volumes.sh to patch PV reclaim policy + delete tokonoma-namespace PVCs while the cluster is still alive, so EBS volumes don't orphan. On by default so `terraform destroy` cleans up without manual intervention; set to false if you want to preserve stateful data and clean up the PVCs yourself before destroy. Requires aws + kubectl on the apply host."
}

variable "cluster_admin_principal_arns" {
  type        = list(string)
  default     = []
  description = <<-EOT
    IAM principal ARNs granted EKS cluster-admin via explicit access entries
    (and set as the KMS key administrators). When non-empty, the caller-derived
    creator-admin entry is disabled, so the admin set no longer churns to
    whoever happens to run `terraform apply`. Empty (default) preserves the
    legacy behavior: the cluster creator / caller gets admin.
  EOT
}

variable "attachments_enabled" {
  type        = bool
  default     = false
  description = "Create the S3 bucket for toko-mcp memory attachments and grant tokonoma-sa access to it. Off by default; toko-mcp runs without attachments. Turning it off on an install that has the bucket deletes the bucket and its objects (force_destroy)."
}

locals {
  setup_domain   = var.toko_mcp_domain != null && var.hosted_zone_id != null
  ingest_enabled = var.privatelink_enabled
  ingest_port    = 7281
}
