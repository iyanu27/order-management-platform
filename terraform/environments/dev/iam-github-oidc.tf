# -----------------------------------------------------------------------------
# GitHub Actions -> AWS via OIDC (no long-lived access keys)
# -----------------------------------------------------------------------------
# The deploy workflow (.github/workflows/deploy-eks.yml) runs with
# `environment: dev`, which makes GitHub issue tokens with
#   sub = repo:<owner>/<repo>:environment:dev
# Jobs WITHOUT an environment get
#   sub = repo:<owner>/<repo>:ref:refs/heads/main
# Both are allowed; nothing else (forks, other branches, PRs, tags) is.
# Protect the `dev` environment in GitHub (required reviewers and/or
# "Selected branches: main") so the environment subject is not a bypass.

locals {
  github_oidc_url = "https://token.actions.githubusercontent.com"

  github_oidc_subjects = [
    "repo:${var.github_repository}:ref:refs/heads/${var.github_deploy_branch}",
    "repo:${var.github_repository}:environment:${var.environment}",
  ]

  github_oidc_provider_arn = var.create_github_oidc_provider ? aws_iam_openid_connect_provider.github[0].arn : data.aws_iam_openid_connect_provider.github[0].arn
}

resource "aws_iam_openid_connect_provider" "github" {
  count = var.create_github_oidc_provider ? 1 : 0

  url            = local.github_oidc_url
  client_id_list = ["sts.amazonaws.com"]
  # thumbprint_list is optional on recent AWS providers: IAM validates GitHub's
  # certificate against its own trusted CA library.
}

data "aws_iam_openid_connect_provider" "github" {
  count = var.create_github_oidc_provider ? 0 : 1
  url   = local.github_oidc_url
}

data "aws_iam_policy_document" "github_deploy_assume" {
  statement {
    sid     = "GitHubActionsOIDC"
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [local.github_oidc_provider_arn]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }

    # Exact match (StringEquals, not StringLike) on the allowed subjects.
    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:sub"
      values   = local.github_oidc_subjects
    }
  }
}

resource "aws_iam_role" "github_deploy" {
  name                 = "${local.name}-github-deploy"
  description          = "Assumed by GitHub Actions (${var.github_repository}) to push images to ECR and deploy to ${local.cluster_name}"
  assume_role_policy   = data.aws_iam_policy_document.github_deploy_assume.json
  max_session_duration = 3600
}

data "aws_iam_policy_document" "github_deploy" {
  # ecr:GetAuthorizationToken does not support resource-level permissions.
  # checkov:skip=CKV_AWS_356:ecr:GetAuthorizationToken only supports Resource "*".
  # checkov:skip=CKV_AWS_111:ecr:GetAuthorizationToken only supports Resource "*".
  statement {
    sid       = "EcrLogin"
    actions   = ["ecr:GetAuthorizationToken"]
    resources = ["*"]
  }

  statement {
    sid = "EcrPushPull"
    actions = [
      "ecr:BatchCheckLayerAvailability",
      "ecr:BatchGetImage",
      "ecr:CompleteLayerUpload",
      "ecr:DescribeImages",
      "ecr:DescribeRepositories",
      "ecr:GetDownloadUrlForLayer",
      "ecr:InitiateLayerUpload",
      "ecr:PutImage",
      "ecr:UploadLayerPart",
    ]
    resources = [for r in aws_ecr_repository.this : r.arn]
  }

  # Needed by `aws eks update-kubeconfig`. Kubernetes-level permissions come
  # from the EKS access entry defined in eks.tf (namespace `shop` only).
  statement {
    sid       = "EksDescribe"
    actions   = ["eks:DescribeCluster"]
    resources = [module.eks.cluster_arn]
  }
}

resource "aws_iam_role_policy" "github_deploy" {
  name   = "deploy"
  role   = aws_iam_role.github_deploy.id
  policy = data.aws_iam_policy_document.github_deploy.json
}
