# ECS on floci

Deploys two services on the local floci emulator (`http://localhost:4566`):

| Service | Image | Host port |
|---|---|---|
| `callee-service` | `goafabric/callee-service-quarkus:3.35.4` | 50900 |
| `person-service` | `goafabric/person-service-quarkus:3.32.2` | 50800 |

`person-service` uses the postgres instance from the [`../rds`](../rds) stack.

floci runs ECS tasks as **real Docker containers**, so this is not a mock: the
containers are started, supervised and stopped by floci, and they are reachable
from the host.

## Prerequisites

```bash
# once, and again whenever the RDS outputs change
cd ../rds
terraform apply

# then, in the same Terraform workspace
cd ../ecs
terraform init
terraform apply
```

The person service reads the database endpoint and credentials from the RDS
stack's state (`data.terraform_remote_state.rds` in `person.tf`), so `../rds`
must have been applied in the same workspace first.

## Endpoints

```bash
curl http://localhost:50900/actuator/health
curl http://localhost:50800/actuator/health

# demo data, tenant 0 (default) and tenant 5
curl 'http://localhost:50800/persons?size=2'
curl -H 'X-TenantId: 5' 'http://localhost:50800/persons?size=2'
```

* http://localhost:50900 - callee landing page, `/q/openapi`, `/actuator/health`
* http://localhost:50800 - person landing page, `/q/openapi`, `/actuator/health`
* http://localhost:50800/mcp - person MCP endpoint

## Files

| File | Contents |
|---|---|
| `main.tf` | provider, shared locals (`cluster_name`, `aws_region`, `docker_host`), `aws_ecs_cluster.main` |
| `callee.tf` | callee log group, task definition, service, output |
| `person.tf` | RDS remote state, person log group, task definition, service, output |

Both services share the cluster from `main.tf`; everything else is per service.

## What gets created

| Resource | Notes |
|---|---|
| `aws_ecs_cluster.main` | `construction-kit`, container insights on |
| `aws_cloudwatch_log_group.callee` | `/ecs/callee-service` |
| `aws_cloudwatch_log_group.person` | `/ecs/person-service` |
| `aws_ecs_task_definition.callee` | bridge networking, 512/1024, HTTP 50900 → host 50900 |
| `aws_ecs_task_definition.person` | bridge networking, 512/1024, HTTP 50800 → host 50800 |
| `aws_ecs_service.callee` | `desired_count = 1`, `launch_type = EC2` |
| `aws_ecs_service.person` | `desired_count = 1`, `launch_type = EC2` |

## How person-service reaches RDS

The `../rds` stack adds outputs (`db_host`, `db_port`, `db_name`, `db_username`,
`db_password`) that are consumed through `terraform_remote_state`:

```
jdbc:postgresql://host.docker.internal:7001/testdb
```

`host.docker.internal` instead of the advertised `localhost`: floci reports the
RDS endpoint as `localhost:<proxy-port>`, which inside the task container would
be the container itself. The Docker host - and with it the RDS proxy - is
reachable as `host.docker.internal`.

This is the host-port route. A container-to-container route (floci's Docker
network or an `awsvpc`/VPC setup) is not used here: floci's embedded DNS fails
to bind port 53 in this Apple-container/socktainer setup, and socktainer cannot
attach existing containers to another network.

The task definition passes the usual Quarkus properties as environment
variables (underscores map to dots):

| Env var | Property |
|---|---|
| `QUARKUS_DATASOURCE_JDBC_URL` | `quarkus.datasource.jdbc.url` |
| `QUARKUS_DATASOURCE_USERNAME` | `quarkus.datasource.username` |
| `QUARKUS_DATASOURCE_PASSWORD` | `quarkus.datasource.password` |
| `DATABASE_PROVISIONING_GOALS` | `database.provisioning.goals` |
| `ADAPTER_CALLEESERVICE_URL` | `adapter.calleeservice.url` |

`DATABASE_PROVISIONING_GOALS="-migrate -import-demo-data"` makes the app create
the `person_0` and `person_5` schemas, run the flyway migrations and import the
demo data on startup. Without it the app starts but the tenant schemas stay
empty.

## Logs

```bash
aws logs tail /ecs/callee-service --follow --endpoint-url http://localhost:4566
aws logs tail /ecs/person-service --follow --endpoint-url http://localhost:4566
```

## Why bridge + EC2 and not FARGATE + awsvpc

* The images only publish their HTTP port and are arm64-only.
* An `awsvpc` task needs a real `aws_vpc`/`aws_subnet`, and floci keeps its
  ports private to the Docker network unless it was started with
  `FLOCI_SERVICES_ECS_PUBLISH_AWSVPC_PORTS_TO_HOST=true` (which needs a floci
  restart, see the container env in `../AGENTS.md`).
* `bridge` with an explicit `hostPort` is published on the Docker host with no
  extra floci configuration, so `localhost:50900` and `localhost:50800` just
  work.

The services run with `launch_type = EC2` and no container instance: floci
starts the tasks on the local Docker daemon anyway. On real AWS this stack would
need container instances, or the switch to `awsvpc`/Fargate.

Only the HTTP ports are published. The callee gRPC server (50901) stays
internal, matching the upstream image, which only exposes 50900. Add a second
`portMappings` entry to reach it.

## Notes for this specific setup

* floci runs as an Apple container and drives Docker through socktainer, so the
  task containers show up as `floci-aws-ecs-<task-id>-callee` and
  `floci-aws-ecs-<task-id>-person`:

  ```bash
  docker --context socktainer ps | grep -E 'callee|person'
  ```

* The host ports are fixed, so the services use
  `deployment_minimum_healthy_percent = 0`: the old task must stop before the
  replacement can take the port. Otherwise a rolling deployment deadlocks on
  it.
* `task state is memory-only` in floci: if floci restarts, tasks are recreated
  from the persisted service definition (they are not restored).

## Tear down

```bash
terraform destroy
```

This removes both services, the tasks, task definitions, cluster and log groups.
The RDS instance and the person schemas are owned by `../rds` and survive.
