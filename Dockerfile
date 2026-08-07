# Multi-arch Dockerfile for Typst MCP (ARM64 & AMD64)

# Stage 1: Build Typst Documentation from Rust source
FROM rustlang/rust:nightly-slim AS docs-builder

RUN apt-get update && apt-get install -y --no-install-recommends \
    pkg-config \
    libssl-dev \
    ca-certificates \
    git \
    && apt-get clean \
    && rm -rf /var/lib/apt/lists/*

RUN git clone --depth 1 --branch v0.12.0 https://github.com/typst/typst.git /tmp/typst && \
    cd /tmp/typst && \
    mkdir -p /usr/local/share/typst-docs && \
    cargo run --package typst-docs -- --assets-dir /usr/local/share/typst-docs --out-file /usr/local/share/typst-docs/main.json && \
    rm -rf /tmp/typst

# Stage 2: Python dependencies builder
FROM python:3.12-slim AS python-builder

ENV PYTHONUNBUFFERED=1 \
    PYTHONDONTWRITEBYTECODE=1 \
    UV_CACHE_DIR=/tmp/uv-cache

RUN pip install --no-cache-dir uv

WORKDIR /app
COPY pyproject.toml uv.lock ./
RUN uv sync --frozen --no-dev

# Stage 3: Final runtime image
FROM python:3.12-slim AS runtime

ENV PYTHONUNBUFFERED=1 \
    PYTHONDONTWRITEBYTECODE=1 \
    UV_CACHE_DIR=/tmp/uv-cache

RUN apt-get update && apt-get install -y --no-install-recommends \
    pandoc \
    ca-certificates \
    curl \
    xz-utils \
    && apt-get clean \
    && rm -rf /var/lib/apt/lists/*

RUN pip install --no-cache-dir uv

# Detect architecture (aarch64 / x86_64) and download appropriate Typst binary
RUN TYPST_VERSION=$(curl -s https://api.github.com/repos/typst/typst/releases/latest | grep -o '"tag_name": "[^"]*' | cut -d'"' -f4) && \
    ARCH=$(uname -m) && \
    if [ "$ARCH" = "aarch64" ] || [ "$ARCH" = "arm64" ]; then \
        TARGET_ARCH="aarch64-unknown-linux-musl"; \
    else \
        TARGET_ARCH="x86_64-unknown-linux-musl"; \
    fi && \
    echo "Downloading Typst for architecture: ${TARGET_ARCH}" && \
    curl -L "https://github.com/typst/typst/releases/download/${TYPST_VERSION}/typst-${TARGET_ARCH}.tar.xz" | tar -xJ && \
    mv "typst-${TARGET_ARCH}/typst" /usr/local/bin/typst && \
    rm -rf "typst-${TARGET_ARCH}"

WORKDIR /app

COPY --from=python-builder /app/.venv /app/.venv
COPY --from=docs-builder /usr/local/share/typst-docs /app/typst-docs
COPY server.py ./
COPY typst-docs-json-schema.json ./

RUN useradd --create-home --shell /bin/bash typst && \
    chown -R typst:typst /app && \
    mkdir -p /tmp/uv-cache && \
    chown -R typst:typst /tmp/uv-cache

USER typst

ENTRYPOINT ["uv", "run", "python", "server.py"]
