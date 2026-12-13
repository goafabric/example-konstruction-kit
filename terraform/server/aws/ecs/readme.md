# ECS on floci

Deploys `goafabric/callee-service-quarkus:4.0.1-SNAPSHOT` as an ECS service on
the local floci emulator (`http://localhost:4566`).

floci runs ECS tasks as **real Docker containers**, so this is not a mock: the
container is started, supervised and stopped by floci, and it is reachable from
the host.

```bash
terraform init
terraform apply
curl http://localhost:50900/actuator/health
```

`apply` ends with a `/actuator/health` curl, so a green apply means the app is
answering - not just that the service object exists.

## What gets created

| Resource | Notes |
|---|---|
| `aws_ecs_cluster.main` | `construction-kit`, container insights on (floci publishes `RunningTaskCount` etc. to CloudWatch) |
| `aws_cloudwatch_log_group.callee` | `/ecs/callee-service`, fed by the `awslogs` driver |
| `aws_ecs_task_definition.callee` | bridge networking, 512/1024, HTTP 50900 → host 50900 |
| `aws_ecs_service.callee` | `desired_count = 1`, `launch_type = EC2` |
| `terraform_data.callee_health` | waits for the app over HTTP |

* http://localhost:50900 - landing page
* http://localhost:50900/actuator/health - health (note: not `/q/health`)
* http://localhost:50900/q/openapi - OpenAPI

Logs:

```bash
aws logs tail /ecs/callee-service --follow --endpoint-url http://localhost:4566
```

## Why bridge + EC2 and not FARGATE + awsvpc

* The image only publishes 50900 and is arm64-only.
* An `awsvpc` task needs a real `aws_vpc`/`aws_subnet`, and floci keeps its
  ports private to the Docker network unless it was started with
  `FLOCI_SERVICES_ECS_PUBLISH_AWSVPC_PORTS_TO_HOST=true` (which needs a floci
  restart, see the container env in `../AGENTS.md`).
* `bridge` with an explicit `hostPort` is published on the Docker host with no
  extra floci configuration, so `localhost:50900` just works.

The service runs with `launch_type = EC2` and no container instance: floci
starts the task on the local Docker daemon anyway. On real AWS this stack would
need container instances, or the switch to `awsvpc`/Fargate.

The gRPC server the app also enables (port 50901) is *not* published, matching
the upstream image, which only exposes 50900 via `docker run -p 50900:50900`.
Add a second `portMappings` entry to reach it.

## Notes for this specific setup

* floci runs as an Apple container and drives Docker through socktainer, so the
  task container shows up as `floci-aws-ecs-<task-id>-callee`:

  ```bash
  docker --context socktainer ps | grep callee
  ```

* The host port is fixed, so the service uses
  `deployment_minimum_healthy_percent = 0`: the old task must stop before the
  replacement can take the port. Otherwise a rolling deployment deadlocks on
  it.
* `task state is memory-only` in floci: if floci restarts, tasks are recreated
  from the persisted service definition (they are not restored).

## Tear down

```bash
terraform destroy
```

The task container, service, cluster, task definition and log group are removed;
no containers are left on the Docker host.
