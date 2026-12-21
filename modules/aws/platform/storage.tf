resource "kubernetes_namespace_v1" "tokonoma" {
  metadata {
    name = local.namespace
  }

  depends_on = [module.eks]
}

resource "kubernetes_storage_class_v1" "gp3" {
  metadata {
    name = "gp3"
  }

  storage_provisioner    = "ebs.csi.aws.com"
  reclaim_policy         = "Retain"
  volume_binding_mode    = "WaitForFirstConsumer"
  allow_volume_expansion = true

  parameters = {
    type      = "gp3"
    encrypted = "true"
  }

  depends_on = [aws_eks_addon.ebs_csi]
}

# Destroy-time hook: delete tokonoma-namespace PVCs while the cluster is
# still alive so the EBS CSI driver can reclaim the backing volumes. Without
# this, `terraform destroy` removes the cluster before anything reclaims the
# volumes (reclaim_policy=Retain above is deliberate during normal operation).
#
# Gated by `auto_cleanup_tokonoma_pvcs_on_destroy` (on by default — flip to
# false to preserve stateful data and clean up yourself). The manual cleanup
# command, when the hook is disabled, is:
#   bash modules/aws/platform/scripts/cleanup-tokonoma-volumes.sh \
#     <cluster> <region> [role-arn] [external-id] [namespace]
#
# `on_failure = continue` keeps destroy unblocked when the cluster is already
# unreachable (e.g. deleted out-of-band). Values must be baked into triggers —
# destroy-time provisioners can only reference `self`.
resource "null_resource" "pvc_cleanup_on_destroy" {
  count = var.auto_cleanup_tokonoma_pvcs_on_destroy ? 1 : 0

  triggers = {
    cluster_name = module.eks.cluster_name
    aws_region   = var.aws_region
    namespace    = local.namespace
    role_arn     = var.role_arn == null ? "" : var.role_arn
    external_id  = var.external_id == null ? "" : var.external_id
    script_path  = "${path.module}/scripts/cleanup-tokonoma-volumes.sh"
  }

  # Replacing this resource runs the destroy-time provisioner below against
  # the LIVE cluster: it deletes every workload and PVC in the namespace and
  # their EBS volumes. script_path changes whenever path.module does (a module
  # restructure, or switching between git, registry and local sources), so a
  # path change alone must never force a replacement. The cost of ignoring it
  # is a stale path at a real `terraform destroy`, where on_failure = continue
  # leaves volumes behind instead of deleting live data.
  lifecycle {
    ignore_changes = [triggers["script_path"]]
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
        "${self.triggers.namespace}"
    EOT
  }

  # depends_on inverts on destroy: this runs before everything listed here
  # is torn down. Reclaiming a Released PV takes a node for the EBS CSI
  # controller to run on (module.eks, which holds the node group) and egress
  # for it to reach the EC2 API: the nodes are in private subnets with only an
  # S3 endpoint, so that is the NAT gateway and its route (module.vpc, which
  # nothing else here orders this after). The namespace keeps the PVCs and
  # their workloads in place for the script to delete; it already depends on
  # module.eks, which is listed anyway so the requirement reads directly.
  depends_on = [
    module.eks,
    module.vpc,
    kubernetes_namespace_v1.tokonoma,
    kubernetes_storage_class_v1.gp3,
    aws_eks_addon.ebs_csi,
  ]
}
