locals {
  name         = "${var.project}-${var.environment}"
  cluster_name = local.name

  azs = slice(data.aws_availability_zones.available.names, 0, var.az_count)

  account_id = data.aws_caller_identity.current.account_id
  partition  = data.aws_partition.current.partition
}

data "aws_caller_identity" "current" {}

data "aws_partition" "current" {}

data "aws_availability_zones" "available" {
  # checkov:skip=CKV_AWS_394:Only the first var.az_count AZs (sorted) are used via slice(), so newly added AZs do not change the selection.

  state = "available"

  # Exclude Local/Wavelength zones.
  filter {
    name   = "opt-in-status"
    values = ["opt-in-not-required"]
  }
}
