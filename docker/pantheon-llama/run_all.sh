#!/usr/bin/env bash
set -euo pipefail

# Run Docker containers: pantheon-api (llama.cpp + FastAPI) and pantheon-client (Nginx)
# Usage: ./run_all.sh
# Optional env vars: API_PORT CLIENT_PORT CLEANUP

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
COMPOSE_DIR="$HERE"

API_PORT=${API_PORT:-8081}
CLIENT_PORT=${CLIENT_PORT:-8080}
MODELS_DIR=${MODELS_DIR:-"$HERE/../models"}

# Optional pre-run cleanup
CLEANUP=${CLEANUP:-false}
CLEANUP_PROMPT=${CLEANUP_PROMPT:-false}
if [ "$CLEANUP" = "true" ] || [ "$CLEANUP_PROMPT" = "true" ]; then
  if [ "$CLEANUP_PROMPT" = "true" ]; then
    printf "Docker cleanup will remove unused images/containers/volumes. Continue? [y/N]: "
    read ans || true
    case "$ans" in
      [Yy]*) DO_PRUNE=true ;;
      *) DO_PRUNE=false ;;
    esac
  else
    DO_PRUNE=true
  fi

  if [ "$DO_PRUNE" = "true" ]; then
    echo "Running docker system prune -a --volumes (non-interactive)"
    docker system prune -a --volumes -f || true
  else
    echo "Skipping docker cleanup."
  fi
fi

echo "Removing any existing containers..."
docker compose -f "$COMPOSE_DIR/docker-compose.yml" down || true

cd "$COMPOSE_DIR"

echo "Building runtime image..."
docker build -f Dockerfile.runtime -t pantheon-llama-runtime:latest .

echo "Building API image..."
docker build -f Dockerfile.api -t pantheon-llama-api:latest .

echo "Building client image..."
docker build -f Dockerfile.client -t pantheon-llama-client:latest .

echo "Creating Docker network..."
docker network create pantheon-net 2>/dev/null || true

echo "Starting API and client containers..."
export API_PORT
export CLIENT_PORT
docker compose up -d pantheon-api pantheon-client

echo "Waiting for containers to start..."
sleep 3

echo "Checking container status..."
docker ps | grep pantheon

echo "Done. Client available at http://localhost:${CLIENT_PORT}"
