# Deployment guide

AgriVibe is deployed as **one Render free web service** built from `deploy/render/Dockerfile` and described by `render.yaml`.
This guide is enough to redeploy it from scratch. It also explains how to run the same stack with Docker Compose on any virtual server.

## Why Render and not EC2
The specification asks for AWS EC2 or an equivalent virtual server running `compose.yaml`. I could not get an account on either cloud:
- **AWS:** sign-up failed at phone verification for a Sri Lankan number, after several attempts.
- **Azure for Students:** sign-up rejected both my university email and my IIT email.

Render's free web service needs no card. It cannot run Compose, and a free service can't receive private-network traffic. So I kept the security property the spec asks for (**only the frontend is public**) by running the three services as three processes in one container:

| Requirement | How it is met on Render |
|---|---|
| Only the frontend is public | Render routes the internet to one port, `$PORT`. Only Gradio listens there (`0.0.0.0:$PORT`). The backend listens on `127.0.0.1:8000` and FieldSat on `127.0.0.1:8001`, which can't be reached from outside the container. |
| Frontend, backend and FieldSat on live data | All three run from the same source as the Compose images: one virtual environment per service, built from each service's `uv.lock`. FieldSat uses live Copernicus and Open-Meteo data. |
| Secrets never in the repository or the image | Secrets are entered in the Render dashboard (`sync: false` in `render.yaml`) and injected as environment variables at run time. `.env` is git-ignored and excluded by `.dockerignore`. |
| Production settings | No auto-reload (`uvicorn` without `--reload`, one worker), and `LANGFUSE_ENVIRONMENT=production`. The frontend's `AGRIVIBE_TIMEOUT` is 180 s. Render's proxy has no 180-second cap for a normal HTTP request. |
| Langfuse traces from the deployed system | `LANGFUSE_PUBLIC_KEY` and `LANGFUSE_SECRET_KEY` are set on the service. Traces are tagged `production`. |
| What happens when one service goes down | `deploy/render/start.sh` waits with `wait -n`. If any of the three processes exits, the script exits, and Render restarts the whole container. While FieldSat is down, the backend's specialists report that the satellite or weather source is unavailable instead of inventing data. |

The `compose.yaml` deployment below still works unchanged on any VM (EC2, a university server, a laptop).

---

## A. Deploy on Render (what is running now)

### Prerequisites
- A fork of this repository on GitHub.
- API keys: OpenAI, Pinecone, a Copernicus Data Space OAuth client, and Langfuse (public and secret key).
- Documents already indexed in the Pinecone index `fieldoracle` (see "Index the documents" below). The index is shared by local and deployed runs.

### Steps
1. Sign in at <https://render.com> and connect your GitHub account.
2. **New → Blueprint**, then pick the fork. Render reads `render.yaml`:
   - one `web` service called `agrivibe`, `runtime: docker`, `plan: free`, region Singapore;
   - `dockerfilePath: ./deploy/render/Dockerfile` and `dockerContext: .` (the repository root).
3. Render asks for the secret values. Paste each value only, with no quotes or spaces:

   | Variable | Where to get it |
   |---|---|
   | `OPENAI_API_KEY` | platform.openai.com → API keys |
   | `PINECONE_API_KEY` | app.pinecone.io → API keys |
   | `COPERNICUS_CLIENT_ID` / `COPERNICUS_CLIENT_SECRET` | dataspace.copernicus.eu → User settings → OAuth clients |
   | `LANGFUSE_PUBLIC_KEY` / `LANGFUSE_SECRET_KEY` | cloud.langfuse.com → project → Settings → API keys |

   These are set in `render.yaml` and don't need entering: `LANGFUSE_BASE_URL=https://cloud.langfuse.com`, `LANGFUSE_ENVIRONMENT=production`, `MODERATION=true`.
4. Click **Apply**. The first build takes about 10 minutes. The log shows:
   ```
   start.sh: FieldSat is up
   start.sh: backend is up
   ```
   Then Gradio starts on `$PORT`. The public URL is `https://agrivibe-xxxx.onrender.com`.
5. **Check it:** ask "When do the 2026 fertiliser subsidy claims close?" and confirm a cited answer and a new trace in Langfuse with environment `production`.

`autoDeploy: true` redeploys automatically on every push to `main`.

### Index the documents (once per Pinecone index)
With the stack running locally (`docker compose up -d`):
```bash
docker compose cp backend/samples backend:/tmp/samples
docker compose cp backend/scripts/index_samples.py backend:/tmp/index_samples.py
docker compose exec backend python /tmp/index_samples.py
```
To add the Case 3 poisoned leaflet, used by the indirect-injection tests and golden items:
```bash
docker compose cp backend/corpus_attack backend:/tmp/corpus_attack
docker compose exec backend python /tmp/index_samples.py /tmp/corpus_attack poisoned_urea_leaflet.pdf=cultivation_guide
```

### Limits of the free tier
- **512 MB RAM.** Measured idle: FieldSat ≈ 85 MB, frontend ≈ 145 MB, backend ≈ 185 MB. `MALLOC_ARENA_MAX=2` keeps the processes small.
- **Sleeps after 15 minutes without traffic.** The next visit takes about a minute while the three services start again. Conversation memory (`InMemorySaver`) is lost on restart; saved farms come back when the farmer names the field again.
- **0.1 CPU.** Answers are slower than locally, but most of the time is spent waiting on OpenAI.
- **Keep-awake ping.** A cron-job.org job sends a GET to the frontend every 10 minutes, so the service doesn't sleep before assessment. Loading the page only checks the backend's `/health`, so it costs no OpenAI tokens. (A HEAD-based monitor such as UptimeRobot's default reports "down", because Gradio answers GET only.)
- **Model setting.** `CHAT_MODEL=openai:gpt-6-luna` is set in Render's environment (see the model change in [evaluation.md](evaluation.md)).

---

## B. Deploy with Docker Compose on a virtual server (EC2 or any VM)

1. Start an Ubuntu VM. Open only the frontend port (7860, or 80 behind a reverse proxy), plus SSH restricted to your IP.
2. Install Docker and Compose v2, then clone the fork.
3. Create `.env` on the server (never commit it):
   ```bash
   cp .env.example .env
   nano .env   # OPENAI_API_KEY, PINECONE_API_KEY, COPERNICUS_*, LANGFUSE_*, MODERATION=true
   ```
4. Run it:
   ```bash
   docker compose up -d --build
   docker compose ps   # backend and fieldsat healthy, only frontend shows a published port
   ```
5. If a reverse proxy sits in front, set its read timeout to at least 180 seconds. A decision question can take two minutes.

---

## Cost control
| Item | Setting |
|---|---|
| OpenAI | A monthly spending limit on the project key (platform.openai.com → Limits). This is the only service that costs money. |
| Render | Free plan, no card on file, so it cannot bill. |
| Pinecone, Langfuse, Copernicus | Free tiers. |
| AWS budget alert | Not applicable: no AWS account (see above). |

### Tear-down after assessment
1. Render → `agrivibe` → Settings → **Delete service**.
2. Revoke the OpenAI key used by the deployment, and the Langfuse key pair.
3. Optionally delete the Pinecone index `fieldoracle`.
