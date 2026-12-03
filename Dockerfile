# PQ-Bench 0.2.0: CPU track (liboqs 0.16.0) + GPU track (NVIDIA cuPQC-PK 0.6.0).
# Built for Nosana nvidia-3060 hosts (driver 580, SM 8.6). CUDA 12.8 user-mode
# libraries in this image are compatible with a 580 host driver.
#
# The cuPQC SDK tarball is downloaded only at image *build* time and statically
# linked into /app/pqbench-gpu. The final image does not ship the raw SDK.
# See NOTICE for the NVIDIA license terms.

FROM nvidia/cuda:12.8.1-devel-ubuntu22.04 AS build

ARG LIBOQS_TAG=0.16.0
ARG CUPQC_URL=https://developer.download.nvidia.com/compute/cupqc/redist/cupqc/cupqc-sdk-0.6.0-x86_64.tar.gz
ARG CUPQC_SHA256=8026ac00d81130180d2ff0afb3eb9bce852b76cc6a02141f9e45b799a17ae571

ENV DEBIAN_FRONTEND=noninteractive
RUN apt-get update && apt-get install -y --no-install-recommends \
      build-essential cmake ninja-build git ca-certificates curl \
    && rm -rf /var/lib/apt/lists/*

# GPU binary first so a CUDA/link error fails fast (liboqs below takes minutes).
RUN curl -fsSL -o /tmp/cupqc.tgz "${CUPQC_URL}" \
 && echo "${CUPQC_SHA256}  /tmp/cupqc.tgz" | sha256sum -c - \
 && mkdir -p /opt && tar -C /opt -xzf /tmp/cupqc.tgz \
 && rm -f /tmp/cupqc.tgz

WORKDIR /src/gpu
COPY gpu/pqbench_gpu.cu gpu/Makefile ./
ENV CUPQC_SDK_DIR=/opt/cupqc-sdk-0.6.0-x86_64
RUN make -j"$(nproc)"

# liboqs (CPU)
RUN git clone --depth 1 --branch ${LIBOQS_TAG} https://github.com/open-quantum-safe/liboqs.git /liboqs \
 && cmake -GNinja -S /liboqs -B /liboqs/build -DBUILD_SHARED_LIBS=ON -DOQS_BUILD_ONLY_LIB=ON \
      -DOQS_USE_OPENSSL=OFF -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX=/opt/oqs \
 && cmake --build /liboqs/build -j"$(nproc)" && cmake --install /liboqs/build

FROM nvidia/cuda:12.8.1-runtime-ubuntu22.04

ENV DEBIAN_FRONTEND=noninteractive
RUN apt-get update && apt-get install -y --no-install-recommends \
      python3 python3-pip python3-venv ca-certificates \
    && rm -rf /var/lib/apt/lists/*

COPY --from=build /opt/oqs /opt/oqs
COPY --from=build /src/gpu/pqbench-gpu /app/pqbench-gpu
RUN chmod +x /app/pqbench-gpu
ENV OQS_INSTALL_PATH=/opt/oqs \
    LD_LIBRARY_PATH=/opt/oqs/lib \
    PYTHONUNBUFFERED=1 \
    PQB_OUT=/app/results \
    PQB_GPU_BIN=/app/pqbench-gpu

COPY requirements.txt /tmp/requirements.txt
RUN pip install --no-cache-dir -r /tmp/requirements.txt

WORKDIR /app
COPY pqbench.py NOTICE LICENSE README.md ./
# The stub is kept only as a historical note; the real GPU track is pqbench-gpu.
COPY gpu_cupqc_stub.py ./

CMD ["sh", "-c", "python3 pqbench.py && echo ---- && cat results/results.sha256 && echo ---- && cat results/report.md"]
