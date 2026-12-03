# PQ-Bench: liboqs 0.16.0 + liboqs-python, CPU benchmark of ML-KEM / ML-DSA vs classical.
# NOT BUILT YET: Docker is not installed on the box, and no image has been pushed anywhere.
FROM debian:bookworm-slim AS build
ARG LIBOQS_TAG=0.16.0
RUN apt-get update && apt-get install -y --no-install-recommends \
      build-essential cmake ninja-build git ca-certificates && rm -rf /var/lib/apt/lists/*
RUN git clone --depth 1 --branch ${LIBOQS_TAG} https://github.com/open-quantum-safe/liboqs.git /src \
 && cmake -GNinja -S /src -B /src/build -DBUILD_SHARED_LIBS=ON -DOQS_BUILD_ONLY_LIB=ON \
      -DOQS_USE_OPENSSL=OFF -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX=/opt/oqs \
 && cmake --build /src/build -j"$(nproc)" && cmake --install /src/build

FROM python:3.12-slim-bookworm
COPY --from=build /opt/oqs /opt/oqs
ENV OQS_INSTALL_PATH=/opt/oqs LD_LIBRARY_PATH=/opt/oqs/lib PYTHONUNBUFFERED=1
COPY requirements.txt /tmp/requirements.txt
RUN pip install --no-cache-dir -r /tmp/requirements.txt
WORKDIR /app
COPY pqbench.py gpu_cupqc_stub.py ./
ENV PQB_OUT=/app/results
CMD ["sh", "-c", "python pqbench.py && echo ---- && cat results/results.sha256 && echo ---- && cat results/report.md"]
