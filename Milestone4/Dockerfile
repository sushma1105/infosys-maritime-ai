# syntax=docker/dockerfile:1.6
# FreightQuote AI: one image for every hardware tier. FULL / LITE / OFF is decided at start-up (entrypoint.sh -> app/ai_mode.py).
#
#   GPU or any machine : docker compose up --build            (CUDA build of torch, ~9 GB image, works on CPU too)
#   CPU-only, small    : docker compose build --build-arg TORCH_INDEX=https://download.pytorch.org/whl/cpu   (~3 GB image)
#   RTX 50-series      : --build-arg TORCH_INDEX=https://download.pytorch.org/whl/cu128

ARG PYTHON_VERSION=3.11

# ------------------------------------------------------------------ builder: compilers live only here
FROM python:${PYTHON_VERSION}-slim AS builder
ARG TORCH_INDEX=https://download.pytorch.org/whl/cu124
ARG INSTALL_PROPHET=0
ENV PIP_NO_CACHE_DIR=1 PIP_DISABLE_PIP_VERSION_CHECK=1
RUN apt-get update \
 && apt-get install -y --no-install-recommends build-essential cmake git \
 && rm -rf /var/lib/apt/lists/*
RUN python -m venv /opt/venv
ENV PATH="/opt/venv/bin:${PATH}"

# torch first, from the index that matches this build (it bundles the CUDA runtime, the host only needs the NVIDIA driver)
RUN pip install torch --index-url ${TORCH_INDEX}
COPY requirements.txt /tmp/requirements.txt
# the extra index only serves prebuilt llama-cpp-python CPU wheels; pip compiles from source if none matches this platform
RUN pip install -r /tmp/requirements.txt --extra-index-url https://abetlen.github.io/llama-cpp-python/whl/cpu
RUN if [ "${INSTALL_PROPHET}" = "1" ]; then pip install prophet; fi

# ------------------------------------------------------------------ runtime
FROM python:${PYTHON_VERSION}-slim AS runtime
# tzdata: the app runs on India Standard Time (TZ=Asia/Kolkata); without it the clock silently falls back to UTC
# libgomp1: OpenMP runtime used by llama.cpp / torch on CPU
RUN apt-get update \
 && apt-get install -y --no-install-recommends tzdata libgomp1 tini \
 && rm -rf /var/lib/apt/lists/*
COPY --from=builder /opt/venv /opt/venv

ENV PATH="/opt/venv/bin:${PATH}" \
    PYTHONUNBUFFERED=1 PYTHONDONTWRITEBYTECODE=1 \
    TZ=Asia/Kolkata \
    APP_KIND=Freight \
    APP_DATA_DIR=/data \
    HF_HOME=/models/hf \
    HF_HUB_ENABLE_HF_TRANSFER=1 \
    TOKENIZERS_PARALLELISM=false \
    MPLBACKEND=Agg MPLCONFIGDIR=/tmp/mpl \
    PORT=8000

# non-root user; /data (SQLite database + RAG chunk store) and /models (downloaded weights) are volumes
RUN useradd --create-home --uid 1000 app \
 && mkdir -p /app /data /models/hf /kb \
 && chown -R app:app /app /data /models /kb
WORKDIR /app
COPY --chown=app:app app/ /app/
COPY --chown=app:app entrypoint.sh /entrypoint.sh
RUN sed -i 's/\r$//' /entrypoint.sh && chmod +x /entrypoint.sh && python -m compileall -q /app >/dev/null

USER app
VOLUME ["/data", "/models"]
EXPOSE 8000
HEALTHCHECK --interval=30s --timeout=8s --start-period=120s --retries=5 \
  CMD python -c "import os,urllib.request as u; u.urlopen('http://127.0.0.1:%s/api/health' % os.environ.get('PORT','8000'), timeout=6)" || exit 1

ENTRYPOINT ["/usr/bin/tini", "--", "/entrypoint.sh"]
CMD ["serve"]
