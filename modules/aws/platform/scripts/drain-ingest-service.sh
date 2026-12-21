#!/usr/bin/env bash
# Pre-destroy helper: delete the ingest LoadBalancer Service and wait for the
# AWS LB Controller to clear its finalizer (i.e. actually call
# DeleteLoadBalancer on the NLB). Run this BEFORE `terraform destroy` removes
# NAT — the LBC pod runs in private subnets and needs outbound to the EC2 API
# to delete the NLB; without this step destroy hangs ~20 min on the Service
# while the LBC's calls time out.
#
# Usage:
#   drain-ingest-service.sh <cluster-name> <aws-region> [role-arn] [external-id] [namespace] [svc-name]
#
# Namespace defaults to "tokonoma", svc-name to "quickwit-ingest". Role ARN +
# external ID are only needed for BYOC: if set, the script assumes that role
# before touching the cluster.
#
# Exits 0 on success or when the Service is already gone. The TF caller wraps
# this in `on_failure = continue`, so any non-zero exit (e.g. cluster
# unreachable) just lets `terraform destroy` proceed.

set -euo pipefail

if [[ $# -lt 2 ]]; then
  echo "usage: $0 <cluster-name> <aws-region> [role-arn] [external-id] [namespace] [svc-name]" >&2
  exit 2
fi

CLUSTER_NAME=$1
AWS_REGION=$2
ROLE_ARN=${3:-}
EXTERNAL_ID=${4:-}
NAMESPACE=${5:-tokonoma}
SVC_NAME=${6:-quickwit-ingest}

command -v kubectl >/dev/null 2>&1 || { echo "kubectl not on PATH" >&2; exit 1; }
command -v aws     >/dev/null 2>&1 || { echo "aws not on PATH"     >&2; exit 1; }

KUBECONFIG_FILE=$(mktemp -t kubeconfig-drain.XXXXXX)
export KUBECONFIG="$KUBECONFIG_FILE"
trap 'rm -f "$KUBECONFIG_FILE"' EXIT

if [[ -n "$ROLE_ARN" ]]; then
  EXT_ID_ARG=()
  if [[ -n "$EXTERNAL_ID" ]]; then
    EXT_ID_ARG=(--external-id "$EXTERNAL_ID")
  fi
  CREDS=$(aws sts assume-role \
    --role-arn "$ROLE_ARN" \
    --role-session-name tokonoma-drain-ingest \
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

echo "Draining ingest Service ${NAMESPACE}/${SVC_NAME} (waits for LBC finalizer)..."
kubectl -n "$NAMESPACE" delete svc "$SVC_NAME" \
  --wait=true \
  --ignore-not-found \
  --request-timeout=10m

echo "Ingest Service drained."
