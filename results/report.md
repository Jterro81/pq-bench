# PQ-Bench report

- Run started (UTC): `2026-12-03T16:36:49+00:00`
- Machine: Intel(R) Xeon(R) Processor (8 logical CPUs), Linux-6.12.113+-x86_64-with-glibc2.41
- GPUs visible: none (liboqs runs on CPU)
- liboqs 0.16.0, liboqs-python 0.16.0.2, Python 3.13.5
- Iterations per operation: 2000 (warmup 100)
- **SHA-256 of results payload:** `ea5c567469146234893789b4686a6afd5fe04605bc2252bbea72fe69d696199f`

All numbers are single-thread median microseconds per operation (lower is better). These are CPU results from liboqs; GPU-accelerated PQC (NVIDIA cuPQC) is a separate, not-yet-run track.

## Key encapsulation (ML-KEM)

| Algorithm | keygen µs | encaps µs | decaps µs | pubkey B | ciphertext B |
|---|---:|---:|---:|---:|---:|
| ML-KEM-512 | 5.3 | 6.5 | 7.2 | 800 | 768 |
| ML-KEM-768 | 7.9 | 8.8 | 10.3 | 1184 | 1088 |
| ML-KEM-1024 | 10.2 | 11.6 | 13.8 | 1568 | 1568 |
| X25519 (classical) | 29.2 | 40.2 (DH) | 40.2 (DH) | 32 | n/a |

## Signatures (ML-DSA)

| Algorithm | keygen µs | sign µs | verify µs | pubkey B | signature B |
|---|---:|---:|---:|---:|---:|
| ML-DSA-44 | 14.5 | 41.9 | 15.8 | 1312 | 2420 |
| ML-DSA-65 | 23.9 | 65.8 | 24.4 | 1952 | 3309 |
| ML-DSA-87 | 35.2 | 83.9 | 38.9 | 2592 | 4627 |
| Ed25519 (classical) | 36.3 | 38.7 | 89.2 | 32 | 64 |
| ECDSA-secp256k1 (classical) | 266.0 | 277.0 | 267.4 | 33 | 70 |

## How to verify

Recompute the hash: `python3 pqbench.py --verify results.json` (canonicalises the `payload` object and compares to the stored SHA-256).
Note: timings differ between machines, so the hash proves *this* file is unchanged, not that another run will match.
