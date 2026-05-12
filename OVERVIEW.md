# Kubernetes Hello World — Complete Reference

A production-ready template covering every manifest type you'll typically need, with explanations of authentication and certificate management.

---

## Table of contents

1. [Why the simple example was incomplete](#1-why-the-simple-example-was-incomplete)
2. [The full manifest catalog](#2-the-full-manifest-catalog)
3. [Complete Hello World deployment (all manifests)](#3-complete-hello-world-deployment-all-manifests)
4. [Authentication explained](#4-authentication-explained)
5. [Certificate management with cert-manager](#5-certificate-management-with-cert-manager)
6. [Local Kubernetes cluster options](#6-local-kubernetes-cluster-options)
7. [F5 NGINX Ingress Controller — full setup](#7-f5-nginx-ingress-controller--full-setup)
8. [Apply order and folder structure](#8-apply-order-and-folder-structure)
9. [Production checklist](#9-production-checklist)

---

## 1. Why the simple example was incomplete

The earlier diagram used only `Deployment` + `Service` to keep the picture readable. That's the *minimum* viable thing — it gets pods running and exposes them. But a real production workload also needs:

- **Isolation** — so this app doesn't share resources/permissions with unrelated apps (Namespace)
- **Configuration & secrets** — so you don't bake config into the image (ConfigMap, Secret)
- **Identity & permissions** — so the pod can prove who it is and access only what it should (ServiceAccount, Role, RoleBinding)
- **Availability guarantees** — so voluntary disruptions (node drains, upgrades) don't take you offline (PodDisruptionBudget)
- **Scaling** — so the app grows under load (HorizontalPodAutoscaler)
- **Storage** — for any data that must survive a pod restart (PersistentVolumeClaim)
- **External access with TLS** — proper HTTPS, not just a raw LoadBalancer (Ingress + cert-manager)
- **Network security** — so only allowed traffic reaches your pods (NetworkPolicy)

All of those are separate manifest types. You stitch them together into one app.

---

## 2. The full manifest catalog

Here's every native Kubernetes manifest type you're likely to use, grouped by purpose. Each is a `kind:` value in a YAML file.

### Workload resources (what runs)

| Kind | What it does | When to use |
|---|---|---|
| `Pod` | Smallest unit — one or more containers sharing a network/storage namespace | Almost never directly. Let a controller manage them. |
| `Deployment` | Manages a ReplicaSet of stateless pods, handles rolling updates | Stateless services (web apps, APIs) |
| `StatefulSet` | Like Deployment but each pod has stable identity, persistent storage, ordered startup | Databases, Kafka, anything with per-instance state |
| `DaemonSet` | Runs exactly one pod per node | Log collectors, node-level agents (Datadog, Fluent Bit) |
| `Job` | Runs a pod to completion, retries on failure | Batch tasks, migrations |
| `CronJob` | Schedules `Job`s on a cron expression | Periodic backups, reports |
| `ReplicaSet` | Maintains N pod replicas (low-level) | Use `Deployment` instead, which manages this for you |

### Networking

| Kind | What it does |
|---|---|
| `Service` | Stable virtual IP + DNS name for a group of pods. Types: `ClusterIP` (internal), `NodePort` (every node opens a port), `LoadBalancer` (cloud LB), `ExternalName` (DNS alias). |
| `Ingress` | HTTP/S routing layer in front of Services — host/path-based routing, TLS termination |
| `IngressClass` | Tells the cluster which ingress controller (nginx, traefik, etc.) handles your Ingress |
| `Gateway` / `HTTPRoute` | The newer Gateway API, replacing Ingress over time. More expressive, supports L4 + L7. |
| `NetworkPolicy` | Firewall rules at the pod level. Default is "allow all" — you have to opt in to restrictions. |
| `EndpointSlice` | List of pod IPs backing a Service. Managed automatically. |

### Configuration & secrets

| Kind | What it does |
|---|---|
| `ConfigMap` | Non-sensitive key/value config — environment variables, config files |
| `Secret` | Sensitive data (passwords, tokens, TLS certs). **Base64-encoded, not encrypted at rest by default** — enable encryption at rest separately, or use an external secret manager. |

### Storage

| Kind | What it does |
|---|---|
| `PersistentVolume` (PV) | A piece of storage in the cluster (provisioned by admin or dynamically) |
| `PersistentVolumeClaim` (PVC) | A pod's *request* for storage. Binds to a PV. |
| `StorageClass` | Defines how PVs are dynamically provisioned (gp3 on AWS, premium-ssd on Azure, etc.) |

### Identity, permissions & policy

| Kind | What it does |
|---|---|
| `Namespace` | Logical isolation boundary. Most resources live in a namespace. |
| `ServiceAccount` | Identity for processes running in pods (so they can authenticate to the API server) |
| `Role` | A set of permissions, scoped to a namespace |
| `ClusterRole` | A set of permissions, cluster-wide |
| `RoleBinding` | Grants a `Role` to a user, group, or ServiceAccount in a namespace |
| `ClusterRoleBinding` | Same, but cluster-wide |
| `ResourceQuota` | Hard limits on total CPU/memory/object counts in a namespace |
| `LimitRange` | Default min/max CPU/memory per pod in a namespace |
| `PodDisruptionBudget` (PDB) | **Yes — this is what you asked about.** Limits how many pods of a workload can be voluntarily disrupted at once. |

### Scaling

| Kind | What it does |
|---|---|
| `HorizontalPodAutoscaler` (HPA) | Scales replicas up/down based on CPU, memory, or custom metrics |
| `VerticalPodAutoscaler` (VPA) | Adjusts CPU/memory *requests* of pods (separate install, not built-in) |

### Extensibility

| Kind | What it does |
|---|---|
| `CustomResourceDefinition` (CRD) | Lets you define new kinds. cert-manager, Argo CD, Istio all install CRDs. |

### A note on PodDisruptionBudget

You heard right. A `PodDisruptionBudget` ensures a minimum number of pods stay running during **voluntary disruptions** — things like node drains for upgrades, cluster autoscaler shrinking, or `kubectl drain`. It does **not** protect against involuntary disruptions (node hardware failure, kernel panic) — that's what multiple replicas + anti-affinity are for.

Without a PDB, when you drain a node, Kubernetes will happily evict all your pods on that node at once, possibly causing downtime. With a PDB saying `minAvailable: 2`, the eviction will block until enough replacement pods are healthy elsewhere.

I left it out of the first example purely because it wasn't needed for a single-pod demo — but for anything with multiple replicas in production, you want one.

---

## 3. Complete Hello World deployment (all manifests)

Below is the full set of manifests for a production-ready Hello World service. Save each as a separate file in a `manifests/` folder.

### 3.1 Namespace

```yaml
# 00-namespace.yaml
apiVersion: v1
kind: Namespace
metadata:
  name: helloworld
  labels:
    name: helloworld
    # Enable Pod Security Standards (restricted = strictest)
    pod-security.kubernetes.io/enforce: restricted
    pod-security.kubernetes.io/audit: restricted
    pod-security.kubernetes.io/warn: restricted
```

Namespaces isolate resources. Everything below lives inside `helloworld`. The Pod Security labels enforce a security baseline — non-root containers, no privileged mode, etc.

### 3.2 ServiceAccount + RBAC

```yaml
# 01-serviceaccount.yaml
apiVersion: v1
kind: ServiceAccount
metadata:
  name: helloworld
  namespace: helloworld
automountServiceAccountToken: false  # opt-in: only mount the token if you actually need it
---
apiVersion: rbac.authorization.k8s.io/v1
kind: Role
metadata:
  name: helloworld-reader
  namespace: helloworld
rules:
  # Example: allow reading ConfigMaps in this namespace
  - apiGroups: [""]
    resources: ["configmaps"]
    verbs: ["get", "list", "watch"]
---
apiVersion: rbac.authorization.k8s.io/v1
kind: RoleBinding
metadata:
  name: helloworld-reader
  namespace: helloworld
subjects:
  - kind: ServiceAccount
    name: helloworld
    namespace: helloworld
roleRef:
  kind: Role
  name: helloworld-reader
  apiGroup: rbac.authorization.k8s.io
```

Every pod runs as a `ServiceAccount`. By default it's `default`, which is bad practice — create one per app. The Role + RoleBinding grant *minimum* permissions (here, just reading configmaps in the same namespace). This follows least-privilege.

### 3.3 ConfigMap

```yaml
# 02-configmap.yaml
apiVersion: v1
kind: ConfigMap
metadata:
  name: helloworld-config
  namespace: helloworld
data:
  GREETING: "Hello"
  LOG_LEVEL: "info"
  # You can also store whole files
  app.conf: |
    timeout=30s
    max_connections=100
```

### 3.4 Secret

```yaml
# 03-secret.yaml
apiVersion: v1
kind: Secret
metadata:
  name: helloworld-secret
  namespace: helloworld
type: Opaque
stringData:
  # stringData is plain text; Kubernetes will base64-encode it for you
  API_KEY: "replace-me-with-real-value"
  DB_PASSWORD: "replace-me-too"
```

**Important:** Don't commit real secrets to git. In real life, use one of:

- **Sealed Secrets** (Bitnami) — encrypt at rest, decryptable only in your cluster
- **External Secrets Operator** — pulls from AWS Secrets Manager, Vault, GCP Secret Manager, etc.
- **SOPS** + Helm — encrypted secrets in git, decrypted at apply time

### 3.5 Deployment

```yaml
# 04-deployment.yaml
apiVersion: apps/v1
kind: Deployment
metadata:
  name: helloworld
  namespace: helloworld
  labels:
    app: helloworld
spec:
  replicas: 3
  revisionHistoryLimit: 5
  strategy:
    type: RollingUpdate
    rollingUpdate:
      maxSurge: 1
      maxUnavailable: 0
  selector:
    matchLabels:
      app: helloworld
  template:
    metadata:
      labels:
        app: helloworld
    spec:
      serviceAccountName: helloworld
      automountServiceAccountToken: false
      securityContext:
        runAsNonRoot: true
        runAsUser: 1000
        fsGroup: 1000
        seccompProfile:
          type: RuntimeDefault
      # Spread pods across nodes for availability
      topologySpreadConstraints:
        - maxSkew: 1
          topologyKey: kubernetes.io/hostname
          whenUnsatisfiable: ScheduleAnyway
          labelSelector:
            matchLabels:
              app: helloworld
      containers:
        - name: app
          image: myrepo/helloworld:v1.0.0   # always pin a version, never use :latest
          imagePullPolicy: IfNotPresent
          ports:
            - name: http
              containerPort: 5000
              protocol: TCP
          env:
            - name: GREETING
              valueFrom:
                configMapKeyRef:
                  name: helloworld-config
                  key: GREETING
            - name: API_KEY
              valueFrom:
                secretKeyRef:
                  name: helloworld-secret
                  key: API_KEY
          resources:
            requests:
              cpu: 100m
              memory: 128Mi
            limits:
              cpu: 500m
              memory: 256Mi
          livenessProbe:
            httpGet:
              path: /healthz
              port: http
            initialDelaySeconds: 15
            periodSeconds: 20
          readinessProbe:
            httpGet:
              path: /ready
              port: http
            initialDelaySeconds: 5
            periodSeconds: 10
          startupProbe:
            httpGet:
              path: /healthz
              port: http
            failureThreshold: 30
            periodSeconds: 5
          securityContext:
            allowPrivilegeEscalation: false
            readOnlyRootFilesystem: true
            capabilities:
              drop: ["ALL"]
          volumeMounts:
            - name: tmp
              mountPath: /tmp
            - name: config
              mountPath: /etc/app
              readOnly: true
      volumes:
        - name: tmp
          emptyDir: {}
        - name: config
          configMap:
            name: helloworld-config
            items:
              - key: app.conf
                path: app.conf
```

Things to notice: a non-root user, dropped capabilities, read-only root filesystem, resource requests *and* limits, three kinds of probes (startup/liveness/readiness — they serve different purposes), and topology spread so replicas don't all land on the same node.

### 3.6 Service

```yaml
# 05-service.yaml
apiVersion: v1
kind: Service
metadata:
  name: helloworld
  namespace: helloworld
  labels:
    app: helloworld
spec:
  type: ClusterIP   # internal only; Ingress handles external access
  selector:
    app: helloworld
  ports:
    - name: http
      port: 80
      targetPort: http
      protocol: TCP
```

Use `ClusterIP` and let an Ingress handle external traffic — it gives you path/host routing and TLS termination in one place.

### 3.7 Ingress (external access with TLS)

> **Heads up:** the example below uses the community `ingress-nginx` controller (the historical default in `kubernetes/ingress-nginx`). The Kubernetes community has announced this project will reach **end-of-life in March 2026** — no more bug fixes or security patches after that. For any new project, use the **F5 NGINX Ingress Controller** instead, which is a separate, actively-maintained product from `nginxinc/kubernetes-ingress`. See [section 7](#7-f5-nginx-ingress-controller--full-setup) for the full setup and a rewritten version of this Ingress.

```yaml
# 06-ingress.yaml
apiVersion: networking.k8s.io/v1
kind: Ingress
metadata:
  name: helloworld
  namespace: helloworld
  annotations:
    cert-manager.io/cluster-issuer: letsencrypt-prod
    nginx.ingress.kubernetes.io/ssl-redirect: "true"
spec:
  ingressClassName: nginx
  tls:
    - hosts:
        - hello.example.com
      secretName: helloworld-tls   # cert-manager will create this Secret
  rules:
    - host: hello.example.com
      http:
        paths:
          - path: /
            pathType: Prefix
            backend:
              service:
                name: helloworld
                port:
                  number: 80
```

The `cert-manager.io/cluster-issuer` annotation tells cert-manager to obtain and renew the TLS cert automatically. More on that in section 5.

### 3.8 PodDisruptionBudget

```yaml
# 07-pdb.yaml
apiVersion: policy/v1
kind: PodDisruptionBudget
metadata:
  name: helloworld
  namespace: helloworld
spec:
  minAvailable: 2    # always keep at least 2 pods running during voluntary disruptions
  selector:
    matchLabels:
      app: helloworld
```

With 3 replicas and `minAvailable: 2`, only 1 pod can be voluntarily evicted at a time. You can also express this as `maxUnavailable: 1` — they're equivalent here. Use percentages (`minAvailable: 50%`) if your replica count varies.

### 3.9 HorizontalPodAutoscaler

```yaml
# 08-hpa.yaml
apiVersion: autoscaling/v2
kind: HorizontalPodAutoscaler
metadata:
  name: helloworld
  namespace: helloworld
spec:
  scaleTargetRef:
    apiVersion: apps/v1
    kind: Deployment
    name: helloworld
  minReplicas: 3
  maxReplicas: 20
  metrics:
    - type: Resource
      resource:
        name: cpu
        target:
          type: Utilization
          averageUtilization: 70
    - type: Resource
      resource:
        name: memory
        target:
          type: Utilization
          averageUtilization: 80
  behavior:
    scaleDown:
      stabilizationWindowSeconds: 300
      policies:
        - type: Percent
          value: 50
          periodSeconds: 60
    scaleUp:
      stabilizationWindowSeconds: 0
      policies:
        - type: Percent
          value: 100
          periodSeconds: 30
```

Requires the metrics-server addon. The `behavior` block prevents flapping — scale up fast, scale down slow.

### 3.10 NetworkPolicy

```yaml
# 09-networkpolicy.yaml
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: helloworld
  namespace: helloworld
spec:
  podSelector:
    matchLabels:
      app: helloworld
  policyTypes:
    - Ingress
    - Egress
  ingress:
    # Only allow traffic from the ingress controller namespace
    - from:
        - namespaceSelector:
            matchLabels:
              kubernetes.io/metadata.name: ingress-nginx
      ports:
        - protocol: TCP
          port: 5000
  egress:
    # Allow DNS
    - to:
        - namespaceSelector:
            matchLabels:
              kubernetes.io/metadata.name: kube-system
      ports:
        - protocol: UDP
          port: 53
        - protocol: TCP
          port: 53
    # Allow HTTPS to the outside world
    - to:
        - ipBlock:
            cidr: 0.0.0.0/0
            except:
              - 10.0.0.0/8       # don't allow random internal traffic
              - 172.16.0.0/12
              - 192.168.0.0/16
      ports:
        - protocol: TCP
          port: 443
```

NetworkPolicies are deny-by-default *once any policy selects a pod*. Before any policy exists, everything is allowed. Your CNI must support NetworkPolicies (Calico, Cilium yes; flannel by itself, no).

---

## 4. Authentication explained

This is where most newcomers get confused, so let's be precise. There are two completely separate authentication questions:

1. **How does a *user* (you) authenticate to the cluster?** (When you run `kubectl`.)
2. **How does an end user authenticate to *your application*?** (When they curl `https://hello.example.com`.)

### 4.1 How users authenticate to the Kubernetes API server

Kubernetes itself has **no built-in user database**. There is no `kubectl create user`. Instead, the API server supports several authentication *methods*, and it's your job to wire one up.

#### Method 1 — X.509 client certificates (most common in DIY clusters)

Every kubeconfig file you've ever seen has a `users:` section that points to a cert and key:

```yaml
users:
- name: alice
  user:
    client-certificate-data: <base64-encoded cert>
    client-key-data: <base64-encoded private key>
```

The cert's `CN` (Common Name) becomes the username, and `O` (Organization) entries become group memberships. The cluster's CA signs these certs. Tools like `kubeadm` and managed clusters generate them for the cluster admin automatically.

**Where these come from:** the cluster CA signs them. You generate a private key, create a CSR (certificate signing request), submit it via the `CertificateSigningRequest` API, and an admin approves it. The signed cert comes back, and you put it in your kubeconfig.

#### Method 2 — OIDC (the production answer for human users)

This is what you should actually use in a real org. The API server is configured with `--oidc-issuer-url` pointing at your identity provider (Okta, Google, Azure AD, Keycloak, Dex). When you run `kubectl`, a plugin like `kubelogin` opens a browser, you log in with SSO, and you get back a JWT. The API server validates the JWT against the OIDC provider's public keys, and the `email` (or whatever claim you configured) becomes your username.

Your kubeconfig looks like:

```yaml
users:
- name: alice
  user:
    exec:
      apiVersion: client.authentication.k8s.io/v1
      command: kubectl
      args:
        - oidc-login
        - get-token
        - --oidc-issuer-url=https://login.example.com/realms/k8s
        - --oidc-client-id=kubernetes
```

Tokens are short-lived (minutes to hours) and refresh automatically.

#### Method 3 — ServiceAccount tokens (for in-cluster apps, not humans)

When a pod talks to the API server, it uses a ServiceAccount token — a JWT signed by the cluster. With **Bound Service Account Tokens** (the modern default since 1.22), these are:

- Time-limited (default 1 hour)
- Audience-scoped (only valid for the API server, not other endpoints)
- Automatically rotated by the kubelet

The token is mounted at `/var/run/secrets/kubernetes.io/serviceaccount/token` inside the pod. Set `automountServiceAccountToken: false` on pods that don't need API access (most apps don't).

#### Method 4 — Cloud-provider IAM (on EKS / GKE / AKS)

On managed clusters, you usually use cloud IAM:

- **EKS:** AWS IAM users/roles are mapped to Kubernetes users via the `aws-auth` ConfigMap (legacy) or EKS access entries (newer). `aws eks get-token` exchanges an AWS signature for a Kubernetes-recognized bearer token.
- **GKE:** Google IAM identities authenticate via `gcloud` token exchange.
- **AKS:** Azure AD integration is built in.

This is what you should use on a managed cluster. Don't roll your own.

#### What about *authorization* (different from authentication)?

Authentication answers "who are you?". Authorization answers "what can you do?". Once you're authenticated as `alice@example.com`, Kubernetes checks **RBAC** rules (`Role`, `ClusterRole`, `RoleBinding`, `ClusterRoleBinding`) to decide if the request is allowed. The two are separate stages — you can be authenticated but unauthorized.

### 4.2 How end users authenticate to your Hello World app

This part is **completely outside Kubernetes**. Kubernetes doesn't authenticate HTTP requests to your app — your app does. You have a few options:

#### Option A — Build auth into the app

The traditional approach. Your Flask/Node/Go app validates tokens itself:
- Accept a JWT in the `Authorization: Bearer <token>` header
- Validate signature against your IdP's public keys (JWKS)
- Check expiry, audience, issuer claims
- Use the resulting identity for authorization

Token issuance happens at your IdP, not in Kubernetes. The user logs into Okta/Auth0/Cognito, gets a JWT, and sends it to your app.

#### Option B — Offload auth to the Ingress (recommended)

Better: don't make every app implement auth. Put authentication at the edge.

**nginx-ingress with OAuth2 Proxy:**

```yaml
metadata:
  annotations:
    nginx.ingress.kubernetes.io/auth-url: "https://oauth2-proxy.example.com/oauth2/auth"
    nginx.ingress.kubernetes.io/auth-signin: "https://oauth2-proxy.example.com/oauth2/start?rd=$escaped_request_uri"
```

The ingress redirects unauthenticated users to the OAuth2 proxy, which handles the OIDC flow with your IdP. Authenticated requests reach your app with identity headers (`X-Auth-Request-Email`, etc.).

**Service mesh approach (Istio, Linkerd):** declarative `AuthorizationPolicy` resources validate JWTs in front of every service, with no app code changes.

**API Gateway approach (Kong, Ambassador, Gloo):** API keys, JWT validation, OAuth flows configured per route.

#### Option C — mTLS between services (zero-trust internal)

For service-to-service calls inside the cluster, service meshes can require mutual TLS — every service has its own cert (auto-rotated) and both sides verify. Istio and Linkerd give you this with one annotation.

### 4.3 Where tokens come from — summary table

| Token type | Who issues it | Who uses it | Lifetime |
|---|---|---|---|
| Client certificate | Cluster CA | Human user (`kubectl`) | Months to a year |
| OIDC ID token | Your IdP (Okta, Google, etc.) | Human user (`kubectl`) | Minutes to hours, auto-refreshed |
| ServiceAccount token | Cluster (via API server) | Pod → API server | 1 hour, auto-rotated |
| Cloud IAM token | AWS / GCP / Azure | Human user (`kubectl`) on managed clusters | ~15 min, auto-refreshed |
| App JWT | Your IdP | End user → your app | Set by IdP; usually 1 hour |
| Service mesh cert | Mesh CA (Istio's `istiod`, Linkerd's identity service) | Pod → pod (mTLS) | 24h, auto-rotated |

---

## 5. Certificate management with cert-manager

[cert-manager](https://cert-manager.io) is the standard tool for managing TLS certificates in Kubernetes. It installs a set of CRDs and a controller that:

- Watches `Certificate` resources you create
- Talks to a configured issuer (Let's Encrypt, Vault, your private CA, AWS Private CA, Google CA Service)
- Stores the resulting cert + key as a `Secret`
- Renews automatically before expiry

### 5.1 Install cert-manager

```bash
kubectl apply -f https://github.com/cert-manager/cert-manager/releases/latest/download/cert-manager.yaml
```

Or via Helm:

```bash
helm repo add jetstack https://charts.jetstack.io
helm install cert-manager jetstack/cert-manager \
  --namespace cert-manager --create-namespace \
  --set crds.enabled=true
```

### 5.2 Create a ClusterIssuer (Let's Encrypt example)

A `ClusterIssuer` is cluster-wide; an `Issuer` is namespace-scoped. Pick `ClusterIssuer` if multiple namespaces share the same CA.

```yaml
# clusterissuer-letsencrypt.yaml
apiVersion: cert-manager.io/v1
kind: ClusterIssuer
metadata:
  name: letsencrypt-prod
spec:
  acme:
    email: ops@example.com
    server: https://acme-v02.api.letsencrypt.org/directory
    privateKeySecretRef:
      name: letsencrypt-prod-key
    solvers:
      - http01:
          ingress:
            class: nginx
```

Use Let's Encrypt's **staging** server (`https://acme-staging-v02.api.letsencrypt.org/directory`) while you test — production has tight rate limits.

### 5.3 Two ways to request a cert

**Implicit (via Ingress annotation) — easiest.** The Ingress in section 3.7 already has `cert-manager.io/cluster-issuer: letsencrypt-prod`. cert-manager watches Ingresses, sees the annotation, creates a `Certificate` for the hosts in the `tls:` block, performs the ACME challenge, and writes the cert into the `secretName` you specified. Done.

**Explicit (via Certificate resource) — more control.** Use this if you need the cert outside an Ingress context (a TCP service, a mesh-internal service, a webhook, etc.):

```yaml
apiVersion: cert-manager.io/v1
kind: Certificate
metadata:
  name: helloworld-tls
  namespace: helloworld
spec:
  secretName: helloworld-tls
  duration: 2160h        # 90 days
  renewBefore: 360h      # renew 15 days before expiry
  dnsNames:
    - hello.example.com
    - www.hello.example.com
  issuerRef:
    name: letsencrypt-prod
    kind: ClusterIssuer
```

### 5.4 ACME challenge types

When you ask Let's Encrypt for a cert, you must prove you control the domain. Two ways:

- **HTTP-01** — cert-manager creates a temporary Ingress route serving a challenge token at `/.well-known/acme-challenge/...`. Requires your domain to point at the ingress already. Simple but doesn't work for wildcard certs.
- **DNS-01** — cert-manager creates a TXT record in your DNS. Required for wildcards (`*.example.com`). Needs API credentials for your DNS provider (Route53, Cloudflare, etc.) configured in the issuer.

### 5.5 Private CAs

For internal services that aren't on the public internet, you can issue from your own CA:

```yaml
apiVersion: cert-manager.io/v1
kind: ClusterIssuer
metadata:
  name: internal-ca
spec:
  ca:
    secretName: internal-ca-key-pair    # a Secret with tls.crt + tls.key for your CA
```

Or use Vault, AWS Private CA, Google CA Service — cert-manager has integrations for all of them.

### 5.6 Verifying it worked

```bash
kubectl get certificate -n helloworld
# NAME             READY   SECRET            AGE
# helloworld-tls   True    helloworld-tls    2m

kubectl describe certificate helloworld-tls -n helloworld
# Shows the renewal time, the issuer, the challenge status
```

If `READY` is `False`, `kubectl describe` and `kubectl get challenges -A` will tell you why (DNS not resolving, ingress not reachable, rate-limited, etc.).

---

## 6. Local Kubernetes cluster options

Before deploying to a real cluster, you'll want to run Kubernetes on your laptop for development and testing. Three tools dominate the local cluster space:

### Quick comparison

| Feature | Minikube | kind | k3d |
|---|---|---|---|
| **Full name** | Mini Kubernetes | Kubernetes IN Docker | k3s in Docker |
| **Runs via** | VM / Docker / Podman | Docker containers | Docker containers |
| **Speed** | Slower startup | Fast | Fastest |
| **Resource usage** | Higher | Low | Lowest |
| **Multi-node support** | Limited | Yes | Yes |
| **Built-in addons** | Many (dashboard, ingress, etc.) | Minimal | Some |
| **Production-like** | Moderate | High | High |
| **Best for** | Beginners / local dev | CI/CD & testing | Edge / resource-constrained |

### When to pick which

**Minikube** is the friendliest first step. One command (`minikube start`) gives you a cluster with addons you can enable on demand (`minikube addons enable ingress`, `minikube addons enable metrics-server`, etc.). The dashboard and metrics-server are one toggle away. It can run in a VM (closer to "real" Kubernetes), or as a Docker container if you want it lighter. Pick this when you're learning, or when you want an environment that mirrors production-like quirks.

**kind** (Kubernetes IN Docker) runs each node as a Docker container. It's the de-facto choice for CI/CD pipelines — fast to spin up, fast to throw away, multi-node clusters in seconds, and it uses real upstream Kubernetes (not a stripped-down distribution). Pick this when you're testing manifests in GitHub Actions, doing integration tests, or want fidelity to a production cluster without spinning up cloud resources.

**k3d** wraps [k3s](https://k3s.io) — Rancher's lightweight Kubernetes distribution — inside Docker. k3s strips out optional components and replaces some heavyweight pieces with lighter alternatives (e.g., SQLite by default instead of etcd, though etcd is still an option), giving you the smallest footprint. Pick this when running on a tiny laptop, simulating edge deployments, or when you need lots of disposable clusters fast.

### Quick install + start commands

**Minikube:**
```bash
# macOS
brew install minikube
minikube start --cpus=4 --memory=8g --driver=docker
minikube addons enable ingress
minikube addons enable metrics-server
kubectl get nodes
```

**kind:**
```bash
brew install kind
# Single-node cluster
kind create cluster --name dev
# Multi-node cluster (one control plane + two workers)
cat <<EOF | kind create cluster --name dev --config=-
kind: Cluster
apiVersion: kind.x-k8s.io/v1alpha4
nodes:
  - role: control-plane
  - role: worker
  - role: worker
EOF
kubectl get nodes
```

**k3d:**
```bash
brew install k3d
k3d cluster create dev --servers 1 --agents 2
kubectl get nodes
```

### Loading local images

A common gotcha: when you build an image locally with `docker build`, the cluster can't pull it from the public registry because it doesn't exist there yet. Each tool has its own way to load local images into the cluster:

```bash
# Minikube
minikube image load myrepo/helloworld:v1

# kind
kind load docker-image myrepo/helloworld:v1 --name dev

# k3d
k3d image import myrepo/helloworld:v1 -c dev
```

Set `imagePullPolicy: IfNotPresent` (or `Never`) in your Deployment so Kubernetes uses the loaded local image instead of trying to pull from a remote registry.

---

## 7. F5 NGINX Ingress Controller — full setup

### Why this matters now

There are **two** different things people call "the NGINX ingress controller", and the distinction is important:

1. **Community `ingress-nginx`** (`kubernetes/ingress-nginx`) — historically the default. The Kubernetes community announced at KubeCon NA 2025 that this project will reach **end-of-life in March 2026**. No more updates, bug fixes, or security patches after that. The decision was driven partly by chronic understaffing and partly by critical CVEs like IngressNightmare (CVE-2025-1974).

2. **F5 NGINX Ingress Controller** (`nginxinc/kubernetes-ingress` — now `nginx/kubernetes-ingress`) — a separate, F5-maintained product. Apache-2.0 licensed, actively developed, with both an open-source edition (built on NGINX OSS) and a commercial edition (built on NGINX Plus). This is the supported replacement.

For any new project, use the F5 controller. If you have an existing community `ingress-nginx` install, plan a migration before March 2026.

### Two flavors

| | NGINX Ingress Controller (OSS) | NGINX Ingress Controller (Plus) |
|---|---|---|
| **Engine** | NGINX Open Source | NGINX Plus (commercial) |
| **License** | Apache 2.0 | F5 commercial subscription |
| **Active health checks** | Passive only | Active |
| **Dynamic upstream reconfig** | Reloads NGINX on changes | True dynamic, no reload |
| **Live activity metrics** | Basic (Prometheus exporter) | Detailed (`/api` endpoint, dashboard) |
| **Authentication** | JWT validation, basic auth | JWT + OIDC built-in |
| **WAF (App Protect)** | Not available | Available as add-on |
| **Support** | Community + F5 best-effort | Full F5 commercial support |

Start with OSS. Move to Plus when you specifically need active health checks, OIDC at the ingress layer, NGINX App Protect WAF, or F5 enterprise support.

### Configuration model — Ingress vs VirtualServer

The F5 controller supports **both** configuration approaches. Pick one (or mix them):

**1. Standard Kubernetes `Ingress`** — works exactly like you're used to. Annotations under `nginx.org/...` configure NGINX-specific behavior. Best when you want portability or are migrating from another controller.

**2. NGINX CRDs (`VirtualServer`, `VirtualServerRoute`, `Policy`, `TransportServer`)** — F5's native, type-safe resources. Cleaner than annotation soup, schema-validated, and they unlock features the stock `Ingress` resource can't express (traffic splitting, advanced canary rules, TCP/UDP load balancing, TLS passthrough). Best for production.

Recommendation: **use `VirtualServer` for new work**, fall back to standard `Ingress` only when you need cross-controller portability.

### 7.1 Install via Helm (OSS edition)

```bash
# Step 1: install the CRDs (VirtualServer, Policy, TransportServer, etc.)
kubectl apply -f https://raw.githubusercontent.com/nginx/kubernetes-ingress/v5.4.1/deploy/crds.yaml

# Step 2: install the controller from the official OCI Helm registry
helm install nic oci://ghcr.io/nginx/charts/nginx-ingress \
  --namespace nginx-ingress \
  --create-namespace \
  --set controller.ingressClass.name=nginx \
  --set controller.service.type=LoadBalancer \
  --set controller.enableCustomResources=true \
  --set controller.enableSnippets=false \
  --set controller.replicaCount=2

# Step 3: verify
kubectl get pods -n nginx-ingress
kubectl get ingressclass
kubectl get svc -n nginx-ingress
```

Pin the chart version in production (`--version X.Y.Z`). Look up the current version on the [releases page](https://github.com/nginx/kubernetes-ingress/releases) — the controller and chart versions are listed together.

### 7.2 Install via Helm (Plus / commercial edition)

You need a valid F5/NGINX subscription, your JWT, and registry credentials from MyF5.

```bash
# Create the namespace and an imagePullSecret pointing at the private registry
kubectl create namespace nginx-ingress
kubectl create secret docker-registry regcred \
  --docker-server=private-registry.nginx.com \
  --docker-username=<JWT-from-MyF5> \
  --docker-password=none \
  -n nginx-ingress

# Create the license secret (required for Plus)
kubectl create secret generic license-token \
  --from-file=license.jwt=/path/to/your/license.jwt \
  -n nginx-ingress

# Install
helm install nic oci://ghcr.io/nginx/charts/nginx-ingress \
  --namespace nginx-ingress \
  --set controller.nginxplus=true \
  --set controller.image.repository=private-registry.nginx.com/nginx-ic/nginx-plus-ingress \
  --set controller.image.tag=5.4.1 \
  --set controller.serviceAccount.imagePullSecretName=regcred \
  --set controller.mgmt.licenseTokenSecretName=license-token \
  --set controller.enableCustomResources=true \
  --set controller.replicaCount=2
```

### 7.3 Hello World using a `VirtualServer` (recommended)

Replace `06-ingress.yaml` from section 3 with this — it accomplishes the same thing but uses the F5 CRD instead of the stock `Ingress` resource:

```yaml
# 06-virtualserver.yaml
apiVersion: k8s.nginx.org/v1
kind: VirtualServer
metadata:
  name: helloworld
  namespace: helloworld
spec:
  host: hello.example.com
  tls:
    secret: helloworld-tls            # cert-manager will populate this
    redirect:
      enable: true                    # auto 301 HTTP -> HTTPS
  upstreams:
    - name: helloworld
      service: helloworld
      port: 80
      lb-method: round_robin
      max-fails: 3
      fail-timeout: 10s
      keepalive: 32
      healthCheck:                    # Plus only — remove this block on OSS
        enable: true
        path: /healthz
        interval: 10s
        fails: 3
        passes: 2
  routes:
    - path: /
      action:
        pass: helloworld
```

You still need cert-manager to issue the TLS cert. Annotate the `VirtualServer` so cert-manager picks it up:

```yaml
metadata:
  annotations:
    cert-manager.io/cluster-issuer: letsencrypt-prod
```

(Modern cert-manager supports `VirtualServer` resources directly — verify the annotation is honored on your version, or fall back to creating an explicit `Certificate` resource as shown in section 5.3.)

### 7.4 Hello World using stock `Ingress` (portability)

If you'd rather keep using the standard `Ingress` resource — e.g. so the manifests work on any controller — here's the equivalent with F5-specific annotations:

```yaml
# 06-ingress-f5.yaml
apiVersion: networking.k8s.io/v1
kind: Ingress
metadata:
  name: helloworld
  namespace: helloworld
  annotations:
    cert-manager.io/cluster-issuer: letsencrypt-prod
    nginx.org/ssl-services: "helloworld"           # NGINX-specific
    nginx.org/proxy-connect-timeout: "10s"
    nginx.org/proxy-read-timeout: "30s"
    nginx.org/proxy-send-timeout: "30s"
spec:
  ingressClassName: nginx
  tls:
    - hosts:
        - hello.example.com
      secretName: helloworld-tls
  rules:
    - host: hello.example.com
      http:
        paths:
          - path: /
            pathType: Prefix
            backend:
              service:
                name: helloworld
                port:
                  number: 80
```

Note the annotation prefix is `nginx.org/` (F5 controller), not `nginx.ingress.kubernetes.io/` (community controller). The F5 controller does support several community annotations as compatibility shims for migration, but `nginx.org/` is the native form.

### 7.5 Adding a JWT-validation policy (auth at the ingress)

One of the headline F5 features: validate JWT tokens at the ingress, so your app doesn't need to. This is what most people call "API gateway behavior."

```yaml
# Provide your IdP's JWKS as a Secret
apiVersion: v1
kind: Secret
metadata:
  name: jwks-secret
  namespace: helloworld
type: nginx.org/jwk
data:
  jwk: <base64-encoded JWKS JSON from your IdP's /.well-known/jwks.json>
---
# Create the Policy
apiVersion: k8s.nginx.org/v1
kind: Policy
metadata:
  name: jwt-auth
  namespace: helloworld
spec:
  jwt:
    realm: helloworld
    secret: jwks-secret
    token: $http_authorization        # extract from Authorization header
---
# Attach to the VirtualServer
apiVersion: k8s.nginx.org/v1
kind: VirtualServer
metadata:
  name: helloworld
  namespace: helloworld
spec:
  host: hello.example.com
  tls:
    secret: helloworld-tls
    redirect:
      enable: true
  policies:
    - name: jwt-auth                  # applied to every route
  upstreams:
    - name: helloworld
      service: helloworld
      port: 80
  routes:
    - path: /
      action:
        pass: helloworld
```

After this, requests without a valid JWT in the `Authorization: Bearer <token>` header get rejected with 401 *before* they ever reach your pods.

You can do the same thing for:
- **Rate limiting** — `kind: Policy` with `rateLimit:` block
- **mTLS** to clients — `Policy` with `ingressMTLS:`
- **mTLS** to upstream — `Policy` with `egressMTLS:`
- **OIDC** (NGINX Plus only) — `Policy` with `oidc:` for full browser-based login flows
- **WAF** (NGINX Plus + App Protect) — `Policy` with `waf:`

### 7.6 The "F5 API Gateway" pattern

When people say "F5 NGINX as an API gateway," what they typically mean is the F5 NGINX Ingress Controller (Plus edition) configured with:

- **`VirtualServer`** resources defining each API host
- **`Policy`** resources stacked on each route for: JWT/OIDC validation, rate limiting, IP allowlists, mTLS, request body size limits, WAF rules
- **NGINX App Protect** add-on for OWASP Top 10 / WAF protection
- **NGINX Plus dashboard** for live traffic metrics

There isn't a separate product called "F5 API Gateway for Kubernetes" — it's NGINX Ingress Controller (Plus) with the right `Policy` resources stacked on it. F5's BIG-IP product line is a separate hardware/virtual appliance story, and BIG-IP can be integrated with Kubernetes via the **F5 Container Ingress Services (CIS)** controller, but that's a different product for organizations that already own BIG-IP gear.

### 7.7 Verify the install end-to-end

```bash
# 1. Controller pods are healthy
kubectl get pods -n nginx-ingress

# 2. The IngressClass exists
kubectl get ingressclass nginx

# 3. The LoadBalancer Service has an external IP / hostname
kubectl get svc -n nginx-ingress

# 4. Your VirtualServer reports state Valid
kubectl get vs -n helloworld
# NAME         STATE   HOST                 IP            PORTS      AGE
# helloworld   Valid   hello.example.com    34.x.x.x      [80,443]   2m

# 5. cert-manager has minted the cert
kubectl get certificate -n helloworld

# 6. End-to-end test
curl -v https://hello.example.com/
```

If `kubectl get vs` shows state `Warning` or `Invalid`, `kubectl describe vs helloworld -n helloworld` will tell you exactly which upstream, route, or policy is misconfigured.

### 7.8 Migration cheat sheet (community → F5)

If you have existing community `ingress-nginx` annotations to migrate:

| Community annotation | F5 equivalent (Ingress annotation) | F5 native (VirtualServer field) |
|---|---|---|
| `nginx.ingress.kubernetes.io/rewrite-target` | `nginx.org/rewrites` | `action.proxy.rewritePath` |
| `nginx.ingress.kubernetes.io/ssl-redirect` | `nginx.org/redirect-to-https` | `tls.redirect.enable` |
| `nginx.ingress.kubernetes.io/proxy-body-size` | `nginx.org/client-max-body-size` | `upstreams[].client-max-body-size` |
| `nginx.ingress.kubernetes.io/proxy-read-timeout` | `nginx.org/proxy-read-timeout` | `upstreams[].read-timeout` |
| `nginx.ingress.kubernetes.io/auth-tls-secret` | (no direct annotation) | `Policy` kind with `ingressMTLS:` |
| `nginx.ingress.kubernetes.io/canary` + headers | (no direct annotation) | `routes[].matches` block |
| `nginx.ingress.kubernetes.io/limit-rps` | (no direct annotation) | `Policy` kind with `rateLimit:` |

The full migration guide lives at <https://docs.nginx.com/nginx-ingress-controller/install/migrate-ingress-nginx/>.

---

## 8. Apply order and folder structure

Recommended layout:

```
manifests/
├── 00-namespace.yaml
├── 01-serviceaccount.yaml
├── 02-configmap.yaml
├── 03-secret.yaml
├── 04-deployment.yaml
├── 05-service.yaml
├── 06-ingress.yaml
├── 07-pdb.yaml
├── 08-hpa.yaml
└── 09-networkpolicy.yaml
```

Apply with:

```bash
kubectl apply -f manifests/
```

`kubectl` is smart enough to figure out order in most cases, but file prefixes (`00-`, `01-`...) help humans, and ensure the Namespace exists before things that go in it.

**For real projects, don't just `kubectl apply` raw YAML.** Use one of:

- **Helm** — templated charts, versioned releases, easy rollback
- **Kustomize** — overlay-based, no templating (`kubectl apply -k` is built in)
- **Argo CD / Flux** — GitOps, the cluster syncs from a git repo automatically

Kustomize is the simplest starting point; Helm is the most common in industry.

---

## 9. Production checklist

Use this as a final pass for any new service:

- [ ] Dedicated `Namespace` with Pod Security labels
- [ ] Dedicated `ServiceAccount` (not `default`), with least-privilege RBAC
- [ ] `Deployment` with:
  - [ ] Pinned image tag (never `:latest`)
  - [ ] Resource requests AND limits
  - [ ] Liveness, readiness, and startup probes
  - [ ] `runAsNonRoot: true`, `readOnlyRootFilesystem: true`, dropped capabilities
  - [ ] Multiple replicas (≥ 2)
  - [ ] Topology spread or anti-affinity across nodes/zones
- [ ] `Service` (ClusterIP) + `Ingress` with TLS
- [ ] `ConfigMap` for non-sensitive config, `Secret` for secrets (managed externally)
- [ ] `PodDisruptionBudget` for any workload with ≥ 2 replicas
- [ ] `HorizontalPodAutoscaler` for variable load
- [ ] `NetworkPolicy` restricting ingress and egress
- [ ] cert-manager + `ClusterIssuer` for automated TLS
- [ ] Monitoring: metrics endpoint exposed (typically `/metrics` on a sidecar port), Prometheus scrape annotation or ServiceMonitor
- [ ] Logging: stdout/stderr only, structured JSON
- [ ] GitOps tooling (Argo CD / Flux) instead of manual `kubectl apply`

---

*This template is a starting point. Adapt it to your cluster's conventions, your team's security posture, and your compliance requirements.*
