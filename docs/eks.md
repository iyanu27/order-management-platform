# Running the storefront on Amazon EKS

> **Status: not applied yet.** The Terraform in `terraform/environments/dev` has
> been checked with `terraform validate` and Checkov only. It has never been
> run with `terraform plan` or `apply` against a real AWS account. Read the
> cost section before you apply it.

The platform runs on kind locally first. This guide covers running the same
workloads (namespace `shop`, Argo Rollout `storefront-api`, Deployment
`storefront-web`) on EKS, with a GitHub Actions canary deploy that uses
**GitHub OIDC**. There are no stored AWS keys.

## What Terraform creates

| Area | Resources |
|---|---|
| Network | VPC `10.40.0.0/16` across 2 AZs (or 3): private `/20` subnets for nodes and public `/24` subnets for load balancers. One shared NAT gateway. ELB discovery tags on the subnets. VPC flow logs go to a KMS-encrypted log group. The default security group has no rules. |
| EKS | Cluster `storefront-dev` (Kubernetes `1.35` by default) with access entries only (`authentication_mode = API`). Kubernetes Secrets are encrypted with a KMS key. All 5 control-plane log types are on. The private endpoint is always on. The public endpoint is on **only** when `endpoint_public_access_cidrs` is set. |
| Nodes | One managed node group of AL2023 `t3.medium` nodes (min 2 / desired 2 / max 3) in private subnets. Root disks are encrypted gp3. IMDSv2 is required. |
| Add-ons | `vpc-cni`, `kube-proxy`, `coredns`, `eks-pod-identity-agent`, and `aws-ebs-csi-driver` (through Pod Identity). The EBS CSI add-on also creates a default **gp3** StorageClass (`ebs-csi-default-sc`), so the Postgres PVC binds without extra setup. |
| ECR | `storefront/storefront-api` and `storefront/storefront-web`. Tags are immutable, images are scanned on push, and images are encrypted with a KMS key. The lifecycle policy keeps the last 20 images and expires untagged images after 7 days. |
| CI identity | The GitHub OIDC provider and the role `storefront-dev-github-deploy`. The role can push and pull only those two ECR repos and call `eks:DescribeCluster`. Inside the cluster, its access entry is limited to namespace `shop`. |

Module versions: `terraform-aws-modules/vpc/aws` **6.9.0** and
`terraform-aws-modules/eks/aws` **21.30.2**. These need AWS provider `~> 6.59`
and Terraform `>= 1.9.0`.

## Prerequisites

- An AWS account and credentials that can create VPC, EKS, IAM, KMS, ECR and
  CloudWatch resources (for example an admin SSO profile).
- Terraform >= 1.9, AWS CLI v2, kubectl, helm, and the
  [kubectl-argo-rollouts](https://argo-rollouts.readthedocs.io/en/stable/installation/#kubectl-plugin-installation)
  plugin.
- Check which Kubernetes versions are currently supported, and set
  `kubernetes_version` to one of them if needed:
  ```bash
  aws eks describe-cluster-versions --region us-east-1 \
    --query 'clusterVersions[?versionStatus==`STANDARD_SUPPORT`].clusterVersion'
  ```

## 1. (Optional) Remote state

State is **local** by default. `terraform.tfstate` is git-ignored by
`terraform/.gitignore`. To store state in S3 instead, follow the comments in
`terraform/environments/dev/backend.tf`: create the bucket, uncomment the
block, then run `terraform init -migrate-state`.

## 2. Configure variables

```bash
cd terraform/environments/dev
cp terraform.tfvars.example terraform.tfvars
# Allow your own IP to reach the API server (needed for kubectl from a laptop):
echo "endpoint_public_access_cidrs = [\"$(curl -s https://checkip.amazonaws.com)/32\"]"
```

**API endpoint access.** By default, `endpoint_public_access_cidrs = []`, which
turns the public endpoint off. To run kubectl, `install-addons.sh` or the
GitHub workflow, the client must be either:

1. inside the VPC (VPN, bastion, SSM, or a **self-hosted runner**; set the
   repo variable `DEPLOY_RUNNER` to its label), or
2. calling from an IP listed in `endpoint_public_access_cidrs`.

GitHub-hosted runners use a large and changing set of Azure IP ranges. Listing
all of them is not practical. For GitHub-hosted runners, the choices are a
self-hosted runner in the VPC, or a deliberate and temporary decision to
widen the CIDR list during a demo. IAM authentication and access entries still
protect the API in that case.

## 3. Create the infrastructure

```bash
terraform init
terraform plan -out tfplan
terraform apply tfplan          # roughly 15-20 minutes
terraform output
```

## 4. Connect kubectl

```bash
$(terraform output -raw kubeconfig_command)
kubectl get nodes
kubectl get storageclass        # ebs-csi-default-sc should be marked (default)
```

The identity that ran `terraform apply` is cluster admin. To add other admins
(SSO roles and so on), list them in `cluster_admin_principal_arns`.

## 5. Install the platform add-ons

```bash
cd ../../..                     # repo root
TARGET=eks ./scripts/install-addons.sh
```

This installs kube-prometheus-stack, Envoy Gateway and Argo Rollouts (with the
Gateway API traffic-router plugin). With `TARGET=eks`, the GatewayClass uses
`k8s/platform/gateway-eks.yaml`, whose EnvoyProxy asks for an internet-facing NLB
(`service.beta.kubernetes.io/aws-load-balancer-type: nlb`) for the proxy Service. The public subnets
already carry the `kubernetes.io/role/elb` tag that load balancer placement
needs.

## 6. CI role edit rights in `shop` (Argo Rollouts CRDs)

The GitHub deploy role has an EKS access entry with **AmazonEKSEditPolicy,
scoped to namespace `shop`**. EKS access policies do not cover CRDs, so the
role is also mapped to the Kubernetes group `storefront-deployers`. The EKS
overlay includes `k8s/overlays/eks/deployer-rolebinding.yaml`, which binds that
group to the built-in `edit` ClusterRole. Argo Rollouts aggregates its
`rollouts` and `analysisruns` permissions into `edit` through
`argo-rollouts-aggregate-to-edit`. No extra step is needed; it's applied in step 7.

## 7. Deploy the app once (as a cluster admin)

Set the ECR registry in the overlay, create the database secret, then apply:

```bash
REGISTRY=$(terraform -chdir=terraform/environments/dev output -raw ecr_registry 2>/dev/null \
  || echo "<account>.dkr.ecr.<region>.amazonaws.com")
(cd k8s/overlays/eks && kustomize edit set image \
  storefront-api=$REGISTRY/storefront/storefront-api:v1.0.0 \
  storefront-web=$REGISTRY/storefront/storefront-web:v1.0.0)

kubectl apply -f k8s/base/namespace.yaml
PW=$(openssl rand -hex 24)
kubectl create secret generic storefront-db -n shop \
  --from-literal=POSTGRES_DB=storefront --from-literal=POSTGRES_USER=storefront \
  --from-literal=POSTGRES_PASSWORD="$PW" \
  --from-literal=DATABASE_URL="postgresql://storefront:${PW}@postgres:5432/storefront?schema=public"

kubectl apply -k k8s/overlays/eks
kubectl argo rollouts get rollout storefront-api -n shop
```

The v1.0.0 images must already be in ECR: run the deploy workflow once with
`version: v1.0.0`, or push them by hand. The first apply has to be done by an admin,
because the overlay contains a Namespace, a ServiceMonitor, a PrometheusRule and
Gateway API objects (Gateway, HTTPRoutes), which the namespace-scoped CI role can't
create. During releases the CI role only patches the Rollout. The Argo Rollouts
controller, not CI, updates the HTTPRoute weights, using its own RBAC
(`providerRBAC.providers.gatewayAPI`, on by default in the chart).

The first revision of a Rollout goes straight to 100%, with no canary. Every
later image or env change runs the canary steps and the Prometheus analysis.

## 8. Configure GitHub

1. **Settings → Environments → New environment `dev`.** Add protection: required
   reviewers, and/or deployment branches limited to `main`. The IAM trust policy
   accepts `repo:iyanu27/order-management-platform:environment:dev` and
   `...:ref:refs/heads/main`, so this environment protection is what controls
   who can deploy.
2. **Settings → Secrets and variables → Actions → Variables.** Copy the values
   from `terraform output github_repo_variables`:

   | Variable | Example |
   |---|---|
   | `AWS_DEPLOY_ROLE_ARN` | `arn:aws:iam::123456789012:role/storefront-dev-github-deploy` |
   | `AWS_REGION` | `us-east-1` |
   | `EKS_CLUSTER_NAME` | `storefront-dev` |
   | `ECR_NAMESPACE` (optional) | `storefront` |
   | `DEPLOY_RUNNER` (optional) | self-hosted runner label; defaults to `ubuntu-latest` |

## 9. Run the canary deploy

**Actions → deploy-eks → Run workflow** takes these inputs:

- `version`, for example `v2.0.0`. This becomes the image tag and `APP_VERSION`.
- `fail_mode`: `none`, `error`, `partial` or `slow`. This sets `FAIL_MODE` on the API.
- `apply_manifests` (optional). When set, the workflow runs
  `kustomize edit set image` on `k8s/overlays/eks` and applies the overlay
  first. The CI role is limited to namespace `shop`, so the overlay must not
  contain cluster-scoped objects (Namespace, CRDs, ClusterRoles).

The workflow runs these steps:

1. Assume the role through OIDC and log in to ECR.
2. Build both images and scan each with Trivy (HIGH/CRITICAL, unfixed
   vulnerabilities ignored). The job fails on findings, and nothing is pushed
   unless both scans pass.
3. Push both images. ECR tags are immutable, so if the tag already exists the
   build is skipped. This lets you re-deploy the same version with a different
   `fail_mode`.
4. Patch the Rollout's `api` container image plus `APP_VERSION` and
   `FAIL_MODE` in **one** JSON patch, so there is one new revision and one canary.
5. Run `kubectl set image` on `storefront-web` and wait for it.
6. Run `kubectl argo rollouts status --timeout 15m`. **Healthy** means the job
   passes. **Degraded** (analysis failed, so the rollout was aborted and
   rolled back) means the job fails.
7. Always print `kubectl argo rollouts get rollout` and the latest AnalysisRun.

Locally:

```bash
kubectl argo rollouts get rollout storefront-api -n shop --watch
kubectl get analysisruns -n shop
```

## Cost estimate (us-east-1, on-demand, approximate)

| Item | Unit price | Per day | Per month (730 h) |
|---|---|---|---|
| EKS control plane | $0.10/h | $2.40 | ~$73 |
| NAT gateway (1) | $0.045/h + $0.045/GB processed | $1.08 + data | ~$33 + data |
| 2 × t3.medium nodes | $0.0416/h each | $2.00 | ~$61 (SPOT: ~$20) |
| Node EBS (2 × 30 GiB gp3) + Postgres PVC | $0.08/GB-month | ~$0.18 | ~$5.50 |
| NLB (Envoy Gateway proxy) | $0.0225/h + LCU | ~$0.55 | ~$16 + LCU |
| Public IPv4 (NAT EIP + NLB, ~3) | $0.005/h each | ~$0.36 | ~$11 |
| KMS keys (EKS secrets, logs, ECR) | $1/key-month + requests | ~$0.10 | ~$3 |
| CloudWatch Logs (control plane + flow logs) | $0.50/GB ingested + storage | ~$0.20–0.70 | ~$5–20 |
| ECR storage | $0.10/GB-month | ~$0 | <$1 |
| **Total** | | **≈ $7–7.50/day** | **≈ $210–230/month** |

That works out to about **$0.30 per hour** while the cluster exists. To save
money: use SPOT nodes, use `node_desired_size = 1` for demos, turn off the
noisier control-plane log types, and **destroy the stack when you are not
using it**. Re-creating it takes about 20 minutes.

## Teardown

Delete the cloud resources that Kubernetes created **before** you run
`terraform destroy`. If you skip this, the NLB, its security groups and the
EBS volumes stay behind and block VPC deletion.

```bash
# 1. Remove the app and anything that created AWS resources
kubectl delete -k k8s/overlays/eks --ignore-not-found      # PVC -> EBS volume
kubectl delete gateway --all -A                             # Envoy Gateway deletes the proxy Service → NLB
kubectl get svc -A --field-selector spec.type=LoadBalancer  # should be empty
helm uninstall eg -n envoy-gateway-system
# Wait until the load balancer is gone:
aws elbv2 describe-load-balancers --query 'LoadBalancers[].LoadBalancerName'

# 2. ECR repos: ecr_force_delete=true (the default) lets destroy delete repos that still hold images.
#    If you set it to false, empty the repos first:
#    aws ecr batch-delete-image --repository-name storefront/storefront-api \
#      --image-ids "$(aws ecr list-images --repository-name storefront/storefront-api --query 'imageIds[*]' --output json)"

# 3. Destroy
cd terraform/environments/dev
terraform destroy
```

KMS keys go into a 7-day pending-deletion window. If `create_github_oidc_provider`
was `true`, the GitHub OIDC provider is removed too. Leave it `false` if other
stacks in the account use the provider.
