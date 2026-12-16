# AgriVibe

A multi-agent farming assistant for Sri Lankan paddy farmers: an orchestrator routes each question to Weather, Farm Context, FieldOracle (documents) and Advisory specialists, with live satellite data from the FieldSat MCP server.

This fork adds two extensions:

- **Case 5, Ask First:** asks one short clarifying question (field or problem) instead of guessing, at most twice in a row.
- **Case 3, Safety Net:** NIC and phone numbers are hidden in answers, logs and traces; direct prompt injection is refused; instruction-like lines in retrieved documents are stripped.

| Document | Contents |
|---|---|
| [docs/extension.md](docs/extension.md) | Design, alternatives, trade-offs and known limitation of both cases |
| [docs/architecture.md](docs/architecture.md) | Architecture diagrams and the state that flows through a turn |
| [docs/evaluation.md](docs/evaluation.md) | Tests, golden set, eval gate and manual results on the deployed system |
| [docs/deployment.md](docs/deployment.md) | Redeploy from scratch (Render, or Compose on any VM) |

| Link | |
|---|---|
| **Live app** | <https://agrivibe-nww3.onrender.com> |
| **Demo video** (5–8 min, on the deployed system) | [Google Drive](https://drive.google.com/drive/folders/196vxqmRfBJxZdWIalueYUkaojX6Jyn9j?usp=sharing) |

**About the deployment.** The specification asks for AWS EC2 or an equivalent virtual server. I could not create an AWS account: phone verification failed for my Sri Lankan mobile number on every attempt. Azure for Students also rejected my email addresses. So AgriVibe runs on **Render's free tier**, as one container in which only the Gradio frontend is public; the backend and FieldSat listen on `127.0.0.1` only, and all keys are set in Render's environment, never in the repository or the image. [docs/deployment.md](docs/deployment.md) explains how each Part C requirement is met, and how to run the same `compose.yaml` on EC2 or any VM.

**If the app is slow to open:** a free Render service sleeps after 15 minutes without traffic. A scheduled ping (cron-job.org, every 10 minutes) keeps it awake; if it was asleep anyway, the first visit takes about a minute while the three services start.

**Weather data on the live app:** Open-Meteo's free API returns HTTP 503 to Render's shared servers, so the Weather agent reports "no data" and answers say rain data is unavailable. This is shown as the failure scenario in the demo and in [docs/evaluation.md](docs/evaluation.md).

## Requirements

- Python 3.12 and [uv](https://docs.astral.sh/uv/)
- Docker with Compose v2
- OpenAI and Pinecone API keys
- Copernicus Data Space OAuth client credentials

## Run locally

```bash
cd fieldsat
uv sync
cp .env.example .env
uv run fieldsat --transport http --port 8001
```

```bash
cd backend
uv sync
cp .env.example .env
uv run fastapi dev
```

```bash
cd frontend
uv sync
cp .env.example .env
AGRIVIBE_BACKEND_MODE=lesson2 uv run python app.py
```

## Environment variables

Put these in `.env` at the repository root (Compose) or in the Render dashboard (deployment). Never commit them.

| Variable | Required | Default | Used by | Purpose |
|---|---|---|---|---|
| `OPENAI_API_KEY` | yes | — | backend | Chat model, embeddings, moderation, the Case 5 classifier |
| `PINECONE_API_KEY` | yes | — | backend | FieldOracle vector index `fieldoracle` and rerank |
| `COPERNICUS_CLIENT_ID` / `COPERNICUS_CLIENT_SECRET` | yes | — | FieldSat | Live satellite data |
| `LANGFUSE_PUBLIC_KEY` / `LANGFUSE_SECRET_KEY` | no | off | backend | Tracing (one trace per chat turn) |
| `LANGFUSE_BASE_URL` | no | `https://cloud.langfuse.com` | backend | Langfuse region |
| `LANGFUSE_ENVIRONMENT` | no | `development` (`production` in Compose and Render) | backend | Separates local and deployed traces |
| `MODERATION` | no | `true` | backend | OpenAI input moderation |
| `CHAT_MODEL` | no | `openai:gpt-6-luna` | backend | Model for every agent (set on Render too) |
| `GUARDRAILS` | no | `true` | backend | `false` turns off every guardrail, including Case 3 (before/after demos only) |
| `FRONTEND_PORT` | no | `7860` | Compose | Published frontend port |
| `PORT` | set by Render | `10000` | Render | The only public port in the one-container deployment |

Case 5 and Case 3 add no new variables. Ask First is always on, and Safety Net follows `GUARDRAILS`.

## Run with Docker Compose

```bash
cp .env.example .env
docker compose up -d --build
```

The app runs at http://localhost:7860.

## Index the documents (once)

```bash
docker compose cp backend/samples backend:/tmp/samples
docker compose cp backend/scripts/index_samples.py backend:/tmp/index_samples.py
docker compose exec backend python /tmp/index_samples.py
# Case 3: the poisoned leaflet used by the indirect-injection tests and golden items
docker compose cp backend/corpus_attack backend:/tmp/corpus_attack
docker compose exec backend python /tmp/index_samples.py /tmp/corpus_attack poisoned_urea_leaflet.pdf=cultivation_guide
```

## Tests

```bash
cd backend && uv run pytest
cd frontend && uv run pytest
cd fieldsat && uv run pytest
```

Lint and evals (backend):

```bash
cd backend
uvx ruff check src tests evals scripts
uv run python -m evals.run_evals --set smoke --runs 2   # real model: costs a few cents
uv run python -m evals.gate                             # compares with evals/baseline.json
uv run python -m evals.run_evals --set case3            # Case 3 items (needs Pinecone for the indirect ones)
uv run python -m evals.run_evals --set case5
```

## Deploy

See [docs/deployment.md](docs/deployment.md). In short: Render → **New → Blueprint** → this repository. `render.yaml` builds `deploy/render/Dockerfile` and asks for the secrets.
