#!/usr/bin/env bash
#
# Spin up a local Kubernetes cluster for testing.
#
# Usage:
#   ./local-cluster.sh minikube      # use Minikube
#   ./local-cluster.sh kind          # use kind
#   ./local-cluster.sh k3d           # use k3d
#   ./local-cluster.sh delete        # delete the cluster
#
set -euo pipefail

TOOL="${1:-kind}"
CLUSTER_NAME="helloworld-dev"

case "${TOOL}" in
  minikube)
    minikube start --profile="${CLUSTER_NAME}" --cpus=4 --memory=8g --driver=docker
    minikube addons enable -p "${CLUSTER_NAME}" metrics-server
    echo
    echo "Cluster ready. Switch context with:"
    echo "  kubectl config use-context ${CLUSTER_NAME}"
    ;;
  kind)
    cat <<EOF | kind create cluster --name "${CLUSTER_NAME}" --config=-
kind: Cluster
apiVersion: kind.x-k8s.io/v1alpha4
nodes:
  - role: control-plane
    extraPortMappings:
      - containerPort: 80
        hostPort: 80
        protocol: TCP
      - containerPort: 443
        hostPort: 443
        protocol: TCP
  - role: worker
  - role: worker
EOF
    echo
    echo "Cluster ready. Context: kind-${CLUSTER_NAME}"
    ;;
  k3d)
    k3d cluster create "${CLUSTER_NAME}" \
      --servers 1 --agents 2 \
      --port "80:80@loadbalancer" \
      --port "443:443@loadbalancer"
    echo
    echo "Cluster ready. Context: k3d-${CLUSTER_NAME}"
    ;;
  delete)
    minikube delete --profile="${CLUSTER_NAME}" 2>/dev/null || true
    kind delete cluster --name "${CLUSTER_NAME}" 2>/dev/null || true
    k3d cluster delete "${CLUSTER_NAME}" 2>/dev/null || true
    echo "Deleted clusters matching ${CLUSTER_NAME}"
    ;;
  *)
    echo "Usage: $0 {minikube|kind|k3d|delete}"
    exit 1
    ;;
esac
