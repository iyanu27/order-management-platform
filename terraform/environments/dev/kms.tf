# -----------------------------------------------------------------------------
# Customer-managed KMS keys
# -----------------------------------------------------------------------------
# * logs: CloudWatch log groups (EKS control-plane logs, VPC flow logs)
# * ecr:  ECR repository encryption
# The EKS module creates its own key for Kubernetes Secrets envelope encryption.

data "aws_iam_policy_document" "logs_kms" {
  # checkov:skip=CKV_AWS_109:Standard KMS key policy - the account root statement delegates key management to IAM; "*" means "this key".
  # checkov:skip=CKV_AWS_111:Standard KMS key policy - "*" resource in a key policy refers only to this key.
  # checkov:skip=CKV_AWS_356:Standard KMS key policy - "*" resource in a key policy refers only to this key.
  statement {
    sid       = "EnableIAMUserPermissions"
    actions   = ["kms:*"]
    resources = ["*"]

    principals {
      type        = "AWS"
      identifiers = ["arn:${local.partition}:iam::${local.account_id}:root"]
    }
  }

  statement {
    sid = "AllowCloudWatchLogs"
    actions = [
      "kms:Encrypt*",
      "kms:Decrypt*",
      "kms:ReEncrypt*",
      "kms:GenerateDataKey*",
      "kms:Describe*",
    ]
    resources = ["*"]

    principals {
      type        = "Service"
      identifiers = ["logs.${var.region}.amazonaws.com"]
    }

    condition {
      test     = "ArnLike"
      variable = "kms:EncryptionContext:aws:logs:arn"
      values   = ["arn:${local.partition}:logs:${var.region}:${local.account_id}:log-group:*"]
    }
  }
}

resource "aws_kms_key" "logs" {
  description             = "${local.name} CloudWatch Logs encryption"
  deletion_window_in_days = 7
  enable_key_rotation     = true
  policy                  = data.aws_iam_policy_document.logs_kms.json
}

resource "aws_kms_alias" "logs" {
  name          = "alias/${local.name}-logs"
  target_key_id = aws_kms_key.logs.key_id
}

data "aws_iam_policy_document" "ecr_kms" {
  # checkov:skip=CKV_AWS_109:Standard KMS key policy - the account root statement delegates key management to IAM; "*" means "this key".
  # checkov:skip=CKV_AWS_111:Standard KMS key policy - "*" resource in a key policy refers only to this key.
  # checkov:skip=CKV_AWS_356:Standard KMS key policy - "*" resource in a key policy refers only to this key.
  statement {
    sid       = "EnableIAMUserPermissions"
    actions   = ["kms:*"]
    resources = ["*"]

    principals {
      type        = "AWS"
      identifiers = ["arn:${local.partition}:iam::${local.account_id}:root"]
    }
  }
}

# ECR uses KMS grants created at repository creation time, so pushers (GitHub
# role) and pullers (node role) do not need explicit kms:* permissions.
resource "aws_kms_key" "ecr" {
  description             = "${local.name} ECR image encryption"
  deletion_window_in_days = 7
  enable_key_rotation     = true
  policy                  = data.aws_iam_policy_document.ecr_kms.json
}

resource "aws_kms_alias" "ecr" {
  name          = "alias/${local.name}-ecr"
  target_key_id = aws_kms_key.ecr.key_id
}
