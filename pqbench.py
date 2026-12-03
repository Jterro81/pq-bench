#!/usr/bin/env python3
"""PQ-Bench: time NIST post-quantum algorithms (liboqs) against classical ones.

Writes results.json (+ results.sha256), report.md and report.html.
The SHA-256 covers the canonical JSON of the "payload" object (everything
except the hash itself), so the proof-of-run can be anchored later.
"""
import argparse, hashlib, html, json, os, platform, statistics, subprocess, sys, time, warnings
from datetime import datetime, timezone

warnings.filterwarnings("ignore")
import oqs
from cryptography.hazmat.primitives.asymmetric import ec, ed25519, x25519
from cryptography.hazmat.primitives import hashes

KEMS = ["ML-KEM-512", "ML-KEM-768", "ML-KEM-1024"]
SIGS = ["ML-DSA-44", "ML-DSA-65", "ML-DSA-87"]
MSG = b"PQ-Bench test message: post-quantum signatures on Nosana GPUs"


def timeit(fn, iters, warmup):
    for _ in range(warmup):
        fn()
    samples = []
    for _ in range(iters):
        t = time.perf_counter_ns()
        fn()
        samples.append(time.perf_counter_ns() - t)
    samples.sort()
    us = [s / 1000 for s in samples]
    mean = statistics.fmean(us)
    return {
        "iterations": iters,
        "median_us": round(statistics.median(us), 2),
        "mean_us": round(mean, 2),
        "p95_us": round(us[int(0.95 * (len(us) - 1))], 2),
        "min_us": round(us[0], 2),
        "ops_per_sec": round(1_000_000 / mean, 1),
    }


def bench_kem(name, iters, warmup):
    out = {}
    with oqs.KeyEncapsulation(name) as kem:
        pub = kem.generate_keypair()
        ct, ss = kem.encap_secret(pub)
        assert kem.decap_secret(ct) == ss, f"{name} decap mismatch"  # correctness check
        out["keygen"] = timeit(kem.generate_keypair, iters, warmup)
    with oqs.KeyEncapsulation(name) as kem:
        pub = kem.generate_keypair()
        ct, _ = kem.encap_secret(pub)
        out["encaps"] = timeit(lambda: kem.encap_secret(pub), iters, warmup)
        out["decaps"] = timeit(lambda: kem.decap_secret(ct), iters, warmup)
        out["sizes_bytes"] = {
            "public_key": kem.details["length_public_key"],
            "secret_key": kem.details["length_secret_key"],
            "ciphertext": kem.details["length_ciphertext"],
            "shared_secret": kem.details["length_shared_secret"],
        }
    return out


def bench_sig(name, iters, warmup):
    out = {}
    with oqs.Signature(name) as sig:
        pub = sig.generate_keypair()
        s = sig.sign(MSG)
        assert sig.verify(MSG, s, pub), f"{name} verify failed"  # correctness check
        out["keygen"] = timeit(sig.generate_keypair, iters, warmup)
    with oqs.Signature(name) as sig:
        pub = sig.generate_keypair()
        s = sig.sign(MSG)
        out["sign"] = timeit(lambda: sig.sign(MSG), iters, warmup)
        out["verify"] = timeit(lambda: sig.verify(MSG, s, pub), iters, warmup)
        out["sizes_bytes"] = {
            "public_key": sig.details["length_public_key"],
            "secret_key": sig.details["length_secret_key"],
            "signature": sig.details["length_signature"],
        }
    return out


def bench_classical(iters, warmup):
    res = {}
    # X25519 (key agreement; "encaps" ~ one DH, "decaps" ~ one DH)
    peer = x25519.X25519PrivateKey.generate().public_key()
    priv = x25519.X25519PrivateKey.generate()
    res["X25519"] = {
        "keygen": timeit(x25519.X25519PrivateKey.generate, iters, warmup),
        "exchange": timeit(lambda: priv.exchange(peer), iters, warmup),
        "sizes_bytes": {"public_key": 32, "secret_key": 32, "shared_secret": 32},
    }
    ek = ed25519.Ed25519PrivateKey.generate()
    es = ek.sign(MSG)
    epub = ek.public_key()
    res["Ed25519"] = {
        "keygen": timeit(ed25519.Ed25519PrivateKey.generate, iters, warmup),
        "sign": timeit(lambda: ek.sign(MSG), iters, warmup),
        "verify": timeit(lambda: epub.verify(es, MSG), iters, warmup),
        "sizes_bytes": {"public_key": 32, "secret_key": 32, "signature": 64},
    }
    ck = ec.generate_private_key(ec.SECP256K1())
    algo = ec.ECDSA(hashes.SHA256())
    cs = ck.sign(MSG, algo)
    cpub = ck.public_key()
    res["ECDSA-secp256k1"] = {
        "keygen": timeit(lambda: ec.generate_private_key(ec.SECP256K1()), iters, warmup),
        "sign": timeit(lambda: ck.sign(MSG, algo), iters, warmup),
        "verify": timeit(lambda: cpub.verify(cs, MSG, algo), iters, warmup),
        "sizes_bytes": {"public_key": 33, "secret_key": 32, "signature_der_approx": len(cs)},
    }
    return res


def cpu_model():
    try:
        for line in open("/proc/cpuinfo"):
            if line.lower().startswith("model name"):
                return line.split(":", 1)[1].strip()
    except OSError:
        pass
    return platform.processor() or "unknown"


def gpu_info():
    try:
        r = subprocess.run(["nvidia-smi", "--query-gpu=name,memory.total,driver_version", "--format=csv,noheader"],
                           capture_output=True, text=True, timeout=10)
        if r.returncode == 0 and r.stdout.strip():
            return [x.strip() for x in r.stdout.strip().splitlines()]
    except Exception:
        pass
    return []


def canonical(obj):
    return json.dumps(obj, sort_keys=True, separators=(",", ":"), ensure_ascii=True)


def fmt_us(x):
    return f"{x:,.1f}"


def make_report_md(p, digest):
    e = p["environment"]
    L = [
        "# PQ-Bench report", "",
        f"- Run started (UTC): `{e['started_utc']}`",
        f"- Machine: {e['cpu_model']} ({e['cpu_count']} logical CPUs), {e['platform']}",
        f"- GPUs visible: {', '.join(e['gpus']) if e['gpus'] else 'none (liboqs runs on CPU)'}",
        f"- liboqs {e['liboqs_version']}, liboqs-python {e['liboqs_python_version']}, Python {e['python']}",
        f"- Iterations per operation: {p['config']['iterations']} (warmup {p['config']['warmup']})",
        f"- **SHA-256 of results payload:** `{digest}`", "",
        "CPU numbers are single-thread median microseconds per operation from liboqs (lower is better). "
        "liboqs does not use the GPU. When a GPU track ran, its numbers are batched NVIDIA cuPQC-PK "
        "throughput (operations per second, higher is better), timed with buffers already on the device.", "",
        "## Key encapsulation (ML-KEM)", "",
        "| Algorithm | keygen µs | encaps µs | decaps µs | pubkey B | ciphertext B |", "|---|---:|---:|---:|---:|---:|",
    ]
    for n, r in p["results"]["pqc"]["kem"].items():
        L.append(f"| {n} | {fmt_us(r['keygen']['median_us'])} | {fmt_us(r['encaps']['median_us'])} | {fmt_us(r['decaps']['median_us'])} | {r['sizes_bytes']['public_key']} | {r['sizes_bytes']['ciphertext']} |")
    c = p["results"]["classical"]["X25519"]
    L.append(f"| X25519 (classical) | {fmt_us(c['keygen']['median_us'])} | {fmt_us(c['exchange']['median_us'])} (DH) | {fmt_us(c['exchange']['median_us'])} (DH) | 32 | n/a |")
    L += ["", "## Signatures (ML-DSA)", "", "| Algorithm | keygen µs | sign µs | verify µs | pubkey B | signature B |", "|---|---:|---:|---:|---:|---:|"]
    for n, r in p["results"]["pqc"]["sig"].items():
        L.append(f"| {n} | {fmt_us(r['keygen']['median_us'])} | {fmt_us(r['sign']['median_us'])} | {fmt_us(r['verify']['median_us'])} | {r['sizes_bytes']['public_key']} | {r['sizes_bytes']['signature']} |")
    for n in ("Ed25519", "ECDSA-secp256k1"):
        c = p["results"]["classical"][n]
        sz = c["sizes_bytes"]
        L.append(f"| {n} (classical) | {fmt_us(c['keygen']['median_us'])} | {fmt_us(c['sign']['median_us'])} | {fmt_us(c['verify']['median_us'])} | {sz['public_key']} | {sz.get('signature', sz.get('signature_der_approx'))} |")

    gpu = p["results"].get("gpu")
    if not gpu:
        L += ["", "No GPU track in this run (pqbench-gpu was missing, failed, or skipped).", ""]
    else:
        env = gpu.get("environment", {})
        cfg = gpu.get("config", {})
        mem_mib = int(env.get("memory_bytes", 0) or 0) // (1024 * 1024)
        L += ["", "## GPU track (NVIDIA cuPQC-PK)", "",
              f"- SDK: {gpu.get('sdk', 'cuPQC')} ({gpu.get('library', 'cuPQC-PK')})",
              f"- Device: {env.get('device_name', '?')} (compute {env.get('compute_capability', '?')}, {mem_mib} MiB)",
              f"- CUDA driver/runtime (version integers): {env.get('cuda_driver_version', '?')} / {env.get('cuda_runtime_version', '?')}",
              f"- nvidia-smi: {env.get('nvidia_smi', 'n/a')}",
              f"- Warmup launches: {cfg.get('warmup_launches', '?')}; timed launches: {cfg.get('timed_launches', '?')}",
              f"- {gpu.get('timing_note', 'Throughput is kernel-only.')}", ""]

        def fmt_ops(cell):
            if not cell:
                return "n/a"
            if not cell.get("ok", False):
                return "skip"
            return f"{cell['ops_per_sec']:,.0f}"

        def batch_keys(rec, ops):
            batches = []
            for op in ops:
                for k in rec.get(op, {}):
                    if k not in batches:
                        batches.append(k)

            def bkey(x):
                try:
                    return (0, int(x))
                except Exception:
                    return (1, str(x))

            return sorted(batches, key=bkey)

        def cell_for(rec, op, b):
            m = rec.get(op, {})
            return m.get(str(b), m.get(b))

        for alg, ops in (("ML-KEM-768", ("keygen", "encaps", "decaps")),
                         ("ML-DSA-65", ("keygen", "sign", "verify"))):
            rec = gpu.get("results", {}).get(alg, {})
            if not rec:
                continue
            cor = rec.get("correctness", {})
            status = "ok" if cor.get("ok") else "FAILED"
            L += ["", f"### {alg}", "",
                  f"Correctness: {cor.get('matched', '?')} / {cor.get('batch', '?')} ({status}) {cor.get('note', '')}".strip(), ""]
            batches = batch_keys(rec, ops)
            header = "| batch | " + " | ".join(f"{op} ops/s" for op in ops) + " |"
            sep = "|---:|" + "|".join("---:" for _ in ops) + "|"
            L += [header, sep]
            for b in batches:
                cells = [fmt_ops(cell_for(rec, op, b)) for op in ops]
                L.append("| " + " | ".join([str(b)] + cells) + " |")

        def cpu_ops(median_us):
            return 1e6 / median_us if median_us else 0

        def best_gpu(alg, op):
            rec = gpu.get("results", {}).get(alg, {}).get(op, {})
            best = None
            for b, cell in rec.items():
                if isinstance(cell, dict) and cell.get("ok") and cell.get("ops_per_sec"):
                    if best is None or cell["ops_per_sec"] > best["ops_per_sec"]:
                        best = dict(cell)
                        best["batch"] = cell.get("batch", b)
            return best

        L += ["", "### CPU (liboqs, single thread) vs GPU (cuPQC-PK, best batch)", "",
              "CPU ops/s is 1,000,000 / median microseconds from the liboqs track on this same machine.",
              "",
              "| Algorithm | op | CPU ops/s | GPU ops/s | GPU batch | GPU / CPU |",
              "|---|---|---:|---:|---:|---:|"]
        pairs = [
            ("ML-KEM-768", "keygen", p["results"]["pqc"]["kem"].get("ML-KEM-768", {}).get("keygen")),
            ("ML-KEM-768", "encaps", p["results"]["pqc"]["kem"].get("ML-KEM-768", {}).get("encaps")),
            ("ML-KEM-768", "decaps", p["results"]["pqc"]["kem"].get("ML-KEM-768", {}).get("decaps")),
            ("ML-DSA-65", "keygen", p["results"]["pqc"]["sig"].get("ML-DSA-65", {}).get("keygen")),
            ("ML-DSA-65", "sign", p["results"]["pqc"]["sig"].get("ML-DSA-65", {}).get("sign")),
            ("ML-DSA-65", "verify", p["results"]["pqc"]["sig"].get("ML-DSA-65", {}).get("verify")),
        ]
        for alg, op, cpu in pairs:
            g = best_gpu(alg, op)
            if not cpu or not g:
                continue
            cops = cpu_ops(cpu["median_us"])
            ratio = g["ops_per_sec"] / cops if cops else 0
            L.append(
                f"| {alg} | {op} | {cops:,.0f} | {g['ops_per_sec']:,.0f} | {g['batch']} | {ratio:,.1f}x |"
            )

    L += ["", "## How to verify", "",
          "Recompute the hash: `python3 pqbench.py --verify results.json` (canonicalises the `payload` object and compares to the stored SHA-256).",
          "Note: timings differ between machines, so the hash proves *this* file is unchanged, not that another run will match.", ""]
    return "\n".join(L)



def make_report_html(md):
    # tiny markdown-to-html for headings, bullets, tables (no deps)
    out = ["<!doctype html><meta charset=utf-8><title>PQ-Bench report</title>",
           "<style>body{font:15px system-ui;max-width:900px;margin:2em auto;padding:0 1em}table{border-collapse:collapse;margin:1em 0}td,th{border:1px solid #ccc;padding:4px 8px}th{background:#f3f3f3}code{background:#f3f3f3;padding:1px 4px}td:not(:first-child),th:not(:first-child){text-align:right}</style>"]
    lines, i = md.split("\n"), 0
    import re
    def inline(s):
        s = html.escape(s)
        s = re.sub(r"\*\*(.+?)\*\*", r"<b>\1</b>", s)
        return re.sub(r"`(.+?)`", r"<code>\1</code>", s)
    while i < len(lines):
        ln = lines[i]
        if ln.startswith("# "): out.append(f"<h1>{inline(ln[2:])}</h1>")
        elif ln.startswith("## "): out.append(f"<h2>{inline(ln[3:])}</h2>")
        elif ln.startswith("- "):
            out.append("<ul>")
            while i < len(lines) and lines[i].startswith("- "):
                out.append(f"<li>{inline(lines[i][2:])}</li>"); i += 1
            out.append("</ul>"); continue
        elif ln.startswith("|"):
            rows = []
            while i < len(lines) and lines[i].startswith("|"):
                rows.append(lines[i]); i += 1
            out.append("<table>")
            for r, row in enumerate(rows):
                if r == 1: continue
                cells = [c.strip() for c in row.strip("|").split("|")]
                tag = "th" if r == 0 else "td"
                out.append("<tr>" + "".join(f"<{tag}>{inline(c)}</{tag}>" for c in cells) + "</tr>")
            out.append("</table>"); continue
        elif ln.strip(): out.append(f"<p>{inline(ln)}</p>")
        i += 1
    return "\n".join(out)


def verify(path):
    d = json.load(open(path))
    h = hashlib.sha256(canonical(d["payload"]).encode()).hexdigest()
    ok = h == d["sha256"]
    print(("OK  " if ok else "FAIL"), "stored", d["sha256"], "computed", h)
    return 0 if ok else 1


def run_gpu_track(out_dir):
    """Run pqbench-gpu if the binary is present; return parsed JSON or None."""
    candidates = []
    env_bin = os.environ.get("PQB_GPU_BIN")
    if env_bin:
        candidates.append(env_bin)
    here = os.path.dirname(os.path.abspath(__file__))
    candidates += [
        os.path.join(here, "pqbench-gpu"),
        os.path.join(here, "gpu", "pqbench-gpu"),
        "/app/pqbench-gpu",
    ]
    binary = next((c for c in candidates if c and os.path.isfile(c) and os.access(c, os.X_OK)), None)
    if not binary:
        print("GPU track skipped: pqbench-gpu not found", flush=True)
        return None
    gpu_path = os.path.join(out_dir, "gpu.json")
    print(f"GPU track: {binary} --out {gpu_path}", flush=True)
    try:
        r = subprocess.run([binary, "--out", gpu_path], capture_output=False, timeout=int(os.environ.get("PQB_GPU_TIMEOUT", "1200")))
    except Exception as ex:
        print(f"GPU track failed to start: {ex}", flush=True)
        return None
    if r.returncode != 0:
        print(f"GPU track exited {r.returncode}", flush=True)
        # Still try to merge partial JSON if the file was written.
    if not os.path.isfile(gpu_path):
        return None
    try:
        return json.load(open(gpu_path))
    except Exception as ex:
        print(f"GPU track JSON could not be read: {ex}", flush=True)
        return None



def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--iterations", type=int, default=int(os.environ.get("PQB_ITERATIONS", 2000)))
    ap.add_argument("--warmup", type=int, default=int(os.environ.get("PQB_WARMUP", 100)))
    ap.add_argument("--out", default=os.environ.get("PQB_OUT", "results"))
    ap.add_argument("--verify", metavar="results.json")
    a = ap.parse_args()
    if a.verify:
        sys.exit(verify(a.verify))
    os.makedirs(a.out, exist_ok=True)
    started = datetime.now(timezone.utc).isoformat(timespec="seconds")
    t0 = time.time()
    pqc = {"kem": {}, "sig": {}}
    for n in KEMS:
        print("ML-KEM", n, flush=True); pqc["kem"][n] = bench_kem(n, a.iterations, a.warmup)
    for n in SIGS:
        print("ML-DSA", n, flush=True); pqc["sig"][n] = bench_sig(n, a.iterations, a.warmup)
    print("classical", flush=True)
    classical = bench_classical(a.iterations, a.warmup)
    payload = {
        "tool": "pq-bench", "schema": 1,
        "config": {"iterations": a.iterations, "warmup": a.warmup, "message_bytes": len(MSG)},
        "environment": {
            "started_utc": started, "duration_s": round(time.time() - t0, 1),
            "cpu_model": cpu_model(), "cpu_count": os.cpu_count(), "platform": platform.platform(),
            "python": platform.python_version(), "liboqs_version": oqs.oqs_version(),
            "liboqs_python_version": oqs.oqs_python_version(), "gpus": gpu_info(),
            "note": "liboqs is CPU-only; GPU listed only if nvidia-smi sees one.",
        },
        "results": {"pqc": pqc, "classical": classical},
    }
    gpu = run_gpu_track(a.out)
    if gpu is not None:
        payload["schema"] = 2
        payload["results"]["gpu"] = gpu
        payload["environment"]["note"] = (
            "liboqs is CPU-only; GPU numbers come from the NVIDIA cuPQC-PK binary (pqbench-gpu)."
        )
        payload["environment"]["gpu_track"] = {
            "sdk": gpu.get("sdk"),
            "device_name": gpu.get("environment", {}).get("device_name"),
            "nvidia_smi": gpu.get("environment", {}).get("nvidia_smi"),
        }
    digest = hashlib.sha256(canonical(payload).encode()).hexdigest()
    json.dump({"sha256": digest, "hash_covers": "canonical JSON (sorted keys, no spaces) of payload", "payload": payload},
              open(f"{a.out}/results.json", "w"), indent=2)
    open(f"{a.out}/results.sha256", "w").write(f"{digest}  results.json\n")
    md = make_report_md(payload, digest)
    open(f"{a.out}/report.md", "w").write(md)
    open(f"{a.out}/report.html", "w").write(make_report_html(md))
    print("SHA256", digest)
    print(f"wrote {a.out}/results.json report.md report.html")


if __name__ == "__main__":
    main()
