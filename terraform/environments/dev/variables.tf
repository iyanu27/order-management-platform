# -----------------------------------------------------------------------------
# General
# -----------------------------------------------------------------------------
variable "project" {
  description = "Project name. Used as a prefix for resource names and as the ECR namespace (<project>/storefront-api)."
  type        = string
  default     = "storefront"

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{1,20}$", var.project))
    error_message = "project must be lowercase alphanumeric/hyphens, 2-21 chars, starting with a letter."
  }
}

variable "environment" {
  description = "Environment name (also the GitHub Actions environment allowed to assume the deploy role)."
  type        = string
  default     = "dev"
}

variable "region" {
  description = "AWS region."
  type        = string
  default     = "us-east-1"
}

variable "extra_tags" {
  description = "Additional default tags merged into the provider default_tags."
  type        = map(string)
  default     = {}
}

# -----------------------------------------------------------------------------
# Network
# -----------------------------------------------------------------------------
variable "vpc_cidr" {
  description = "CIDR block of the VPC."
  type        = string
  default     = "10.40.0.0/16"
}

variable "az_count" {
  description = "Number of availability zones to spread subnets over (2 or 3)."
  type        = number
  default     = 2

  validation {
    condition     = var.az_count >= 2 && var.az_count <= 3
    error_message = "az_count must be 2 or 3."
  }
}

variable "flow_logs_retention_days" {
  description = "Retention (days) for the VPC flow log CloudWatch log group."
  type        = number
  default     = 30
}

# -----------------------------------------------------------------------------
# EKS
# -----------------------------------------------------------------------------
variable "kubernetes_version" {
  description = "EKS Kubernetes minor version. Check what is currently in standard support with `aws eks describe-cluster-versions --region <region>` before applying."
  type        = string
  default     = "1.35"
}

variable "endpoint_public_access_cidrs" {
  description = <<-EOT
    CIDRs allowed to reach the PUBLIC EKS API endpoint. Empty list (default) =
    public endpoint DISABLED (private endpoint only, reachable from inside the VPC).

    NOTE: GitHub-hosted runners call the API from a large, changing set of Azure
    IP ranges. To use the deploy workflow you need EITHER
      * your workstation/runner CIDRs listed here (GitHub's published "actions"
        ranges are too many/too broad to be a sensible allow-list), OR
      * a self-hosted runner inside this VPC (set repo variable DEPLOY_RUNNER), OR
      * a deliberate, temporary decision to open the endpoint wider for a demo.
    The API is still protected by IAM authentication + EKS access entries either way.
  EOT
  type        = list(string)
  default     = []

  validation {
    condition     = alltrue([for c in var.endpoint_public_access_cidrs : can(cidrhost(c, 0))])
    error_message = "Every entry must be a valid CIDR (e.g. 203.0.113.10/32)."
  }
}

variable "cluster_log_retention_days" {
  description = "Retention (days) for the EKS control-plane CloudWatch log group."
  type        = number
  default     = 30
}

variable "cluster_admin_principal_arns" {
  description = "Extra IAM principal ARNs (users/roles) granted cluster-admin via EKS access entries. The identity running terraform apply is always granted admin."
  type        = list(string)
  default     = []
}

variable "node_instance_types" {
  description = "Instance types for the managed node group."
  type        = list(string)
  default     = ["t3.medium"]
}

variable "node_capacity_type" {
  description = "ON_DEMAND or SPOT. SPOT cuts node cost ~60-70% but nodes can be reclaimed."
  type        = string
  default     = "ON_DEMAND"

  validation {
    condition     = contains(["ON_DEMAND", "SPOT"], var.node_capacity_type)
    error_message = "node_capacity_type must be ON_DEMAND or SPOT."
  }
}

variable "node_min_size" {
  description = "Minimum nodes in the managed node group."
  type        = number
  default     = 2
}

variable "node_desired_size" {
  description = "Desired nodes in the managed node group (only honoured on creation by the EKS module)."
  type        = number
  default     = 2
}

variable "node_max_size" {
  description = "Maximum nodes in the managed node group."
  type        = number
  default     = 3
}

variable "node_disk_size_gb" {
  description = "Root EBS volume size (GiB) for worker nodes."
  type        = number
  default     = 30
}

# -----------------------------------------------------------------------------
# ECR
# -----------------------------------------------------------------------------
variable "ecr_repositories" {
  description = "Image names; each becomes an ECR repo named <project>/<name>. Must match the images the deploy workflow builds."
  type        = list(string)
  default     = ["storefront-api", "storefront-web"]
}

variable "ecr_keep_last_images" {
  description = "Lifecycle policy: keep only the most recent N images per repository."
  type        = number
  default     = 20
}

variable "ecr_force_delete" {
  description = "Allow `terraform destroy` to delete ECR repositories that still contain images. Convenient for a dev/portfolio stack; set false for anything you care about."
  type        = bool
  default     = true
}

# -----------------------------------------------------------------------------
# GitHub OIDC
# -----------------------------------------------------------------------------
variable "github_repository" {
  description = "GitHub repository (owner/name) allowed to assume the deploy role."
  type        = string
  default     = "iyanu27/order-management-platform"
}

variable "github_deploy_branch" {
  description = "Branch whose workflow runs (without a GitHub environment) may assume the deploy role."
  type        = string
  default     = "main"
}

variable "create_github_oidc_provider" {
  description = "Create the token.actions.githubusercontent.com OIDC provider. Set false if the account already has one (only one per account is allowed); it is then looked up."
  type        = bool
  default     = true
}

variable "app_namespace" {
  description = "Kubernetes namespace the deploy role may modify."
  type        = string
  default     = "shop"
}

variable "deployer_kubernetes_group" {
  description = "Kubernetes group the deploy role is mapped to. Bind it to the `edit` ClusterRole in the app namespace (see docs/eks.md) so Argo Rollouts CRDs are writable."
  type        = string
  default     = "storefront-deployers"
}
