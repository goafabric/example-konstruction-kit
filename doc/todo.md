# data
- Datalake, Medallion, Apache Airflow,HBase

# quarkus general
- redis cache, websocket, oidc

# div
- Cucumber, Neo4j
- AWS, GRPC, GO


#
alias jaeger2='(sleep 3; open http://localhost:16686) & ${CRUNTIME[@]} --rm --name jaeger -p 4317:4317 -p 4318:4318 -p 16686:16686 jaegertracing/jaeger:2.23.0'
