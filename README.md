# PQ-Bench: post-quantum benchmarks as a one-click Nosana job

**Pitch:** A one-click Nosana job template that benchmarks NIST post-quantum algorithms (ML-KEM and ML-DSA) against today's classical crypto, and ends with a SHA-256 fingerprint of the results that can be anchored publicly later.

Status: **local build, not deployed.** No image has been built or pushed, no Nosana job has been posted, no accounts were created.

## Why

Banks, browsers and blockchains are moving to post-quantum algorithms (NIST FIPS 203 ML-KEM, FIPS 204 ML-DSA). Teams need to know what that costs on real hardware. PQ-Bench answers it with a reproducible container anyone can run on a rented GPU host in minutes, for pennies.

## What it measures

- ML-KEM-512/768/1024: keygen, encaps, decaps
- ML-DSA-44/65/87: keygen, sign, verify
- Classical baselines: X25519, Ed25519, ECDSA secp256k1
- Key, ciphertext and signature sizes
- Correctness checks before timing (shared secrets match, signatures verify)

Output: `results.json`, `results.sha256`, `report.md`, `report.html`. The hash covers the canonical JSON of the `payload` object. Check it with `python3 pqbench.py --verify results/results.json`.

## Honest scope

- liboqs runs on the **CPU**. A Nosana GPU host is used as the machine and the public, verifiable job record; the numbers are CPU numbers and the report says so.
- The GPU angle is stubbed in `gpu_cupqc_stub.py` (NVIDIA cuPQC-PK). See the file for why: CUDA toolchain, a license that is not open source, and an SDK download we have not done.
- A hash proves a results file is unchanged. It does not prove another machine would get the same timings.

## Files

| File | Purpose |
|---|---|
| `pqbench.py` | benchmark, report, hash, `--verify` |
| `Dockerfile` | liboqs 0.16.0 built from source + liboqs-python 0.16.0.2 (untested: Docker is not installed on the box) |
| `nosana-job.json` | Nosana job definition (`container/run`), image name is a placeholder |
| `gpu_cupqc_stub.py` | documented stub for the GPU track |
| `run-local.sh` | run without Docker |
| `results/` | the local box run (CPU) |

## Run locally

```sh
python3 -m venv .venv && . .venv/bin/activate
pip install -r requirements.txt cmake ninja
git clone --depth 1 --branch 0.16.0 https://github.com/open-quantum-safe/liboqs.git /tmp/liboqs
cmake -GNinja -S /tmp/liboqs -B /tmp/liboqs/build -DBUILD_SHARED_LIBS=ON -DOQS_BUILD_ONLY_LIB=ON \
  -DOQS_USE_OPENSSL=OFF -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX=$PWD/.oqs
cmake --build /tmp/liboqs/build -j && cmake --install /tmp/liboqs/build
./run-local.sh            # 2000 iterations per op, writes results/
```

## Run on Nosana (later, needs approval)

1. Build and push the image under an account Josiah approves, then put the image name in `nosana-job.json`.
2. Post the job with the Nosana dashboard or CLI. Set a short timeout and stop the job when done (the default deployment strategy can run until credits are gone).
3. Save the public job URL from Nosana Explore and the `results.sha256` printed in the job log.

Job format follows the [Nosana job definition schema](https://learn.nosana.com/deployments/jobs/job-definition/schema.html).

## License

Code: MIT (proposed). liboqs is MIT; liboqs-python is MIT; `cryptography` is Apache-2.0/BSD.

## License

MIT, see [LICENSE](LICENSE). Source: https://github.com/Jterro81/pq-bench
