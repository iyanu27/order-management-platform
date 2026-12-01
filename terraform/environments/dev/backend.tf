# -----------------------------------------------------------------------------
# State backend
# -----------------------------------------------------------------------------
# By default this environment uses LOCAL state (terraform.tfstate in this
# directory, git-ignored via terraform/.gitignore). That is fine for a single
# person bootstrapping a throwaway dev cluster.
#
# For anything shared or long-lived, switch to the S3 backend below:
#   1. Create a versioned, encrypted S3 bucket once (outside this stack), e.g.
#        aws s3api create-bucket --bucket <your-unique-tf-state-bucket> --region us-east-1
#        aws s3api put-bucket-versioning --bucket <bucket> --versioning-configuration Status=Enabled
#        aws s3api put-bucket-encryption --bucket <bucket> \
#          --server-side-encryption-configuration '{"Rules":[{"ApplyServerSideEncryptionByDefault":{"SSEAlgorithm":"aws:kms"}}]}'
#        aws s3api put-public-access-block --bucket <bucket> \
#          --public-access-block-configuration BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true
#   2. Uncomment the block below and set the bucket name.
#   3. Run `terraform init -migrate-state`.
#
# `use_lockfile = true` uses S3-native state locking (Terraform >= 1.10), so no
# DynamoDB table is needed. On Terraform 1.9.x remove `use_lockfile` and use
# `dynamodb_table = "<lock-table>"` instead.
#
# terraform {
#   backend "s3" {
#     bucket       = "<your-unique-tf-state-bucket>"
#     key          = "storefront/dev/terraform.tfstate"
#     region       = "us-east-1"
#     encrypt      = true
#     use_lockfile = true
#   }
# }
