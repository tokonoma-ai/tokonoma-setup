# ----------------------------------------------------------------------------
# PrivateLink ingest path for customer OTel collectors.
#
# Flow:
#   1. Kubernetes Service of type LoadBalancer selects quickwit-indexer pods.
#   2. AWS LB Controller provisions an internal NLB (IP target mode, cross-zone).
#   3. aws_vpc_endpoint_service fronts the NLB and authorizes customer accounts
#      to connect via PrivateLink.
#   4. Customer creates an aws_vpc_endpoint in their account and points their
#      OTel collector at <vpce-dns>:7281 (or a private Route53 CNAME they own).
#
# No peering, no CIDR coordination, no reachability from Tokonoma into the
# customer's VPC — connections are customer-initiated only.
# ----------------------------------------------------------------------------

locals {
  ingest_service_name = "quickwit-ingest"
}

resource "kubernetes_service_v1" "ingest" {
  count = local.ingest_enabled ? 1 : 0

  metadata {
    name      = local.ingest_service_name
    namespace = kubernetes_namespace_v1.tokonoma.metadata[0].name

    annotations = {
      "service.beta.kubernetes.io/aws-load-balancer-type"            = "external"
      "service.beta.kubernetes.io/aws-load-balancer-scheme"          = "internal"
      "service.beta.kubernetes.io/aws-load-balancer-nlb-target-type" = "ip"
      "service.beta.kubernetes.io/aws-load-balancer-attributes"      = "load_balancing.cross_zone.enabled=true"
    }
  }

  spec {
    type = "LoadBalancer"

    # Selects the all-in-one chart's Quickwit indexer pods. The chart masks
    # Quickwit as toko (quickwit.nameOverride), so the name label is
    # `toko`, NOT `quickwit`. The `instance` label is the Helm release
    # name — override via `quickwit_release_name` if you deploy under a name
    # other than the default `tokonoma`.
    selector = {
      "app.kubernetes.io/name"      = "toko"
      "app.kubernetes.io/instance"  = var.quickwit_release_name
      "app.kubernetes.io/component" = "indexer"
    }

    port {
      name        = "otlp-grpc"
      port        = local.ingest_port
      target_port = local.ingest_port
      protocol    = "TCP"
    }
  }

  depends_on = [helm_release.lbc]
}

# The LB controller reconciles the NLB asynchronously after the Service is
# created. Two-phase wait:
#   1. Poll the K8s Service for status.loadBalancer.ingress[0].hostname
#      (LBC publishes this within seconds, but the NLB itself is still
#      provisioning at this point).
#   2. Poll AWS until the NLB's State.Code == active. Required because
#      aws_vpc_endpoint_service.ingest below rejects an NLB that isn't
#      active yet.
#
# BYOC constraint: local-exec inherits the calling shell's environment, not
# the AWS provider's assumed-role session — so the kubeconfig_setup preamble
# re-assumes the customer role before running kubectl/aws. Same pattern is
# used in storage.tf for the PVC cleanup hook.
resource "null_resource" "wait_for_ingest_nlb" {
  count = local.ingest_enabled ? 1 : 0

  triggers = {
    service_uid = kubernetes_service_v1.ingest[0].metadata[0].uid
  }

  provisioner "local-exec" {
    interpreter = ["/bin/bash", "-c"]
    environment = {
      CLUSTER_NAME = module.eks.cluster_name
      AWS_REGION   = var.aws_region
      ROLE_ARN     = var.role_arn == null ? "" : var.role_arn
      EXTERNAL_ID  = var.external_id == null ? "" : var.external_id
      NAMESPACE    = local.namespace
      SVC_NAME     = local.ingest_service_name
    }
    command = <<-EOT
      ${local.kubeconfig_setup}

      # Phase 1: wait up to 2 min for the LBC to publish the NLB hostname.
      H=""
      for i in $(seq 1 24); do
        H=$(kubectl -n "$NAMESPACE" get svc "$SVC_NAME" \
              -o jsonpath='{.status.loadBalancer.ingress[0].hostname}' 2>/dev/null || true)
        if [[ -n "$H" ]]; then
          echo "NLB hostname published: $H"
          break
        fi
        sleep 5
      done
      if [[ -z "$H" ]]; then
        echo "NLB hostname not available after 2 min" >&2
        exit 1
      fi

      # Phase 2: wait up to 10 min for the NLB to reach active state.
      # The K8s status hostname is exactly aws_lb.DNSName, so a single
      # describe-load-balancers --query lookup is enough.
      STATE=""
      for i in $(seq 1 60); do
        STATE=$(aws elbv2 describe-load-balancers \
                  --region "$AWS_REGION" \
                  --query "LoadBalancers[?DNSName=='$H'].State.Code | [0]" \
                  --output text 2>/dev/null || true)
        case "$STATE" in
          active)
            echo "NLB active: $H"
            exit 0
            ;;
          failed)
            echo "NLB entered failed state: $H" >&2
            exit 1
            ;;
        esac
        sleep 10
      done
      echo "NLB did not reach active state after 10 min (last: $STATE)" >&2
      exit 1
    EOT
  }
}

data "aws_lb" "ingest" {
  count = local.ingest_enabled ? 1 : 0

  tags = {
    "service.k8s.aws/stack" = "${local.namespace}/${local.ingest_service_name}"
    "elbv2.k8s.aws/cluster" = module.eks.cluster_name
  }

  depends_on = [null_resource.wait_for_ingest_nlb]
}

resource "aws_vpc_endpoint_service" "ingest" {
  count = local.ingest_enabled ? 1 : 0

  acceptance_required        = var.privatelink_acceptance_required
  network_load_balancer_arns = [data.aws_lb.ingest[0].arn]
  allowed_principals         = var.privatelink_allowed_principals

  tags = merge(local.tags, {
    Name = "tokonoma-ingest-${local.cluster_name}"
  })
}

# Destroy-time hook: delete the ingest Service while the LBC pod still has
# outbound internet via the NAT, so finalizers can call DeleteLoadBalancer.
# Without this, parallel destroy can tear down NAT before LBC drains, leaving
# the Service stuck on its finalizer for ~20 min until the LBC pod's calls
# eventually time out.
#
# Destroy-time provisioners can only reference `self`, so the kubeconfig setup
# (BYOC role assumption, kubeconfig generation) lives in an external script;
# triggers carry every value the script needs. Same pattern as
# null_resource.pvc_cleanup_on_destroy in storage.tf. `on_failure = continue`
# keeps destroy unblocked when the cluster is already unreachable.
resource "null_resource" "drain_ingest_on_destroy" {
  count = local.ingest_enabled ? 1 : 0

  triggers = {
    cluster_name = module.eks.cluster_name
    aws_region   = var.aws_region
    namespace    = local.namespace
    svc_name     = local.ingest_service_name
    role_arn     = var.role_arn == null ? "" : var.role_arn
    external_id  = var.external_id == null ? "" : var.external_id
    script_path  = "${path.module}/scripts/drain-ingest-service.sh"
  }

  provisioner "local-exec" {
    when        = destroy
    on_failure  = continue
    interpreter = ["/bin/bash", "-c"]
    command     = <<-EOT
      bash "${self.triggers.script_path}" \
        "${self.triggers.cluster_name}" \
        "${self.triggers.aws_region}" \
        "${self.triggers.role_arn}" \
        "${self.triggers.external_id}" \
        "${self.triggers.namespace}" \
        "${self.triggers.svc_name}"
    EOT
  }

  # depends_on inverts on destroy: this null_resource is destroyed BEFORE the
  # Service, the LBC and the VPC, which is exactly what we need — drain runs
  # while the cluster network is still up. module.vpc is what holds the NAT
  # gateway the LBC's AWS calls go out through; nothing else orders it.
  depends_on = [
    kubernetes_service_v1.ingest,
    helm_release.lbc,
    module.vpc,
  ]
}
