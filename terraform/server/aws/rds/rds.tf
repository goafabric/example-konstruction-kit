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

# Consumed by ../ecs/person.tf through terraform_remote_state.
output "db_host" {
  description = "Hostname advertised by the RDS instance"
  value       = aws_db_instance.my_postgres.address
}

output "db_port" {
  description = "Port to connect to (floci's proxy port, not the postgres port)"
  value       = aws_db_instance.my_postgres.port
}

output "db_name" {
  description = "Initial database name"
  value       = aws_db_instance.my_postgres.db_name
}

output "db_username" {
  description = "Master user"
  value       = aws_db_instance.my_postgres.username
}

output "db_password" {
  description = "Master password (local test password from rds.tf)"
  value       = local.db_password
}


# aws rds describe-db-instances --query 'DBInstances[].{name:DBInstanceIdentifier,port:Endpoint.Port,status:DBInstanceStatus}' --output table