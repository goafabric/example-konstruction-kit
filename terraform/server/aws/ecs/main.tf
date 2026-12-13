terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
}

# Local floci instance on http://localhost:4566 - see ../AGENTS.md
#
# Only the services this stack touches are pointed at floci. A service that is
# missing here falls back to the real AWS endpoint, so add one row per service
# the resources below need.
provider "aws" {
  access_key                  = "test"
  secret_key                  = "test"
  region                      = local.aws_region
  skip_credentials_validation = true
  skip_metadata_api_check     = true
  skip_requesting_account_id  = true

  endpoints {
    cloudwatch = "http://localhost:4566"
    ec2        = "http://localhost:4566"
    ecr        = "http://localhost:4566"
    ecs        = "http://localhost:4566"
    iam        = "http://localhost:4566"
    logs       = "http://localhost:4566"
    sts        = "http://localhost:4566"
  }
}

locals {
  cluster_name = "construction-kit"
  aws_region   = "eu-central-1"

  # floci starts task containers on the Docker host, so from inside a task the
  # host itself - and with it the ports published for the other services and
  # the RDS proxy - is reachable through host.docker.internal.
  docker_host = "host.docker.internal"
}

resource "aws_ecs_cluster" "main" {
  name = local.cluster_name

  setting {
    name  = "containerInsights"
    value = "enabled"
  }
}
