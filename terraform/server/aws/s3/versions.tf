# Provider version pin for this stack. The aws provider *configuration* (floci
# endpoints etc.) is shared through the symlinked provider.tf - see ../provider.tf
terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
}
