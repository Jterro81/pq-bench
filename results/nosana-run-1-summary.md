# PQ-Bench Nosana run 1

Live Jobs API test on 2026-12-03. One job only. Nothing was published, pushed, or added to the article or site.

## Job

| Item | Value | Source / time |
|---|---|---|
| Status | COMPLETED, jobStatus `success`, exit code 0 | Nosana Jobs API `jobs.get`, last checked 12:24:33 PM CST |
| Job ID | `DPbpqtfj9JVEr2CQF9UNcBSaJqaC423CSKGom1SVbJa3` | `jobs.list` at 12:21:08 PM CST |
| Explorer | https://explore.nosana.com/jobs/DPbpqtfj9JVEr2CQF9UNcBSaJqaC423CSKGom1SVbJa3 | Nosana Explore URL pattern |
| Market | nvidia-3060 (`7AtiXMSH6R1jjBxrcYjehCkkSF7zvYWte63gwEDBcGHq`) | Listed to this market; job record agrees |
| Node / host | `F5Hi9TEU3HGqu7gGMWfsFge5aq4ujFBYLyPKZNGKJdHN` | Jobs API, from first poll at 12:21:08 PM CST |
| Host CPU | Intel Core i5-6500 @ 3.20 GHz, 4 logical CPUs, Linux 6.8.0-147-generic | PQ-Bench `report.md` from job stdout |
| GPU (`nvidia-smi -L`) | NVIDIA GeForce RTX 3060 Ti, 8192 MiB, driver 580.178.04, UUID `GPU-fd8475b9-d016-0e93-1f56-6092ddea8cee` | Job stdout + report.md |
| Image | `docker.io/josiahterrones/pq-bench:0.1.0` | Job definition pinned to IPFS `QmX6Wph5pPQb33QwoSik22ZBbrKDLinLP8Vh8o1iGVbDqB` |
| Result CID | `QmTb1fdztaW5efouJUn5YDBQaXv6rLJG4MxwNuzyow26gi` | Jobs API `ipfsResult` |
| Start | 12:21:07 PM CST (2026-12-03 18:21:07 UTC) | Jobs API `timeStart` 1796322067 |
| End | 12:21:42 PM CST (2026-12-03 18:21:42 UTC) | Jobs API `timeEnd` 1796322102 |
| Duration (on-chain job) | 35 seconds | `timeEnd - timeStart` |
| Duration (container) | 15.715 seconds | Result `opStates[0]` start/end (18:21:17.142–18:21:32.857 UTC) |
| SHA-256 of results payload | `de9ceafb5c8ad0fb318840411153772bf93244838a5542aeb8e0ae1c23ae6314` | Job stdout and report.md |

A 4060 fallback was not used. The 3060 job was picked up immediately.

## Cost and credits

All credit figures are live from the Nosana Credits API (`@nosana/kit` 2.25.0). OpenAPI describes `assignedCredits` as USD cents, but a live $1.00 card purchase arrived as `assignedCredits: 1` and job amounts use `amountUsd` in dollars. Treat balance fields as USD dollars.

| When | Assigned | Reserved | Settled | Notes |
|---|---:|---:|---:|---|
| 12:21:06 PM CST (before list) | $1.00 | $0.00 | $0.00 | Starting balance |
| 12:21:07–12:21:08 PM CST (list) | — | $0.044 reserved | — | List response `costUSD: 0.044`, `creditsUsed: 44` (cents in that field only). Under the $0.20 cap. |
| 12:21:55 PM CST (just after COMPLETED) | $1.00 | $0.044 | $0.00 | Reservation not yet settled |
| 12:24:33 PM CST (after refund) | $1.00 | $0.00 | $0.01 | `job_debit` $0.044 at 12:21:07 PM CST; `job_refund` $0.034 at 12:23:00 PM CST |

**Net cost of this run: $0.010** (live, Credits API transactions, checked 12:24:33 PM CST).

Assigned stayed at $1.00 after settlement. Inferred remaining spendable is assigned − reserved − settled = **$0.99**. That subtraction is inferred from the three fields; the API does not return a field named "remaining."

## Did the GPU actually run the crypto?

No. The host has a visible RTX 3060 Ti, and `nvidia-smi -L` printed it, but **liboqs 0.16.0 ran on the CPU**. The job's own report says: "These are CPU results from liboqs; GPU-accelerated PQC (NVIDIA cuPQC) is a separate, not-yet-run track." Same as the box run.

## Headline numbers vs the box CPU run

Both runs: liboqs 0.16.0, liboqs-python 0.16.0.2, 2000 iterations, warmup 100, single-thread median microseconds per operation (lower is better).

Box CPU run (from `pq-bench/results/report.md`): started 2026-12-03 16:36:49 UTC on an Intel Xeon (8 logical CPUs). SHA `ea5c567469146234893789b4686a6afd5fe04605bc2252bbea72fe69d696199f`. Python 3.13.5. No GPU visible.

Nosana host: Intel Core i5-6500 @ 3.20 GHz (4 logical CPUs), Python 3.12.16, SHA `de9ceafb…6314`. The hashes differ because each run has its own timings and payload; that is expected.

### Key encapsulation (ML-KEM), µs

| Algorithm | Nosana keygen / encaps / decaps | Box keygen / encaps / decaps |
|---|---:|---:|
| ML-KEM-512 | 13.1 / 15.6 / 15.6 | 5.3 / 6.5 / 7.2 |
| ML-KEM-768 | 18.8 / 20.9 / 22.2 | 7.9 / 8.8 / 10.3 |
| ML-KEM-1024 | 24.4 / 27.6 / 29.7 | 10.2 / 11.6 / 13.8 |
| X25519 (classical) | 39.1 / 49.0 (DH) / 49.0 (DH) | 29.2 / 40.2 (DH) / 40.2 (DH) |

### Signatures (ML-DSA), µs

| Algorithm | Nosana keygen / sign / verify | Box keygen / sign / verify |
|---|---:|---:|
| ML-DSA-44 | 34.3 / 95.0 / 34.5 | 14.5 / 41.9 / 15.8 |
| ML-DSA-65 | 67.0 / 139.9 / 58.0 | 23.9 / 65.8 / 24.4 |
| ML-DSA-87 | 108.7 / 178.2 / 85.4 | 35.2 / 83.9 / 38.9 |
| Ed25519 (classical) | 39.7 / 38.5 / 147.2 | 36.3 / 38.7 / 89.2 |
| ECDSA-secp256k1 (classical) | 547.9 / 560.5 / 502.9 | 266.0 / 277.0 / 267.4 |

On this host the post-quantum numbers are roughly 2–3× slower than the box Xeon, which matches a 4-core i5-6500 vs the box's 8-thread Xeon. The GPU being present did not speed up liboqs.

## Files

- `/workspace/side-projects/nosana-competition/pq-bench/results/nosana-run-1-summary.md` (this file)
- `/workspace/side-projects/nosana-competition/pq-bench/results/nosana-run-1-log.txt` (job metadata + full stdout, including report.md)
- `/workspace/side-projects/nosana-competition/pq-bench/results/nosana-run-1-result.json` (raw `jobs.list` payload, final job record, and full `ipfsResult`)

The first write of the log file stringified log objects as `[object Object]`. That file was rewritten at 12:22 PM CST from the raw `ipfsResult` already saved in the JSON, so the stdout above is the real job output.

## Notes

- Repo `nosana-job.json` was left unchanged. The runner used a copy with `meta.trigger: "api"` and the requested `cmd` array.
- API key `pq-bench-box` was loaded into `NOSANA_API_KEY` only in the process environment, never printed or committed. `.secrets/` is in `/workspace/side-projects/nosana-competition/.gitignore`.
- No second job was listed. Nothing was published or pushed.
