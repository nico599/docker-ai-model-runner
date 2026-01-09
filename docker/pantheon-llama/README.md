Also: there's a `docker-compose.yml` that can orchestrate everything (model-runner via host docker, API, and client). Example:

```bash
	# Edit docker/pantheon-llama/.env or export env vars to control behavior, then:
	cd docker/pantheon-llama
	docker compose up --build
```

The compose stack includes three services:
- `model-runner`: (optional) uses the host Docker socket to run `docker model run HF_MODEL:HF_TAG` and expose the model HTTP endpoint on `MODEL_PORT`.
- `pantheon-api`: the lightweight API service that will forward to `MODEL_BACKEND_URL` (defaults to `http://model-runner:8080`).
- `pantheon-client`: nginx static client that injects `API_BASE` and serves the web UI on port 8080 (configurable).

Set these environment variables to control behavior: `HF_MODEL`, `HF_TAG`, `HF_TOKEN`, `MODEL_PORT`, `API_PORT`, `CLIENT_PORT`.

If you'd like I can add an `.env` template and wire `build_all.sh` to optionally call `docker compose` instead of manual steps.
# Pantheon GGUF runtime (llama.cpp)

This folder contains a Docker runtime that builds `llama.cpp` and provides helper scripts to download and run the GGUF model `mradermacher/Pantheon-RP-1.0-8b-Llama-3-i1-GGUF`.

Quick steps (on your Debian 13 VM with Docker installed):

Build the image:

```bash
# Option A: single combined image (legacy)
docker build -t pantheon-llama:latest docker/pantheon-llama

# Option B: split images (recommended)
# 1) Build the runtime image which compiles llama.cpp and contains the built binaries
docker build -f docker/pantheon-llama/Dockerfile.runtime -t pantheon-llama-runtime:latest docker/pantheon-llama

# 2) Extract built artifacts to a host directory (example: ./artifacts)
docker create --name pantheon-temp pantheon-llama-runtime:latest
mkdir -p ./artifacts
docker cp pantheon-temp:/opt/llama.cpp ./artifacts/
docker rm pantheon-temp

# 3) Build the lightweight API image
docker build -f docker/pantheon-llama/Dockerfile.api -t pantheon-llama-api:latest docker/pantheon-llama
```

Option A — mount a local model folder:

```bash
# mount local folder with .gguf files at /models (single combined image)
docker run --rm -it -v /path/to/models:/models pantheon-llama:latest

# Or, for split images: mount the extracted build and models into the API container
docker run --rm -it -p 8080:8080 \
	-v $(pwd)/artifacts/llama.cpp:/opt/llama.cpp:ro \
	-v /path/to/models:/models:ro \
	pantheon-llama-api:latest
```

Option B — download from Hugging Face inside container (requires `HF_REPO` and `HF_TOKEN`):

```bash
docker run --rm -it -e HF_REPO=mradermacher/Pantheon-RP-1.0-8b-Llama-3-i1-GGUF -e HF_TOKEN="$HF_TOKEN" pantheon-llama:latest
```

```bash
docker run --rm -it -e HF_REPO=mradermacher/Pantheon-RP-1.0-8b-Llama-3-i1-GGUF pantheon-llama:latest
```

Generate a single prompt (non-interactive):

```bash
# with combined image
docker run --rm -it -e HF_REPO=mradermacher/Pantheon-RP-1.0-8b-Llama-3-i1-GGUF -e HF_TOKEN="$HF_TOKEN" -e MODE=generate -e PROMPT="Write a short poem." pantheon-llama:latest

# with split images (use the extracted build)
docker run --rm -it \
	-v $(pwd)/artifacts/llama.cpp:/opt/llama.cpp:ro \
	-v /path/to/models:/models:ro \
	-e MODE=generate -e PROMPT="Write a short poem." pantheon-llama-api:latest
```

Notes:
- Building the image compiles `llama.cpp` and may take several minutes.
- Downloading the model will use the Hugging Face snapshot API and requires sufficient disk space.
- This image provides a minimal runtime based on `llama.cpp`. You can extend it with a server wrapper if you need an HTTP API.
