#!/usr/bin/env bash
# FreightQuote AI container entrypoint.
#   serve (default)  decide the AI mode, then start the web server (it starts the background worker itself)
#   ai-mode          print the FULL / LITE / OFF decision for this machine and exit
#   selftest         run the smoke test against a running app:  docker compose exec app /entrypoint.sh selftest
#   anything else    executed as given (e.g. `bash`, `python ...`)
set -euo pipefail
cd /app
log() { echo "[entrypoint] $*" >&2; }

cmd="${1:-serve}"
case "$cmd" in
  ai-mode)  exec python ai_mode.py ;;
  selftest) shift; exec python selftest.py "${1:-http://127.0.0.1:${PORT:-8000}}" "${2:-${ADMIN_EMAIL_ID:-admin@infosys.com}}" "${3:-${ADMIN_PASSWORD:-Admin@123}}" ;;
  serve)    ;;
  *)        exec "$@" ;;
esac

# compose passes unset variables as empty strings; the app treats "" and "unset" the same, but the Hugging Face libraries do not
for v in HF_TOKEN HUGGINGFACE_TOKEN LLM_MODEL JWT_SECRET_KEY ADMIN_PASSWORD INGEST_KEY METRICS_TOKEN KB_DRIVE_DIR; do
  if [ -z "${!v:-}" ]; then unset "$v"; fi
done

# ---- storage: the SQLite database, the RAG chunk store and the generated secrets live here
for d in "$APP_DATA_DIR" "$HF_HOME"; do
  mkdir -p "$d" 2>/dev/null || true
  if [ ! -w "$d" ]; then
    log "ERROR: $d is not writable by uid $(id -u). If you bind-mounted a host folder, run: sudo chown -R 1000:1000 <folder>"
    exit 1
  fi
done

# ---- API key for POST /ingest/<table>: use INGEST_KEY if given, else create one once and keep it
if [ -z "${INGEST_KEY:-}" ]; then
  keyfile="$APP_DATA_DIR/.ingest_key"
  if [ ! -s "$keyfile" ]; then
    ( umask 077; python -c "import secrets; print(secrets.token_urlsafe(18))" > "$keyfile" )
    log "generated a new INGEST_KEY (stored in $keyfile)"
  fi
  INGEST_KEY="$(cat "$keyfile")"; export INGEST_KEY
fi

# ---- AI mode: FULL / LITE / OFF from the hardware this container can see (override with AI_MODE=auto|full|lite|off)
eval "$(python ai_mode.py --export)"      # exports AI_MODE_RESOLVED + AI_PLAN, prints the banner to the log

if [ "${AI_MODE_RESOLVED}" = "OFF" ]; then
  log "AI models will not be downloaded or loaded; the app starts in seconds."
else
  log "first start downloads the model weights into the 'hf_cache' volume (a few GB); the app is usable while that runs."
fi
log "database: $APP_DATA_DIR | models: $HF_HOME | port: ${PORT:-8000} | demo mode: ${DEMO_MODE:-1}"

# ---- one process runs the web server + model threads; the worker (simulator, agents, digest) is started by the server
exec uvicorn server:app --host 0.0.0.0 --port "${PORT:-8000}" --log-level "${LOG_LEVEL:-warning}" --proxy-headers --forwarded-allow-ips='*'
