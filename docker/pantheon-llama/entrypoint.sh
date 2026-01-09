#!/usr/bin/env bash
set -euo pipefail

# Find the model
MODEL=$(find /models -maxdepth 2 -name '*.gguf' | head -n 1)
if [ -z "$MODEL" ]; then
  echo "ERROR: No .gguf model found in /models" >&2
  exit 1
fi

echo "Found model: $MODEL"

# Get thread count
THREADS=${LLAMA_THREADS:-$(nproc)}
echo "Using $THREADS threads"

# Start llama-server in background on port 8081 (internal)
echo "Starting llama-server on localhost:8081..."
/opt/llama.cpp/build/bin/llama-server \
  -m "$MODEL" \
  -t "$THREADS" \
  --threads-batch "$THREADS" \
  --port 8081 \
  &
LLAMA_PID=$!

# Wait for llama-server to be ready
sleep 2
if ! kill -0 $LLAMA_PID 2>/dev/null; then
  echo "ERROR: llama-server failed to start" >&2
  exit 1
fi

echo "llama-server started (PID: $LLAMA_PID)"

# Start FastAPI on port 8080 (exposed)
echo "Starting FastAPI on 0.0.0.0:8080..."
exec uvicorn server:app --host 0.0.0.0 --port 8080
  PROMPT=${PROMPT:-"Hello"}
  echo "Generating for prompt: $PROMPT"
  /opt/llama.cpp/build/bin/llama-cli -m "$MODEL_PATH" -p "$PROMPT"
  exit 0
fi

if [ "$MODE" = "server" ]; then
  echo "Server mode not implemented in this image. Start an interactive shell or use MODE=generate." >&2
fi

if [ "$MODE" = "api" ]; then
  echo "Starting HTTP API on port 8080"
  exec uvicorn server:app --host 0.0.0.0 --port 8080
fi

exec bash
