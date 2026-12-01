terraform {
  # Local toolchain is Terraform 1.9.x. Module majors below were chosen because
  # they support it (eks v21 needs >= 1.5.7, vpc v6 needs >= 1.0).
  required_version = ">= 1.9.0"

  required_providers {
    aws = {
      source = "hashicorp/aws"
      # terraform-aws-modules/eks v21.30.x requires aws >= 6.59.
      version = "~> 6.59"
    }
    tls = {
      source  = "hashicorp/tls"
      version = "~> 4.0"
    }
    time = {
      source  = "hashicorp/time"
      version = "~> 0.9"
    }
  }
}
