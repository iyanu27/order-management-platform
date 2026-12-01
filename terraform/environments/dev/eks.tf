# -----------------------------------------------------------------------------
# EKS cluster (terraform-aws-modules/eks v21 input names: name,
# kubernetes_version, endpoint_public_access, addons, ...)
# -----------------------------------------------------------------------------

locals {
  # Public endpoint is only enabled when at least one CIDR is allow-listed.
  endpoint_public_access = length(var.endpoint_public_access_cidrs) > 0

  admin_access_entries = {
    for idx, arn in var.cluster_admin_principal_arns : "admin-${idx}" => {
      principal_arn = arn
      policy_associations = {
        admin = {
          policy_arn   = "arn:${local.partition}:eks::aws:cluster-access-policy/AmazonEKSClusterAdminPolicy"
          access_scope = { type = "cluster" }
        }
      }
    }
  }

  # GitHub Actions deploy role: namespace-scoped write access to `shop`.
  #
  # AmazonEKSEditPolicy (namespace-scoped) covers built-in resources
  # (Deployments, Services, ConfigMaps, ...) but EKS access policies do NOT
  # include CRDs. Argo Rollouts objects (rollouts, analysisruns,
  # analysistemplates, experiments in argoproj.io) need edit-level RBAC in
  # `shop` too, so the role is also mapped to the Kubernetes group
  # var.deployer_kubernetes_group. A RoleBinding in `shop` must bind that group
  # to the `edit` ClusterRole - argo-rollouts' install manifests ship
  # `argo-rollouts-aggregate-to-edit`, which aggregates the Rollout CRD verbs
  # into `edit`. See docs/eks.md for the manifest.
  deploy_access_entry = {
    github-deploy = {
      principal_arn     = aws_iam_role.github_deploy.arn
      kubernetes_groups = [var.deployer_kubernetes_group]
      policy_associations = {
        shop-edit = {
          policy_arn = "arn:${local.partition}:eks::aws:cluster-access-policy/AmazonEKSEditPolicy"
          access_scope = {
            type       = "namespace"
            namespaces = [var.app_namespace]
          }
        }
      }
    }
  }
}

module "eks" {
  # checkov:skip=CKV_TF_1:Registry module pinned to an exact version; provider checksums are pinned in .terraform.lock.hcl.
  # checkov:skip=CKV_AWS_58:False positive - encryption_config (secrets) is set below; Checkov cannot resolve the module's dynamic block.
  # checkov:skip=CKV_AWS_38:False positive - public endpoint is disabled unless endpoint_public_access_cidrs is set, and that variable defaults to [] (no 0.0.0.0/0).
  # checkov:skip=CKV_AWS_338:Dev cluster - control-plane logs kept var.cluster_log_retention_days (30) to limit CloudWatch cost; raise for prod.
  # checkov:skip=CKV2_AWS_5:False positive - module-created security groups are attached to the cluster/node ENIs or not created at all.

  source  = "terraform-aws-modules/eks/aws"
  version = "21.30.2"

  name               = local.cluster_name
  kubernetes_version = var.kubernetes_version

  vpc_id                   = module.vpc.vpc_id
  subnet_ids               = module.vpc.private_subnets
  control_plane_subnet_ids = module.vpc.private_subnets

  # API endpoint: private always on; public only for allow-listed CIDRs.
  # GitHub-hosted runners need either their CIDRs allow-listed here or a
  # self-hosted runner in this VPC - see var.endpoint_public_access_cidrs.
  endpoint_private_access      = true
  endpoint_public_access       = local.endpoint_public_access
  endpoint_public_access_cidrs = var.endpoint_public_access_cidrs

  # Access entries only (no aws-auth ConfigMap).
  authentication_mode                      = "API"
  enable_cluster_creator_admin_permissions = true
  access_entries                           = merge(local.admin_access_entries, local.deploy_access_entry)

  # Envelope-encrypt Kubernetes Secrets with a module-managed KMS key.
  create_kms_key          = true
  enable_kms_key_rotation = true
  encryption_config = {
    resources = ["secrets"]
  }

  # Control-plane logging -> KMS-encrypted CloudWatch log group.
  enabled_log_types                      = ["api", "audit", "authenticator", "controllerManager", "scheduler"]
  cloudwatch_log_group_retention_in_days = var.cluster_log_retention_days
  cloudwatch_log_group_kms_key_id        = aws_kms_key.logs.arn

  addons = {
    vpc-cni = {
      before_compute = true
    }
    eks-pod-identity-agent = {
      before_compute = true
    }
    kube-proxy = {}
    coredns    = {}

    # EBS CSI driver so Postgres PVCs can be provisioned. Uses EKS Pod Identity
    # (no OIDC/IRSA trust policy to maintain). `defaultStorageClass` makes the
    # add-on create a gp3 StorageClass `ebs-csi-default-sc` annotated
    # as the cluster default (EKS >= 1.30 no longer marks gp2 as default).
    aws-ebs-csi-driver = {
      pod_identity_association = [{
        role_arn        = aws_iam_role.ebs_csi.arn
        service_account = "ebs-csi-controller-sa"
      }]
      configuration_values = jsonencode({
        defaultStorageClass = {
          enabled = true
        }
      })
    }
  }

  eks_managed_node_groups = {
    default = {
      ami_type       = "AL2023_x86_64_STANDARD"
      instance_types = var.node_instance_types
      capacity_type  = var.node_capacity_type

      min_size     = var.node_min_size
      max_size     = var.node_max_size
      desired_size = var.node_desired_size

      subnet_ids = module.vpc.private_subnets

      # Encrypted gp3 root volume (module defaults already enforce IMDSv2
      # with hop limit 1, so pods cannot reach node instance credentials).
      block_device_mappings = {
        xvda = {
          device_name = "/dev/xvda"
          ebs = {
            volume_size           = var.node_disk_size_gb
            volume_type           = "gp3"
            encrypted             = true
            delete_on_termination = true
          }
        }
      }

      labels = {
        workload = "general"
      }
    }
  }
}

# -----------------------------------------------------------------------------
# EBS CSI driver IAM role (EKS Pod Identity)
# -----------------------------------------------------------------------------
data "aws_iam_policy_document" "ebs_csi_assume" {
  statement {
    actions = ["sts:AssumeRole", "sts:TagSession"]

    principals {
      type        = "Service"
      identifiers = ["pods.eks.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [local.account_id]
    }
  }
}

resource "aws_iam_role" "ebs_csi" {
  name               = "${local.name}-ebs-csi"
  description        = "EBS CSI driver controller (EKS Pod Identity) for ${local.cluster_name}"
  assume_role_policy = data.aws_iam_policy_document.ebs_csi_assume.json
}

resource "aws_iam_role_policy_attachment" "ebs_csi" {
  role       = aws_iam_role.ebs_csi.name
  policy_arn = "arn:${local.partition}:iam::aws:policy/service-role/AmazonEBSCSIDriverPolicy"
}
