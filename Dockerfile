# Scream P100 container for two NVIDIA Tesla P100 16 GB cards (sm_60).
#
# Build (from the repository root):
#   docker build -t scream-p100:latest .
#
# The q4e engine is compiled here against CUDA 12.4 (the last CUDA toolkit line that targets sm_60),
# with gcc 11 from Ubuntu 22.04. At runtime the NVIDIA container runtime supplies the host driver.
FROM nvidia/cuda:12.4.1-devel-ubuntu22.04

ENV DEBIAN_FRONTEND=noninteractive \
    PYTHONUNBUFFERED=1 \
    PYTHONDONTWRITEBYTECODE=1 \
    PIP_NO_CACHE_DIR=1 \
    CUDA_HOME=/usr/local/cuda \
    PATH=/usr/local/cuda/bin:${PATH} \
    LD_LIBRARY_PATH=/usr/local/cuda/lib64:${LD_LIBRARY_PATH}

RUN apt-get update && apt-get install -y --no-install-recommends \
        ca-certificates \
        git \
        curl \
        python3 \
        python3-venv \
        python3-pip \
        python3-dev \
        cmake \
        build-essential \
        g++ \
        gcc \
        pkg-config \
        libssl-dev \
        numactl \
    && rm -rf /var/lib/apt/lists/* \
    && python3 -m pip install --no-cache-dir --upgrade pip setuptools wheel

WORKDIR /app/Scream-P100
COPY . .

# q4e, the default engine for Qwen4-35B-A3B. This is the long step (6-10 minutes, ~3 GB RAM at build time).
RUN bash engine-q4e/build.sh \
    && test -x engine-q4e/build/q4e

COPY docker/entrypoint.sh /usr/local/bin/scream-entrypoint
RUN chmod +x /usr/local/bin/scream-entrypoint

ENV SCREAM_MODEL=qwen4_35b \
    SCREAM_QUANT=q4_k_xl \
    SCREAM_PROFILE=profile.json

VOLUME ["/data"]
EXPOSE 8080

ENTRYPOINT ["/usr/local/bin/scream-entrypoint"]
