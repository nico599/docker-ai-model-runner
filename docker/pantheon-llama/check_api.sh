#!/usr/bin/env bash
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Default host-visible API port (matches run_all.sh default)
API_PORT=${API_PORT:-8081}
API_HOST=${API_HOST:-localhost}

CONTAINER_NAME=${CONTAINER_NAME:-pantheon-api}

echo "Checking container: $CONTAINER_NAME"
if ! docker ps --filter "name=^/${CONTAINER_NAME}$" --format '{{.Names}}' | grep -q "${CONTAINER_NAME}"; then
  echo "Container ${CONTAINER_NAME} not running. Attempting to start with run_all.sh"
  "$HERE/run_all.sh"
  sleep 2
fi

echo "Inspecting container filesystem..."
docker exec ${CONTAINER_NAME} ls -lh /opt/llama.cpp/build/bin/llama-cli 2>/dev/null || echo "⚠ Binary check failed"
docker exec ${CONTAINER_NAME} ls -lh /models 2>/dev/null || echo "⚠ Models check failed"

URL="http://${API_HOST}:${API_PORT}/api/generate"
echo "Testing HTTP endpoint: $URL"

PAYLOAD='{"prompt":"Hi","max_tokens":3}'

# API should respond within 30 seconds with -n 3 tokens on CPU
for i in $(seq 1 3); do
  echo -n "Attempt $i... "
  if curl -s -X POST -H "Content-Type: application/json" -d "$PAYLOAD" "$URL" -m 60 -o /tmp/check_api_resp.json; then
    echo "OK"
    echo "Response:" && cat /tmp/check_api_resp.json
    exit 0
  else
    echo "timeout or error"
  fi
  sleep 2
done

echo "API did not respond after attempts. Check container logs: docker logs -f ${CONTAINER_NAME}"
exit 2
