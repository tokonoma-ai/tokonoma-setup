#!/usr/bin/env bash
# Pre-destroy helper: patch reclaim policy on all PVs bound to PVCs in the
# tokonoma namespace, then delete the PVCs so the EBS CSI driver reclaims the
# backing volumes. Run this BEFORE `terraform destroy` so that volumes aren't
# orphaned when the cluster is torn down.
#
# Usage:
#   cleanup-tokonoma-volumes.sh <cluster-name> <aws-region> [role-arn] [external-id] [namespace]
#
# Namespace defaults to "tokonoma". Role ARN + external ID are only needed for
# BYOC: if set, the script assumes that role before touching the cluster.
#
# Exits 0 on success, non-zero if any PV fails to terminate within the wait
# window. Safe to re-run: operations are idempotent.

set -euo pipefail

if [[ $# -lt 2 ]]; then
  echo "usage: $0 <cluster-name> <aws-region> [role-arn] [external-id] [namespace]" >&2
  exit 2
fi

CLUSTER_NAME=$1
AWS_REGION=$2
ROLE_ARN=${3:-}
EXTERNAL_ID=${4:-}
NAMESPACE=${5:-tokonoma}

command -v kubectl >/dev/null 2>&1 || { echo "kubectl not on PATH" >&2; exit 1; }
command -v aws     >/dev/null 2>&1 || { echo "aws not on PATH"     >&2; exit 1; }

KUBECONFIG_FILE=$(mktemp -t kubeconfig-cleanup.XXXXXX)
export KUBECONFIG="$KUBECONFIG_FILE"
trap 'rm -f "$KUBECONFIG_FILE"' EXIT

if [[ -n "$ROLE_ARN" ]]; then
  EXT_ID_ARG=()
  if [[ -n "$EXTERNAL_ID" ]]; then
    EXT_ID_ARG=(--external-id "$EXTERNAL_ID")
  fi
  CREDS=$(aws sts assume-role \
    --role-arn "$ROLE_ARN" \
    --role-session-name tokonoma-cleanup-volumes \
    "${EXT_ID_ARG[@]}" \
    --query 'Credentials.[AccessKeyId,SecretAccessKey,SessionToken]' \
    --output text)
  AWS_ACCESS_KEY_ID=$(echo "$CREDS" | cut -f1)
  AWS_SECRET_ACCESS_KEY=$(echo "$CREDS" | cut -f2)
  AWS_SESSION_TOKEN=$(echo "$CREDS" | cut -f3)
  export AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY AWS_SESSION_TOKEN
fi

aws eks update-kubeconfig \
  --name "$CLUSTER_NAME" \
  --region "$AWS_REGION" \
  --kubeconfig "$KUBECONFIG_FILE" >/dev/null

# Collect PVs bound to PVCs in $NAMESPACE. jsonpath keeps this dependency-free.
PVS=$(kubectl get pv \
  -o jsonpath="{range .items[?(@.spec.claimRef.namespace=='${NAMESPACE}')]}{.metadata.name}{'\n'}{end}" \
  || true)

if [[ -z "$PVS" ]]; then
  echo "No PVs bound to PVCs in namespace $NAMESPACE; nothing to clean up."
  exit 0
fi

# Without nodes, the EBS CSI controller can't run, so PVs can never be
# reclaimed. Common cause: `terraform destroy` was interrupted after the node
# group was torn down. Exit fast instead of burning the 10-minute PV-wait
# timeout — the storage.tf provisioner uses `on_failure = continue`.
NODE_COUNT=$(kubectl get nodes -o name 2>/dev/null | wc -l | tr -d ' ' || true)
if [[ "$NODE_COUNT" == "0" ]]; then
  echo "No nodes available in cluster $CLUSTER_NAME — EBS CSI controller can't reclaim PVs."
  echo "Skipping PVC cleanup; backing EBS volumes may need manual deletion. Find them with:"
  echo "  aws ec2 describe-volumes --region $AWS_REGION \\"
  echo "    --filters Name=tag:kubernetes.io/cluster/$CLUSTER_NAME,Values=owned"
  exit 0
fi

# Tear down workloads holding the PVCs first. Without this, the subsequent
# PVC delete blocks indefinitely because pods still mount the volumes — the
# pvc-protection finalizer keeps the PVC in Terminating until pods release.
echo "Deleting workloads in namespace $NAMESPACE..."
kubectl -n "$NAMESPACE" delete statefulset,deployment,daemonset --all \
  --ignore-not-found --wait=true

echo "Waiting up to 5 minutes for pods in $NAMESPACE to terminate..."
for _ in $(seq 1 60); do
  if [[ -z "$(kubectl get pod -n "$NAMESPACE" -o name 2>/dev/null)" ]]; then
    echo "All pods terminated."
    break
  fi
  sleep 5
done

echo "Patching reclaim policy to Delete on:"
echo "$PVS" | sed 's/^/  - /'
while read -r PV; do
  [[ -z "$PV" ]] && continue
  kubectl patch pv "$PV" --type merge \
    -p '{"spec":{"persistentVolumeReclaimPolicy":"Delete"}}'
done <<< "$PVS"

echo "Deleting all PVCs in namespace $NAMESPACE..."
kubectl -n "$NAMESPACE" delete pvc --all --wait=false

# Wait for PVs to terminate. CSI driver must still be running in-cluster for
# the underlying EBS volumes to be deleted — that's why this step has to
# happen BEFORE `terraform destroy` tears the cluster down.
echo "Waiting for PVs to finish terminating (up to 10 minutes)..."
for _ in $(seq 1 120); do
  REMAINING=$(echo "$PVS" | xargs -I{} kubectl get pv {} --ignore-not-found -o name 2>/dev/null | wc -l | tr -d ' ')
  if [[ "$REMAINING" == "0" ]]; then
    echo "All PVs reclaimed."
    exit 0
  fi
  sleep 5
done

echo "Timed out waiting for PVs to reclaim. Remaining:" >&2
echo "$PVS" | xargs -I{} kubectl get pv {} --ignore-not-found -o name 2>/dev/null >&2 || true
echo "Their backing EBS volumes will outlive the cluster; find them with:" >&2
echo "  aws ec2 describe-volumes --region $AWS_REGION \\" >&2
echo "    --filters Name=tag:kubernetes.io/cluster/$CLUSTER_NAME,Values=owned" >&2
exit 1
