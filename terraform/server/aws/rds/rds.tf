locals {
  db_username   = "postgres"
  db_password   = "postgres"
}

terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
    postgresql = {
      source  = "cyrilgdn/postgresql"
      version = "~> 1.25"
    }
  }
}


resource "aws_db_instance" "my_postgres" {
  identifier        = "my-postgres"
  engine            = "postgres"
  engine_version    = "16"
  instance_class    = "db.t4g.medium"
  allocated_storage = 20
  

  db_name  = "testdb"
  username = local.db_username
  password = local.db_password

  publicly_accessible    = true
  skip_final_snapshot    = true
  deletion_protection    = false
  apply_immediately = true

  vpc_security_group_ids = [aws_security_group.postgres.id]
}

resource "aws_security_group" "postgres" {
  name = "my-postgres-sg"

  ingress {
    from_port   = 5432
    to_port     = 5432
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }
}


# aws rds describe-db-instances --query 'DBInstances[].{name:DBInstanceIdentifier,port:Endpoint.Port,status:DBInstanceStatus}' --output table