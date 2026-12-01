output "region" {
  description = "AWS region (set as GitHub repo variable AWS_REGION)."
  value       = var.region
}

output "cluster_name" {
  description = "EKS cluster name (set as GitHub repo variable EKS_CLUSTER_NAME)."
  value       = module.eks.cluster_name
}

output "cluster_endpoint" {
  description = "EKS API server endpoint."
  value       = module.eks.cluster_endpoint
}

output "cluster_endpoint_public_access" {
  description = "Whether the public API endpoint is enabled (true only when endpoint_public_access_cidrs is non-empty)."
  value       = local.endpoint_public_access
}

output "kubeconfig_command" {
  description = "Command to add this cluster to your kubeconfig."
  value       = "aws eks update-kubeconfig --region ${var.region} --name ${module.eks.cluster_name}"
}

output "vpc_id" {
  description = "VPC ID."
  value       = module.vpc.vpc_id
}

output "ecr_registry" {
  description = "ECR registry host."
  value       = "${local.account_id}.dkr.ecr.${var.region}.amazonaws.com"
}

output "ecr_repository_urls" {
  description = "ECR repository URLs keyed by image name (storefront-api, storefront-web)."
  value       = { for k, r in aws_ecr_repository.this : k => r.repository_url }
}

output "github_deploy_role_arn" {
  description = "IAM role for GitHub Actions OIDC (set as GitHub repo variable AWS_DEPLOY_ROLE_ARN)."
  value       = aws_iam_role.github_deploy.arn
}

output "github_repo_variables" {
  description = "Values to paste into GitHub > Settings > Secrets and variables > Actions > Variables."
  value = {
    AWS_DEPLOY_ROLE_ARN = aws_iam_role.github_deploy.arn
    AWS_REGION          = var.region
    EKS_CLUSTER_NAME    = module.eks.cluster_name
    ECR_NAMESPACE       = var.project
  }
}
