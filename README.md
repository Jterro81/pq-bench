# PQ-Bench: post-quantum benchmarks as a one-click Nosana job

**Pitch:** A one-click Nosana job template that benchmarks NIST post-quantum algorithms (ML-KEM and ML-DSA) against today's classical crypto, and ends with a SHA-256 fingerprint of the results that can be anchored publicly later. Version 0.2.0 adds a GPU track that times batched ML-KEM-768 and ML-DSA-65 with NVIDIA cuPQC-PK on the same host.

Image: `docker.io/josiahterrones/pq-bench:0.2.0` (linux/amd64). Source: https://github.com/Jterro81/pq-bench

## Why

Banks, browsers and blockchains are moving to post-quantum algorithms (NIST FIPS 203 ML-KEM, FIPS 204 ML-DSA). Teams need to know what that costs on real hardware. PQ-Bench answers it with a reproducible container anyone can run on a rented GPU host in minutes, for pennies.

## What it measures

CPU track (liboqs, single thread):

- ML-KEM-512/768/1024: keygen, encaps, decaps
- ML-DSA-44/65/87: keygen, sign, verify
- Classical baselines: X25519, Ed25519, ECDSA secp256k1
- Key, ciphertext and signature sizes
- Correctness checks before timing (shared secrets match, signatures verify)

GPU track (NVIDIA cuPQC-PK 0.6.0, when `/app/pqbench-gpu` is present and a compatible GPU is visible):

- Batched ML-KEM-768 keygen, encaps, decaps
- Batched ML-DSA-65 keygen, sign, verify
- Throughput (ops/sec) at batch sizes 1, 32, 128, 512, and 2048 (larger sizes are skipped on out-of-memory)
- nvidia-smi / CUDA device info
- Correctness checks (shared secrets match; signatures verify)

Output: `results.json`, `results.sha256`, `report.md`, `report.html`, and `gpu.json` when the GPU track ran. The hash covers the canonical JSON of the `payload` object, including GPU results when they are present. Check it with `python3 pqbench.py --verify results/results.json`.

## Honest scope

- The liboqs numbers are **CPU** numbers. A Nosana GPU host is used as the machine and the public, verifiable job record for both tracks.
- The GPU numbers are from NVIDIA cuPQC-PK, not from liboqs. They are kernel-only throughput with buffers already on the device (no host memcpy in the timed region).
- The GPU binary is compiled for SM 8.6 (RTX 3060 / 3060 Ti). cuPQC 0.6.0 requires compute capability 8.0 or newer and CUDA 12.8+.
- PQ-Bench is not sponsored or endorsed by NVIDIA.
- A hash proves a results file is unchanged. It does not prove another machine would get the same timings.

## Files

| File | Purpose |
|---|---|
| `pqbench.py` | CPU benchmark, optional GPU merge, report, hash, `--verify` |
| `gpu/pqbench_gpu.cu` | GPU benchmark source (cuPQC-PK) |
| `gpu/Makefile` | Builds `pqbench-gpu` against a local cuPQC SDK tree |
| `Dockerfile` | Multi-stage CUDA 12.8 image: liboqs + statically linked `pqbench-gpu` |
| `nosana-job.json` | Nosana job definition (`container/run`) for image `0.2.0` |
| `NOTICE` | NVIDIA cuPQC license terms and redistribution notes |
| `results/` | Saved local or Nosana runs |

## Run locally (CPU)

```sh
python3 -m venv .venv && . .venv/bin/activate
pip install -r requirements.txt cmake ninja
git clone --depth 1 --branch 0.16.0 https://github.com/open-quantum-safe/liboqs.git /tmp/liboqs
cmake -GNinja -S /tmp/liboqs -B /tmp/liboqs/build -DBUILD_SHARED_LIBS=ON -DOQS_BUILD_ONLY_LIB=ON \
  -DOQS_USE_OPENSSL=OFF -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX=$PWD/.oqs
cmake --build /tmp/liboqs/build -j && cmake --install /tmp/liboqs/build
./run-local.sh            # 2000 iterations per op, writes results/
```

The GPU track is built in Docker (it needs `nvcc` and the cuPQC SDK). To build the GPU binary on a CUDA 12.8+ machine:

```sh
# SDK is not in git. Public tarball, no NVIDIA developer login:
curl -fsSL -o /tmp/cupqc.tgz \
  https://developer.download.nvidia.com/compute/cupqc/redist/cupqc/cupqc-sdk-0.6.0-x86_64.tar.gz
echo "8026ac00d81130180d2ff0afb3eb9bce852b76cc6a02141f9e45b799a17ae571  /tmp/cupqc.tgz" | sha256sum -c
tar -C /opt -xzf /tmp/cupqc.tgz
make -C gpu CUPQC_SDK_DIR=/opt/cupqc-sdk-0.6.0-x86_64
PQB_GPU_BIN=gpu/pqbench-gpu python3 pqbench.py
```

## Run on Nosana

Use `docker.io/josiahterrones/pq-bench:0.2.0` with `nosana-job.json` (timeout must be at least 3600 seconds on the Jobs API). Save the public job URL from Nosana Explore and the `results.sha256` printed in the job log.

Job format follows the [Nosana job definition schema](https://learn.nosana.com/deployments/jobs/job-definition/schema.html).

## License

PQ-Bench source is MIT, see [LICENSE](LICENSE). Copyright (c) 2026 Josiah Terrones.

liboqs and liboqs-python are MIT. `cryptography` is Apache-2.0/BSD.

The NVIDIA cuPQC SDK is licensed under the NVIDIA Software License Agreement for NVIDIA Math Libraries SDKs, not MIT. It is downloaded at Docker build time and statically linked into `pqbench-gpu`; the raw SDK is not stored in this repository or shipped unpackaged in the image. See [NOTICE](NOTICE).
