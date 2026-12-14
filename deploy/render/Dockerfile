# syntax=docker/dockerfile:1
# AgriVibe on Render's free tier: FieldSat, the backend and the frontend in ONE container.
# Build context: the repository root (see render.yaml).
#
# Why one container: a free Render web service can't receive private-network traffic, so the
# backend and FieldSat can't be separate private services. Here they listen on 127.0.0.1 inside
# the container, and only the Gradio frontend listens on Render's public $PORT. Same rule as
# compose.yaml: only the frontend is public.

FROM ghcr.io/astral-sh/uv:0.13.7@sha256:96f40d3904aad8d0bd010539001d36c8e2188b981e1334471a90c4a1d93bb490 AS uv

# ---- build stage: one virtual environment per service, as in the three service images ----
FROM python:3.12-slim-bookworm@sha256:935c3c5b12357a7e10caa9c1e6ca5692344d97cf229832ef584be2cec9fc03df AS build
COPY --from=uv /uv /usr/local/bin/uv
ENV UV_COMPILE_BYTECODE=1 UV_LINK_MODE=copy UV_PYTHON_DOWNLOADS=never

# FieldSat
WORKDIR /src/fieldsat
COPY fieldsat/pyproject.toml fieldsat/uv.lock fieldsat/README.md ./
COPY fieldsat/src ./src
RUN UV_PROJECT_ENVIRONMENT=/opt/fieldsat/.venv uv sync --locked --no-dev --no-editable

# Backend
WORKDIR /src/backend
COPY backend/pyproject.toml backend/uv.lock backend/README.md ./
COPY backend/src ./src
RUN UV_PROJECT_ENVIRONMENT=/opt/backend/.venv uv sync --locked --no-dev --no-editable

# Frontend (not a package: app.py runs from its folder)
WORKDIR /src/frontend
COPY frontend/pyproject.toml frontend/uv.lock ./
RUN UV_PROJECT_ENVIRONMENT=/opt/frontend/.venv uv sync --locked --no-dev

# ---- runtime stage: no uv, no source tree for the two packages ----
FROM python:3.12-slim-bookworm@sha256:935c3c5b12357a7e10caa9c1e6ca5692344d97cf229832ef584be2cec9fc03df
RUN useradd --uid 10001 --no-create-home --shell /usr/sbin/nologin app
COPY --from=build /opt /opt
WORKDIR /opt/frontend
COPY frontend/app.py frontend/settings.py ./
COPY frontend/api ./api
COPY frontend/contracts ./contracts
COPY frontend/handlers ./handlers
COPY frontend/theme ./theme
COPY deploy/render/start.sh /opt/start.sh
# MALLOC_ARENA_MAX=2: fewer malloc arenas per process, so three Python processes fit in 512 MB.
ENV PYTHONUNBUFFERED=1 HOME=/tmp MALLOC_ARENA_MAX=2 \
    GRADIO_ANALYTICS_ENABLED=False \
    AGRIVIBE_API=http://127.0.0.1:8000 AGRIVIBE_BACKEND_MODE=lesson2 AGRIVIBE_TIMEOUT=180 \
    FIELDSAT_URL=http://127.0.0.1:8001/mcp LANGFUSE_ENVIRONMENT=production
USER app
EXPOSE 10000
CMD ["bash", "/opt/start.sh"]
