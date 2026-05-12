# Hello World — Production-Ready Kubernetes Deployment

A complete, working template for deploying a containerized API to Kubernetes using the F5 NGINX Ingress Controller and cert-manager.

## What's included

```
helloworld-k8s/
├── app/                          # Sample Flask app + Dockerfile
│   ├── app.py
│   ├── Dockerfile
│   └── requirements.txt
├── manifests/                    # Raw kubectl-applyable YAML
│   ├── 00-namespace.yaml
│   ├── 01-serviceaccount.yaml
│   ├── 02-configmap.yaml
│   ├── 03-secret.yaml            # template — replace before applying
│   ├── 04-deployment.yaml
│   ├── 05-service.yaml
│   ├── 06a-virtualserver.yaml    # F5 NGINX CRD (preferred)
│   ├── 06b-ingress.yaml          # standard Ingress (alternative)
│   ├── 07-pdb.yaml
│   ├── 08-hpa.yaml
│   ├── 09-networkpolicy.yaml
│   ├── 10-clusterissuer.yaml     # cert-manager + Let's Encrypt
│   └── 11-jwt-policy.yaml        # optional — JWT auth at the edge
├── helm-charts/helloworld/       # Helm chart (alternative to raw manifests)
│   ├── Chart.yaml
│   ├── values.yaml
│   └── templates/
│       ├── _helpers.tpl
│       ├── deployment.yaml
│       ├── ingress.yaml
│       └── resources.yaml
├── scripts/
│   ├── deploy.sh                 # end-to-end deployment
│   ├── build-image.sh            # build & tag the container image
│   └── local-cluster.sh          # spin up minikube/kind/k3d locally
└── README.md
```

## Prerequisites

- A Kubernetes cluster (local or cloud) and a working `kubectl` context
- `helm` ≥ 3.19
- `docker` (or any OCI builder) to build the image
- A domain you control, with DNS pointing at the ingress LoadBalancer IP

## Two ways to deploy

### Option A — Raw manifests (start here for learning)

```bash
# 1. Edit placeholders
#    - manifests/03-secret.yaml         (real secrets)
#    - manifests/04-deployment.yaml     (your image)
#    - manifests/06a-virtualserver.yaml (your hostname)
#    - manifests/10-clusterissuer.yaml  (your email)

# 2. Build & push your image
cd app
docker build -t myrepo/helloworld:v1.0.0 .
docker push myrepo/helloworld:v1.0.0

# 3. Run the deploy script
./scripts/deploy.sh
```

The script installs the F5 NGINX Ingress Controller, cert-manager, the ClusterIssuer, then applies all manifests in order.

### Option B — Helm chart (use this for repeatable installs)

```bash
# 1. Install platform components (once per cluster)
helm install nic oci://ghcr.io/nginx/charts/nginx-ingress \
  --namespace nginx-ingress --create-namespace \
  --set controller.enableCustomResources=true \
  --set controller.replicaCount=2

helm repo add jetstack https://charts.jetstack.io
helm install cert-manager jetstack/cert-manager \
  --namespace cert-manager --create-namespace \
  --set crds.enabled=true

kubectl apply -f manifests/10-clusterissuer.yaml

# 2. Install the app
helm install helloworld helm-charts/helloworld \
  --namespace helloworld --create-namespace \
  --set image.repository=myrepo/helloworld \
  --set image.tag=v1.0.0 \
  --set hostname=hello.example.com \
  --set secrets.apiKey=$REAL_API_KEY

# 3. Upgrade later with new values
helm upgrade helloworld helm-charts/helloworld \
  --namespace helloworld \
  --set image.tag=v1.0.1

# 4. Rollback if something breaks
helm rollback helloworld -n helloworld
```

## Local development

```bash
# Spin up a local cluster (pick one)
./scripts/local-cluster.sh kind          # recommended for testing
./scripts/local-cluster.sh minikube      # most features out of the box
./scripts/local-cluster.sh k3d           # lightest footprint

# Build the image and load it into the cluster
./scripts/build-image.sh v1.0.0
kind load docker-image myrepo/helloworld:v1.0.0 --name helloworld-dev

# Deploy
./scripts/deploy.sh
```

## Verifying the deployment

```bash
kubectl get all -n helloworld
kubectl get vs,certificate -n helloworld
kubectl describe vs helloworld -n helloworld

# Test the endpoint
curl -v https://hello.example.com/
```

## Important notes

- **Don't commit real secrets.** `manifests/03-secret.yaml` is a template. Use Sealed Secrets, External Secrets Operator, or SOPS for real secrets.
- **Don't use the community ingress-nginx.** That project reaches end-of-life in March 2026. This template uses the F5 NGINX Ingress Controller (`nginx/kubernetes-ingress`), which is actively maintained.
- **Pin image tags.** Never use `:latest` in production. The Helm chart and manifests default to explicit versions.
- **Test with Let's Encrypt staging first.** Real Let's Encrypt has strict rate limits. The `10-clusterissuer.yaml` includes both staging and prod issuers — point your VirtualServer at `letsencrypt-staging` while testing.

## Teardown

```bash
./scripts/deploy.sh --uninstall
# or, for the Helm path:
helm uninstall helloworld -n helloworld
kubectl delete namespace helloworld
```
