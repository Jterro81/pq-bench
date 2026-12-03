# PQ-Bench Nosana run 2 (GPU track, cuPQC)

Live Jobs API run on 2026-12-03, one job only (GPU track job 1 of 3 allowed). Nothing was published, pushed, or deployed.

| Item | Value | Source / time |
|---|---|---|
| Status | COMPLETED, jobStatus `success`, container exit code 0 | Jobs API `jobs.get`, 1:21:48 PM CST |
| Job ID | `A46pFhCfJFMgTpnmD9X4gtK5Ly4E5Md212jMazo62ZCy` | `jobs.list` at 1:12:33 PM CST |
| Explorer | https://explore.nosana.com/jobs/A46pFhCfJFMgTpnmD9X4gtK5Ly4E5Md212jMazo62ZCy | Nosana Explore URL pattern |
| Market | nvidia-3060 (`7AtiXMSH6R1jjBxrcYjehCkkSF7zvYWte63gwEDBcGHq`) | list call |
| Node | `AJXjPWnmu5k6eMNC6WTdJWDKnkXjSv3uucHnRTZZbeXK` | Jobs API |
| GPU | NVIDIA GeForce RTX 3060 Ti, 8192 MiB, compute 8.6, driver 595.112.07 (CUDA 13.2 per nvidia-smi) | job stdout (`nvidia-smi`) |
| Host CPU | Intel Core i5-8600K @ 3.60 GHz, 6 logical CPUs, Python 3.10.12 | job report.md |
| Image | `docker.io/josiahterrones/pq-bench:0.2.0` (digest sha256:084202176190e15b9420afe7f8f148c58392490ed6cb2da413ca5113393ea93d, pushed 19:08:54 UTC) | Docker Hub API |
| Job definition | `gpu: true`, timeout 3600 s, fresh idempotency key, IPFS `QmeCDvfZHfVWmcBCnWK9QDSaCH4gFMUnBriqTeQLbVjXjG` | runner log |
| Result CID | `QmUyC3zVXZGzTNK4XuwUqvgHpQFdLA6YoCFQrQoQWpa3gc` | Jobs API `ipfsResult` |
| On-chain time | 1:12:33 to 1:12:49 PM CST (19:12:33 to 19:12:49 UTC), 16 s | `timeStart`/`timeEnd` |
| Container time | 6.1 s (Docker StartedAt 19:12:39.148 to FinishedAt 19:12:45.253 UTC) | result `opStates[0].diagnostics` |
| SHA-256 of results payload | `37c6a2b14922fc3c1837d19a64070d41414a7a81ee716a49fb22cbe4944a5d6d` | job stdout |

## SHA-256 chain check (same method as run 1)
The hash printed by the program (`SHA256 ...`), the line in `results/results.sha256` printed by the job, and the "SHA-256 of results payload" line inside the job's report.md are identical: `37c6a2b1...5d6d`. Verified 1:13 PM CST from the saved stdout. The full `results.json` was not printed by the job, so the hash cannot be recomputed from the log alone, only checked for agreement; the GPU numbers in the hashed payload are the same ones printed in the stdout JSON.

## Cost and credits (live, Nosana Credits API, `@nosana/kit` 2.25.0; fields are USD dollars)
| When (CST) | Assigned | Reserved | Settled | Notes |
|---|---:|---:|---:|---|
| 1:12:xx PM (before list; carried from the 12:42:27 PM check, then runner start) | $1.00 | $0.00 | $0.01 | $0.99 inferred remaining |
| 1:13:06 PM (just after completion) | $1.00 | $0.044 | $0.01 | reservation not yet refunded |
| 1:21:48 PM (after settlement) | $1.00 | $0.00 | $0.02 | settled rose by $0.01 |

**Net cost of run 2: $0.010.** Inferred remaining spendable (assigned - reserved - settled) at 1:21:48 PM CST: **$0.98**. GPU-track spend so far: $0.01 of the $0.20 cap; 1 of 3 jobs used. The refund took roughly 8 minutes to post this time (about 1.5 minutes for run 1).

## Headline GPU numbers (cuPQC 0.6.0, kernel-only throughput, 30 timed launches, 5 warmup)
ops/sec:

| Batch size | ML-KEM-768 keygen | ML-KEM-768 encaps | ML-KEM-768 decaps | ML-DSA-65 keygen | ML-DSA-65 sign | ML-DSA-65 verify |
|---:|---:|---:|---:|---:|---:|---:|
| 1 | 12,810 | 12,091 | 11,641 | 8,005 | 5,678 | 7,570 |
| 32 | 367,715 | 351,247 | 340,194 | 242,014 | 15,017 | 229,779 |
| 128 | 1,276,120 | 1,250,000 | 1,179,250 | 672,043 | 44,548 | 589,145 |
| 512 | 1,785,810 | 1,612,900 | 1,545,070 | 855,432 | 92,156 | 761,814 |
| 2048 | 2,164,210 | 1,882,300 | 1,772,880 | 1,090,220 | 112,575 | 862,081 |

Median time per batch (microseconds):

| Batch size | ML-KEM-768 keygen | ML-KEM-768 encaps | ML-KEM-768 decaps | ML-DSA-65 keygen | ML-DSA-65 sign | ML-DSA-65 verify |
|---:|---:|---:|---:|---:|---:|---:|
| 1 | 78.1 | 82.7 | 85.9 | 124.9 | 176.1 | 132.1 |
| 32 | 87.0 | 91.1 | 94.1 | 132.2 | 2,131.0 | 139.3 |
| 128 | 100.3 | 102.4 | 108.5 | 190.5 | 2,873.3 | 217.3 |
| 512 | 286.7 | 317.4 | 331.4 | 598.5 | 5,555.8 | 672.1 |
| 2048 | 946.3 | 1,088.0 | 1,155.2 | 1,878.5 | 18,192.3 | 2,375.6 |

CPU vs GPU (ops/sec; CPU = 1,000,000 / median microseconds, single thread):

| Operation | Box Xeon, 1 thread (CPU) | Nosana run 1 i5-6500, 1 thread (CPU) | Nosana run 2 i5-8600K, 1 thread (CPU) | Nosana run 2 RTX 3060 Ti, batch 2048 (GPU) | GPU vs same-host CPU |
|---|---:|---:|---:|---:|---:|
| ML-KEM-768 keygen | 126,582 | 53,191 | 71,994 | 2,164,210 | 30.1x |
| ML-KEM-768 encaps | 113,636 | 47,847 | 63,091 | 1,882,300 | 29.8x |
| ML-KEM-768 decaps | 97,087 | 45,045 | 58,038 | 1,772,880 | 30.5x |
| ML-DSA-65 keygen | 41,841 | 14,925 | 23,408 | 1,090,220 | 46.6x |
| ML-DSA-65 sign | 15,198 | 7,148 | 11,098 | 112,575 | 10.1x |
| ML-DSA-65 verify | 40,984 | 17,241 | 24,015 | 862,081 | 35.9x |

Run-2 CPU column is the in-job liboqs run on the same machine as the GPU. Box and run-1 columns use their printed median microseconds. Correctness checks passed: ML-KEM-768 32/32 shared secrets matched, ML-DSA-65 32/32 signatures verified.

## Files
- `/workspace/side-projects/nosana-competition/pq-bench/results/nosana-run-2-summary.md` (this file)
- `/workspace/side-projects/nosana-competition/pq-bench/results/nosana-run-2-log.txt` (job metadata + full stdout; the first write stringified log objects as `[object Object]` again and was rewritten from the saved `ipfsResultRaw`)
- `/workspace/side-projects/nosana-competition/pq-bench/results/nosana-run-2-result.json` (list payload, final job, full result)
- Runner: `/workspace/side-projects/nosana-competition/api-run/run-pq-bench-2.mjs` (one list, no 4060 fallback)

The API key was only in the process environment, never printed or committed.
