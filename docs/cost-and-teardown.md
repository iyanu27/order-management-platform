# Cost and teardown

## Local (kind): $0

Everything in the README quick start runs on a laptop. Resource needs: about 6 GB of RAM and
4 CPUs allocated to Docker/OrbStack (kube-prometheus-stack is the largest consumer).

Teardown:

```bash
make down      # deletes the kind cluster, including the Postgres volume
```

Optional cleanup of local images:

```bash
docker image rm $(docker images 'storefront-*' -q)
```

## AWS (EKS): about $7 a day while the cluster exists

Nothing in AWS has been created by this repository yet. The Terraform in
`terraform/environments/dev` is written and validated but not applied.

| Item | Approx. cost |
|---|---|
| EKS control plane | $0.10/h ≈ $2.40/day |
| 2 × t3.medium nodes | ≈ $2.00/day |
| NAT gateway (single) | ≈ $1.08/day + data |
| Network Load Balancer (Envoy Gateway proxy) | ≈ $0.54/day + LCUs |
| KMS keys, CloudWatch logs, ECR storage | < $1/day |

The full breakdown and assumptions are in [eks.md](eks.md#cost-estimate-us-east-1-on-demand-approximate).

Teardown order matters. The NLB is created by Kubernetes, not Terraform, so delete it first
or `terraform destroy` will hang on the VPC:

```bash
kubectl delete gateway storefront -n shop         # Envoy Gateway removes the proxy Service → NLB
kubectl delete namespace shop                      # releases the EBS volume
terraform -chdir=terraform/environments/dev destroy
```

Then confirm nothing is left running:

```bash
aws eks list-clusters
aws elbv2 describe-load-balancers --query 'LoadBalancers[].LoadBalancerName'
aws ec2 describe-nat-gateways --filter Name=state,Values=available --query 'NatGateways[].NatGatewayId'
aws ec2 describe-volumes --filters Name=status,Values=available --query 'Volumes[].VolumeId'
```
