#!/usr/bin/env bash
#
# Hello World - end-to-end Kubernetes deployment script
#
# Deploys:
#   1. F5 NGINX Ingress Controller (via Helm)
#   2. cert-manager (via Helm)
#   3. ClusterIssuer for Let's Encrypt
#   4. The Hello World app and all its manifests
#
# Prerequisites:
#   - kubectl configured against your target cluster
#   - helm >= 3.19
#   - DNS record for your domain pointing at the LoadBalancer IP
#     (you'll get the IP after step 1; create the DNS record before step 4)
#
# Usage:
#   ./deploy.sh           # full install
#   ./deploy.sh --uninstall   # tear everything down
#
set -euo pipefail

# ---- Configuration -------------------------------------------------------
APP_NAMESPACE="helloworld"
NIC_NAMESPACE="nginx-ingress"
CM_NAMESPACE="cert-manager"
NIC_VERSION="v5.4.1"          # F5 NGINX Ingress Controller version
CM_VERSION="v1.16.1"          # cert-manager version - update as needed
MANIFEST_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/manifests"

# Colors for log output
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
NC='\033[0m'

log()   { echo -e "${GREEN}[$(date +%H:%M:%S)]${NC} $*"; }
warn()  { echo -e "${YELLOW}[$(date +%H:%M:%S)] WARN:${NC} $*"; }
error() { echo -e "${RED}[$(date +%H:%M:%S)] ERROR:${NC} $*" >&2; }

check_prereqs() {
  log "Checking prerequisites..."
  command -v kubectl >/dev/null || { error "kubectl not found"; exit 1; }
  command -v helm >/dev/null    || { error "helm not found"; exit 1; }
  kubectl cluster-info >/dev/null || { error "kubectl not connected to a cluster"; exit 1; }
  log "OK - kubectl connected to: $(kubectl config current-context)"
}

# ---- Step 1: Install F5 NGINX Ingress Controller -------------------------
install_nic() {
  log "Step 1/4: Installing F5 NGINX Ingress Controller ${NIC_VERSION}..."

  # CRDs first (VirtualServer, Policy, TransportServer, etc.)
  kubectl apply -f "https://raw.githubusercontent.com/nginx/kubernetes-ingress/${NIC_VERSION}/deploy/crds.yaml"

  # Controller via Helm from the official OCI registry
  helm upgrade --install nic oci://ghcr.io/nginx/charts/nginx-ingress \
    --namespace "${NIC_NAMESPACE}" \
    --create-namespace \
    --set controller.ingressClass.name=nginx \
    --set controller.service.type=LoadBalancer \
    --set controller.enableCustomResources=true \
    --set controller.enableSnippets=false \
    --set controller.replicaCount=2 \
    --set controller.healthStatus=true \
    --wait --timeout 5m

  log "Waiting for LoadBalancer to get an external IP..."
  for i in {1..60}; do
    EXTERNAL_IP=$(kubectl get svc -n "${NIC_NAMESPACE}" nic-nginx-ingress-controller \
      -o jsonpath='{.status.loadBalancer.ingress[0].ip}' 2>/dev/null || true)
    if [ -z "$EXTERNAL_IP" ]; then
      EXTERNAL_IP=$(kubectl get svc -n "${NIC_NAMESPACE}" nic-nginx-ingress-controller \
        -o jsonpath='{.status.loadBalancer.ingress[0].hostname}' 2>/dev/null || true)
    fi
    if [ -n "$EXTERNAL_IP" ]; then
      log "F5 NGINX Ingress Controller is reachable at: ${EXTERNAL_IP}"
      log ">>> Create a DNS A/CNAME record pointing your domain at ${EXTERNAL_IP} <<<"
      return 0
    fi
    sleep 5
  done
  warn "LoadBalancer didn't get an external IP within 5 minutes."
  warn "Check: kubectl get svc -n ${NIC_NAMESPACE}"
}

# ---- Step 2: Install cert-manager ----------------------------------------
install_cert_manager() {
  log "Step 2/4: Installing cert-manager ${CM_VERSION}..."

  helm repo add jetstack https://charts.jetstack.io --force-update
  helm repo update

  helm upgrade --install cert-manager jetstack/cert-manager \
    --namespace "${CM_NAMESPACE}" \
    --create-namespace \
    --version "${CM_VERSION}" \
    --set crds.enabled=true \
    --wait --timeout 5m

  log "Waiting for cert-manager webhook to become ready..."
  kubectl wait --for=condition=Available --timeout=2m \
    -n "${CM_NAMESPACE}" deployment/cert-manager-webhook
}

# ---- Step 3: Apply ClusterIssuer -----------------------------------------
apply_cluster_issuer() {
  log "Step 3/4: Applying Let's Encrypt ClusterIssuer..."
  warn "Make sure you've edited the email field in 10-clusterissuer.yaml!"
  kubectl apply -f "${MANIFEST_DIR}/10-clusterissuer.yaml"
}

# ---- Step 4: Deploy the Hello World app ----------------------------------
deploy_app() {
  log "Step 4/4: Deploying Hello World app..."
  warn "Make sure you've edited the hostname in 06a-virtualserver.yaml!"
  warn "Make sure you've replaced the image and secret placeholders!"

  # Apply in numbered order. The 06b-ingress.yaml is the alternative form -
  # comment one or the other out based on your preference.
  kubectl apply -f "${MANIFEST_DIR}/00-namespace.yaml"
  kubectl apply -f "${MANIFEST_DIR}/01-serviceaccount.yaml"
  kubectl apply -f "${MANIFEST_DIR}/02-configmap.yaml"
  kubectl apply -f "${MANIFEST_DIR}/03-secret.yaml"
  kubectl apply -f "${MANIFEST_DIR}/04-deployment.yaml"
  kubectl apply -f "${MANIFEST_DIR}/05-service.yaml"
  kubectl apply -f "${MANIFEST_DIR}/06a-virtualserver.yaml"   # OR 06b-ingress.yaml
  kubectl apply -f "${MANIFEST_DIR}/07-pdb.yaml"
  kubectl apply -f "${MANIFEST_DIR}/08-hpa.yaml"
  kubectl apply -f "${MANIFEST_DIR}/09-networkpolicy.yaml"
  # 11-jwt-policy.yaml is optional - apply only if you need JWT auth at the edge

  log "Waiting for pods to become ready..."
  kubectl wait --for=condition=Available --timeout=3m \
    -n "${APP_NAMESPACE}" deployment/helloworld

  log "Checking VirtualServer status..."
  kubectl get virtualserver -n "${APP_NAMESPACE}"

  log "Checking Certificate status..."
  for i in {1..30}; do
    READY=$(kubectl get certificate helloworld-tls -n "${APP_NAMESPACE}" \
      -o jsonpath='{.status.conditions[?(@.type=="Ready")].status}' 2>/dev/null || echo "")
    if [ "$READY" == "True" ]; then
      log "TLS certificate issued successfully"
      break
    fi
    if [ $i -eq 30 ]; then
      warn "Cert not ready after 5 min. Check: kubectl describe cert helloworld-tls -n ${APP_NAMESPACE}"
    fi
    sleep 10
  done
}

# ---- Verification --------------------------------------------------------
verify() {
  log "Verification:"
  echo
  echo "  kubectl get all -n ${APP_NAMESPACE}"
  kubectl get all -n "${APP_NAMESPACE}" || true
  echo
  echo "  kubectl get vs,certificate -n ${APP_NAMESPACE}"
  kubectl get vs,certificate -n "${APP_NAMESPACE}" || true
  echo
  log "If DNS is configured, test with: curl -v https://<your-hostname>/"
}

# ---- Uninstall -----------------------------------------------------------
uninstall() {
  log "Tearing everything down..."
  kubectl delete -f "${MANIFEST_DIR}/" --ignore-not-found || true
  helm uninstall -n "${CM_NAMESPACE}" cert-manager || true
  helm uninstall -n "${NIC_NAMESPACE}" nic || true
  kubectl delete namespace "${APP_NAMESPACE}" --ignore-not-found
  kubectl delete namespace "${NIC_NAMESPACE}" --ignore-not-found
  kubectl delete namespace "${CM_NAMESPACE}" --ignore-not-found
  log "Done"
}

# ---- Main ----------------------------------------------------------------
main() {
  if [ "${1:-}" == "--uninstall" ]; then
    uninstall
    exit 0
  fi

  check_prereqs
  install_nic
  install_cert_manager
  apply_cluster_issuer
  deploy_app
  verify
  log "All done."
}

main "$@"
