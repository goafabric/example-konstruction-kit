locals {
  cluster_name = "construction-kit"
  service_name = "callee-service"
  app_image    = "goafabric/callee-service-quarkus:4.0.1-SNAPSHOT"

  # The image is built for arm64 only, and only exports the HTTP port (50900).
  # Its gRPC server runs on 50901 without being published - see readme.md.
  container_port = 50900
  host_port      = 50900
}

resource "aws_cloudwatch_log_group" "callee" {
  name              = "/ecs/${local.service_name}"
  retention_in_days = 1
}

resource "aws_ecs_cluster" "main" {
  name = local.cluster_name

  setting {
    name  = "containerInsights"
    value = "enabled"
  }
}

resource "aws_ecs_task_definition" "callee" {
  family = local.service_name

  # bridge + EC2 keeps the task reachable without extra floci settings: floci
  # publishes an explicit hostPort on the Docker host. An awsvpc / FARGATE task
  # would first need aws_vpc + aws_subnet, and floci only publishes its ports
  # when started with FLOCI_SERVICES_ECS_PUBLISH_AWSVPC_PORTS_TO_HOST=true.
  network_mode             = "bridge"
  requires_compatibilities = ["EC2"]
  cpu                      = "512"
  memory                   = "1024"

  # No runtime_platform on purpose: the task then runs on the Docker host's own
  # architecture. The image is arm64-only, so name ARM64 explicitly if this ever
  # has to run on an amd64 host (it is emulated there, and slow).

  container_definitions = jsonencode([
    {
      name      = "callee"
      image     = local.app_image
      essential = true
      memory    = 768

      portMappings = [
        {
          containerPort = local.container_port
          hostPort      = local.host_port
          protocol      = "tcp"
        }
      ]

      environment = [
        # Otherwise the app logs a failed OTLP export every few seconds: there
        # is no collector listening on 4318 in this stack.
        { name = "OTEL_SDK_DISABLED", value = "true" },
        { name = "QUARKUS_LOG_LEVEL", value = "INFO" },
      ]

      logConfiguration = {
        logDriver = "awslogs"
        options = {
          "awslogs-group"         = aws_cloudwatch_log_group.callee.name
          "awslogs-region"        = "eu-central-1"
          "awslogs-stream-prefix" = "callee"
        }
      }
    }
  ])

  tags = {
    Service = local.service_name
  }
}

resource "aws_ecs_service" "callee" {
  name            = local.service_name
  cluster         = aws_ecs_cluster.main.id
  task_definition = aws_ecs_task_definition.callee.arn
  desired_count   = 1
  launch_type     = "EC2"

  # A fixed hostPort can be held by one task at a time, so the replacement must
  # be allowed to stop the old task before it starts. Without this a rolling
  # deployment deadlocks on the port. Costs downtime - which a local stack
  # does not care about.
  deployment_minimum_healthy_percent = 0
  deployment_maximum_percent         = 100

  # aws ecs execute-command --cluster construction-kit --task <task-arn> \
  #   --container callee --interactive --command "/bin/sh" --endpoint-url http://localhost:4566
  # (needs the AWS Session Manager plugin installed locally)
  enable_execute_command = true

  # Fail the apply when the task never comes up instead of leaving a service
  # that quietly does nothing.
  wait_for_steady_state = true

  tags = {
    Service = local.service_name
  }
}

# There is no Terraform data source for ECS task ARNs, so the wait above is the
# only signal that the container is actually serving. Curl once to be sure.
resource "terraform_data" "callee_health" {
  depends_on = [aws_ecs_service.callee]

  provisioner "local-exec" {
    command = "curl --silent --show-error --fail --retry 30 --retry-delay 2 --retry-all-errors http://localhost:${local.host_port}/actuator/health && echo"
  }
}

output "url" {
  value       = "http://localhost:${local.host_port}"
  description = "The callee service on the local Docker host"
}

output "health_url" {
  value = "http://localhost:${local.host_port}/actuator/health"
}

output "cluster_name" {
  value = aws_ecs_cluster.main.name
}

output "task_definition_arn" {
  value = aws_ecs_task_definition.callee.arn
}

output "task_arn_command" {
  description = "Prints the running task ARN, e.g. for aws ecs execute-command"
  value       = "aws ecs list-tasks --cluster ${local.cluster_name} --service-name ${local.service_name} --endpoint-url http://localhost:4566"
}
