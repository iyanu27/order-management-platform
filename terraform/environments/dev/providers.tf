provider "aws" {
  region = var.region

  # Applied to every taggable resource created through this provider,
  # including the ones created inside the community modules.
  default_tags {
    tags = merge(
      {
        Project     = var.project
        Environment = var.environment
        ManagedBy   = "terraform"
        Repository  = var.github_repository
      },
      var.extra_tags,
    )
  }
}
