#!/usr/bin/env bash
# Starts the three AgriVibe services in one container (Render free tier), in the order
# compose.yaml uses: FieldSat, then the backend once FieldSat accepts connections, then the
# frontend once the backend's /health answers. If any of them stops, the script exits, so
# Render restarts the whole container.
set -euo pipefail

OPT="${AGRIVIBE_OPT:-/opt}"       # where the three virtual environments live
PORT="${PORT:-10000}"             # Render sets PORT; the frontend is the only service on it
PY="$OPT/frontend/.venv/bin/python"

trap 'kill $(jobs -p) 2>/dev/null || true' EXIT

wait_for() {  # wait_for <name> <pid> <python check> <seconds>
  local name=$1 pid=$2 check=$3 limit=$4
  for _ in $(seq "$limit"); do
    if "$PY" -c "$check" 2>/dev/null; then echo "start.sh: $name is up"; return 0; fi
    if ! kill -0 "$pid" 2>/dev/null; then echo "start.sh: $name crashed while starting (see the lines above)" >&2; exit 1; fi
    sleep 1
  done
  echo "start.sh: $name did not start within ${limit}s" >&2
  exit 1
}

"$OPT/fieldsat/.venv/bin/uvicorn" fieldsat.asgi:app --host 127.0.0.1 --port 8001 --workers 1 &
wait_for FieldSat $! "import socket; socket.create_connection(('127.0.0.1', 8001), 2)" 180

"$OPT/backend/.venv/bin/uvicorn" agrivibe.main:app --host 127.0.0.1 --port 8000 --workers 1 &
wait_for backend $! "import urllib.request; urllib.request.urlopen('http://127.0.0.1:8000/health', timeout=2)" 300

cd "$OPT/frontend"
GRADIO_SERVER_NAME=0.0.0.0 GRADIO_SERVER_PORT="$PORT" "$PY" app.py &

# Exit as soon as any service exits, with its exit code.
wait -n
status=$?
echo "start.sh: a service stopped (exit $status); exiting so Render restarts the container" >&2
exit "$status"
