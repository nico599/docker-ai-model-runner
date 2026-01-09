#!/usr/bin/env bash
set -euo pipefail

# build_all.sh - build runtime (llama.cpp), extract artifacts, build api and client images

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
CONTEXT="$ROOT/pantheon-llama"

# Defaults
RUNTIME_DOCKERFILE=Dockerfile.runtime
API_DOCKERFILE=Dockerfile.api
CLIENT_DOCKERFILE=Dockerfile.client
ARTIFACT_DIR="$ROOT/artifacts"
RUNTIME_TAG=pantheon-llama-runtime:latest
API_TAG=pantheon-llama-api:latest
CLIENT_TAG=pantheon-llama-client:latest
TEMP_CONTAINER=pantheon-temp-build
NO_CACHE_FLAG=""
CLEAN_FLAG=false

usage(){
  cat <<EOF
Usage: $0 [options]

Options:
  --artifacts DIR    where to place extracted llama.cpp (default: ./artifacts)
  --runtime-tag TAG  runtime image tag (default: $RUNTIME_TAG)
  --api-tag TAG      api image tag (default: $API_TAG)
  --client-tag TAG   client image tag (default: $CLIENT_TAG)
  --no-cache         rebuild Docker images without cache
  --clean            thorough cleanup: remove images, containers, dangling layers, and artifacts
  -h, --help         show this help
EOF
  exit 1
}

while [ "$#" -gt 0 ]; do
  case "$1" in
    --artifacts) ARTIFACT_DIR="$2"; shift 2;;
    --runtime-tag) RUNTIME_TAG="$2"; shift 2;;
    --api-tag) API_TAG="$2"; shift 2;;
    --client-tag) CLIENT_TAG="$2"; shift 2;;
    --no-cache) NO_CACHE_FLAG="--no-cache"; shift;;
    --clean) CLEAN_FLAG=true; shift;;
    -h|--help) usage;;
    *) echo "Unknown arg: $1"; usage;;
  esac
done

echo "Context: $CONTEXT"
echo "Artifacts: $ARTIFACT_DIR"

command -v docker >/dev/null || { echo "docker not found in PATH" >&2; exit 2; }

# Cleanup: remove old containers and images before rebuilding
echo "Cleaning up old containers and images..."
docker rm -f pantheon-api pantheon-client pantheon-temp-build 2>/dev/null || true
docker rmi -f "$RUNTIME_TAG" "$API_TAG" "$CLIENT_TAG" 2>/dev/null || true

if [ "$CLEAN_FLAG" = true ]; then
  echo "Running thorough cleanup (--clean)..."
  docker system prune -f --volumes
  if [ -d "$ARTIFACT_DIR" ]; then
    echo "Removing artifacts directory: $ARTIFACT_DIR"
    rm -rf "$ARTIFACT_DIR"
  fi
  MODELS_DIR="$ROOT/models"
  if [ -d "$MODELS_DIR" ]; then
    echo "Removing models directory: $MODELS_DIR"
    rm -rf "$MODELS_DIR"
  fi
  echo "✓ Thorough cleanup complete"
else
  echo "✓ Quick cleanup complete (use --clean for thorough cleanup)"
fi

echo "Building runtime image ($RUNTIME_TAG) ..."
if ! docker build $NO_CACHE_FLAG -f "$CONTEXT/$RUNTIME_DOCKERFILE" -t "$RUNTIME_TAG" "$CONTEXT"; then
  echo "Failed to build runtime image. Check Docker build output above." >&2
  exit 1
fi
echo "✓ Runtime image built successfully"

echo "Creating temp container to extract build artifacts..."
docker create --name "$TEMP_CONTAINER" "$RUNTIME_TAG"
mkdir -p "$ARTIFACT_DIR"

echo "Copying /opt/llama.cpp -> $ARTIFACT_DIR"
if ! docker cp "$TEMP_CONTAINER":/opt/llama.cpp "$ARTIFACT_DIR"; then
  echo "Failed to extract artifacts from runtime image. Check docker logs." >&2
  docker rm "$TEMP_CONTAINER" || true
  exit 1
fi

echo "Verifying extraction..."
if [ -f "$ARTIFACT_DIR/llama.cpp/build/bin/llama-cli" ]; then
  echo "✓ Binary found: $ARTIFACT_DIR/llama.cpp/build/bin/llama-cli"
  ls -lh "$ARTIFACT_DIR/llama.cpp/build/bin/llama-cli"
else
  echo "✗ Binary NOT found at $ARTIFACT_DIR/llama.cpp/build/bin/llama-cli" >&2
  echo "Contents of $ARTIFACT_DIR/llama.cpp/build/bin/ (if exists):"
  ls -lh "$ARTIFACT_DIR/llama.cpp/build/bin/" || true
  docker rm "$TEMP_CONTAINER" || true
  exit 1
fi

echo "Removing temp container"
docker rm "$TEMP_CONTAINER"

# Ensure models directory exists and optionally download model if empty.
MODELS_DIR="$ROOT/models"
mkdir -p "$MODELS_DIR"
if [ -z "$(ls -A "$MODELS_DIR" 2>/dev/null || true)" ]; then
# Ensure models directory exists (user should provide a GGUF file)
MODELS_DIR="$ROOT/models"
mkdir -p "$MODELS_DIR"
if [ -z "$(ls -A "$MODELS_DIR" 2>/dev/null || true)" ]; then
  echo "⚠ Models directory $MODELS_DIR is empty"
  echo ""
  echo "To download a model, you have several options:"
  echo ""
  echo "1. Use huggingface-cli (recommended, handles all auth):"
  echo "   pip install --break-system-packages huggingface_hub"
  echo "   huggingface-cli login  # If repo requires auth"
  echo "   huggingface-cli download h4shy/gemma-3-1b-it-fast-GGUF gemma3-1b-Q5_0.gguf --cache-dir $MODELS_DIR"
  echo ""
  echo "2. Manual download - place a .gguf file in: $MODELS_DIR"
  echo ""
  echo "3. Set HF_URL and HF_TOKEN environment variables:"
  echo "   HF_TOKEN='hf_your_token_here' $0"
  echo ""
  
  # Try optional env var download if provided
  if [ -n "${HF_URL:-}" ]; then
    echo "Attempting download from HF_URL with browser user-agent..."
    FILENAME=$(basename "${HF_URL%%\?*}")
    HF_TOKEN="${HF_TOKEN:-}"
    USERAGENT="Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/91.0.4472.124 Safari/537.36"
    
    if [ -n "$HF_TOKEN" ]; then
      curl -A "$USERAGENT" -H "Authorization: Bearer $HF_TOKEN" -L -o "$MODELS_DIR/$FILENAME" "$HF_URL" 2>/dev/null && {
        echo "✓ Downloaded: $FILENAME"
      } || {
        echo "✗ Download failed"
        rm -f "$MODELS_DIR/$FILENAME"
      }
    else
      curl -A "$USERAGENT" -L -o "$MODELS_DIR/$FILENAME" "$HF_URL" 2>/dev/null && {
        echo "✓ Downloaded: $FILENAME"
      } || {
        echo "✗ Download failed (may need HF_TOKEN)"
        rm -f "$MODELS_DIR/$FILENAME"
      }
    fi
  fi
  
  echo ""
  echo "Contents of $MODELS_DIR:"
  ls -lh "$MODELS_DIR" 2>/dev/null || echo "(empty - see instructions above)"
fi
fi

echo "Building API image ($API_TAG) ..."
docker build $NO_CACHE_FLAG -f "$CONTEXT/$API_DOCKERFILE" -t "$API_TAG" "$CONTEXT"

echo "Building client image ($CLIENT_TAG) ..."
docker build $NO_CACHE_FLAG -f "$CONTEXT/$CLIENT_DOCKERFILE" -t "$CLIENT_TAG" "$CONTEXT"

cat <<EOF
Build complete.

Next steps:

# Run the API container (mount extracted build and your models):
docker network create pantheon-net || true
docker run --rm -d --name pantheon-ai --network pantheon-net \
  -v "+$(realpath "$ARTIFACT_DIR")"/llama.cpp:/opt/llama.cpp:ro \
  -v /path/to/models:/models:ro \
  $API_TAG

# Run the client (nginx) and point it at the API by container name and port:
docker run --rm -p 8080:80 --name pantheon-client --network pantheon-net \
  -e API_HOST=pantheon-ai -e API_PORT=8080 \
  $CLIENT_TAG

Open http://localhost:8080
EOF
