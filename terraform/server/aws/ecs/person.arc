# The postgres instance lives in the ../rds stack. Read its outputs so the
# person service always points at the database that is actually deployed there.
#
# This uses the local backend, so ../rds must have been applied in the same
# Terraform workspace before this stack is planned.
data "terraform_remote_state" "rds" {
  backend   = "local"
  workspace = terraform.workspace

  config = {
    path          = "${path.module}/../rds/terraform.tfstate"
    workspace_dir = "${path.module}/../rds/terraform.tfstate.d"
  }
}

locals {
  person_service_name = "person-service"
  person_app_image    = "goafabric/person-service-quarkus:3.32.2"

  # Quarkus serves HTTP on 50800, the image exports only that port.
  person_container_port = 50800
  person_host_port      = 50800

  # floci advertises the DB endpoint as localhost:<proxy-port>. Inside the task
  # container localhost is the container itself, while the Docker host (and the
  # floci RDS proxy published on it) is reachable as host.docker.internal.
  db_host     = local.docker_host
  db_port     = data.terraform_remote_state.rds.outputs.db_port
  db_name     = data.terraform_remote_state.rds.outputs.db_name
  db_username = data.terraform_remote_state.rds.outputs.db_username
  db_password = data.terraform_remote_state.rds.outputs.db_password

  db_jdbc_url = "jdbc:postgresql://${local.db_host}:${local.db_port}/${local.db_name}"
}

resource "aws_cloudwatch_log_group" "person" {
  name              = "/ecs/${local.person_service_name}"
  retention_in_days = 1
}

resource "aws_ecs_task_definition" "person" {
  family = local.person_service_name

  # Same bridge/EC2 setup as the callee service, see callee.tf.
  network_mode             = "bridge"
  requires_compatibilities = ["EC2"]
  cpu                      = "512"
  memory                   = "1024"

  container_definitions = jsonencode([
    {
      name      = "person"
      image     = local.person_app_image
      essential = true
      memory    = 768

      portMappings = [
        {
          containerPort = local.person_container_port
          hostPort      = local.person_host_port
          protocol      = "tcp"
        }
      ]

      environment = [
        # Quarkus maps DATABASE_PROVISIONING_GOALS to database.provisioning.goals.
        # This makes the app create the person_0/person_5 schemas, run the
        # flyway migrations and import the demo data on startup.
        { name = "DATABASE_PROVISIONING_GOALS", value = "-migrate -import-demo-data" },

        # Prod profile datasource - see
        # https://github.com/goafabric/person-service-quarkus/blob/main/src/main/resources/application.properties
        { name = "QUARKUS_DATASOURCE_JDBC_URL", value = local.db_jdbc_url },
        { name = "QUARKUS_DATASOURCE_USERNAME", value = local.db_username },
        { name = "QUARKUS_DATASOURCE_PASSWORD", value = local.db_password },

        # The person service calls the callee service; it is published on the
        # host by the ECS service in callee.tf.
        { name = "ADAPTER_CALLEESERVICE_URL", value = "http://${local.docker_host}:${local.callee_host_port}" },

        # No OTLP collector is listening in this stack.
        { name = "OTEL_SDK_DISABLED", value = "true" },
        { name = "QUARKUS_LOG_LEVEL", value = "INFO" },
      ]

      logConfiguration = {
        logDriver = "awslogs"
        options = {
          "awslogs-group"         = aws_cloudwatch_log_group.person.name
          "awslogs-region"        = local.aws_region
          "awslogs-stream-prefix" = "person"
        }
      }
    }
  ])

  tags = {
    Service = local.person_service_name
  }
}

resource "aws_ecs_service" "person" {
  name            = local.person_service_name
  cluster         = aws_ecs_cluster.main.id
  task_definition = aws_ecs_task_definition.person.arn
  desired_count   = 1
  launch_type     = "EC2"

  # Fixed hostPort, see callee.tf.
  deployment_minimum_healthy_percent = 0
  deployment_maximum_percent         = 100

  # aws ecs execute-command --cluster construction-kit --task <task-arn> \
  #   --container person --interactive --command "/bin/sh" --endpoint-url http://localhost:4566
  enable_execute_command = true

  wait_for_steady_state = true

  tags = {
    Service = local.person_service_name
  }
}

output "person_task_arn_command" {
  description = "Prints the running person task ARN, e.g. for aws ecs execute-command"
  value       = "aws ecs list-tasks --cluster ${local.cluster_name} --service-name ${local.person_service_name} --endpoint-url http://localhost:4566"
}
