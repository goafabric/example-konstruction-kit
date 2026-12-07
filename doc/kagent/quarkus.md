container image pull goafabric/agentic-quarkus:1.0.2-SNAPSHOT

"${(@z)${CRUNTIME:-docker run --pull always}}" --name agentic-quarkus --rm -p 50500:50500 \
-e OPENAI_API_KEY -e OPENAI_BASE_URL -e OPENAI_CHAT_MODEL \
goafabric/agentic-quarkus:1.0.2-SNAPSHOT