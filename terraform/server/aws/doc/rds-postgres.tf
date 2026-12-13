locals {
  db_identifier = "construction-kit-db"
  db_name       = "app"
  db_username   = "admin"
  # local floci only - never hardcode credentials for real AWS
  db_password = "secret123"
}

resource "aws_db_instance" "postgres" {
  identifier        = local.db_identifier
  engine            = "postgres"
  instance_class    = "db.t3.micro"
  allocated_storage = 20
  db_name           = local.db_name

  username = local.db_username
  password = local.db_password

  skip_final_snapshot = true
  apply_immediately   = true
}

# Terraform has no built-in resource for tables/rows, so the schema is applied
# with psql from a throwaway postgres container after the instance is up.
resource "terraform_data" "db_schema" {
  depends_on = [aws_db_instance.postgres]

  triggers_replace = {
    endpoint = aws_db_instance.postgres.endpoint
    sql      = filesha256("${path.module}/sql/init.sql")
  }

  provisioner "local-exec" {
    command = <<-EOT
      docker run --rm --add-host host.docker.internal:host-gateway \
        -e PGPASSWORD='${local.db_password}' \
        -v "${path.module}/sql:/sql:ro" \
        postgres:16-alpine \
        psql -h ${aws_db_instance.postgres.address} \
             -p ${aws_db_instance.postgres.port} \
             -U ${local.db_username} \
             -d ${local.db_name} \
             -v ON_ERROR_STOP=1 -f /sql/init.sql
    EOT
  }
}

# aws rds create-db-instance --db-instance-identifier construction-kit-db \
#   --db-instance-class db.t3.micro --engine postgres \
#   --master-username admin --master-user-password secret123 \
#   --allocated-storage 20 --db-name app
# aws rds wait db-instance-available --db-instance-identifier construction-kit-db

# aws rds describe-db-instances --db-instance-identifier construction-kit-db \
#   --query 'DBInstances[0].Endpoint'

# psql -h localhost -p <port> -U admin -d app -c 'select * from items;'
