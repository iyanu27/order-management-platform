# -----------------------------------------------------------------------------
# VPC: public + private subnets across var.az_count AZs, one NAT gateway.
# -----------------------------------------------------------------------------
# Nodes run in private subnets and reach the internet (ECR, Docker Hub, etc.)
# through a SINGLE NAT gateway to keep cost down. That NAT is an AZ-level
# single point of failure - acceptable for dev, use one NAT per AZ in prod.

module "vpc" {
  # checkov:skip=CKV_TF_1:Registry module pinned to an exact version; provider checksums are pinned in .terraform.lock.hcl.
  # checkov:skip=CKV_AWS_338:Dev VPC - flow logs kept var.flow_logs_retention_days (30) to limit CloudWatch cost; raise for prod.
  # checkov:skip=CKV2_AWS_12:False positive - manage_default_security_group=true with empty ingress/egress strips all default SG rules.

  source  = "terraform-aws-modules/vpc/aws"
  version = "6.9.0"

  name = local.name
  cidr = var.vpc_cidr
  azs  = local.azs

  # /20 private subnets (4096 IPs each - the VPC CNI hands every pod a VPC IP),
  # /24 public subnets (load balancers + NAT only).
  private_subnets = [for i, _ in local.azs : cidrsubnet(var.vpc_cidr, 4, i)]
  public_subnets  = [for i, _ in local.azs : cidrsubnet(var.vpc_cidr, 8, 48 + i)]

  enable_nat_gateway     = true
  single_nat_gateway     = true
  one_nat_gateway_per_az = false

  enable_dns_hostnames = true
  enable_dns_support   = true

  # Nothing in the public subnets needs an auto-assigned public IP
  # (NLB/NAT get their own EIPs).
  map_public_ip_on_launch = false

  # Lock down the default security group (no rules).
  manage_default_security_group  = true
  default_security_group_ingress = []
  default_security_group_egress  = []

  # VPC flow logs -> KMS-encrypted CloudWatch log group.
  enable_flow_log                                 = true
  create_flow_log_cloudwatch_log_group            = true
  create_flow_log_cloudwatch_iam_role             = true
  flow_log_max_aggregation_interval               = 60
  flow_log_cloudwatch_log_group_retention_in_days = var.flow_logs_retention_days
  flow_log_cloudwatch_log_group_kms_key_id        = aws_kms_key.logs.arn

  # Subnet discovery tags for the AWS cloud provider / AWS Load Balancer
  # Controller: internet-facing LBs (Envoy Gateway proxy NLB) go in public subnets,
  # internal LBs in private subnets.
  public_subnet_tags = {
    "kubernetes.io/role/elb"                      = "1"
    "kubernetes.io/cluster/${local.cluster_name}" = "shared"
  }

  private_subnet_tags = {
    "kubernetes.io/role/internal-elb"             = "1"
    "kubernetes.io/cluster/${local.cluster_name}" = "shared"
  }
}
