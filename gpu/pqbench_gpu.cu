/*
 * PQ-Bench GPU track: batched ML-KEM-768 and ML-DSA-65 via NVIDIA cuPQC-PK.
 *
 * Copyright (c) 2026 Josiah Terrones
 * This PQ-Bench source file is licensed under the MIT License (see LICENSE).
 *
 * This software contains source code provided by NVIDIA Corporation.
 * The NVIDIA cuPQC SDK (headers and statically linked libcupqc-pk) is
 * licensed under the NVIDIA Software License Agreement for NVIDIA Math
 * Libraries Software Development Kits, not the MIT License. See NOTICE.
 */

#include <algorithm>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <fstream>
#include <iomanip>
#include <iostream>
#include <numeric>
#include <sstream>
#include <stdexcept>
#include <string>
#include <vector>

#include <cuda_runtime.h>
#include <pk.hpp>

using namespace cupqc;

#define CUDA_CHECK(stmt)                                                          \
    do {                                                                          \
        cudaError_t err_ = (stmt);                                                \
        if (err_ != cudaSuccess) {                                                \
            std::ostringstream oss;                                               \
            oss << "CUDA error: " << cudaGetErrorString(err_) << " at "           \
                << __FILE__ << ":" << __LINE__;                                   \
            throw std::runtime_error(oss.str());                                  \
        }                                                                         \
    } while (0)

using MLKEM768Key = decltype(ML_KEM_768() + Function<function::Keygen>() + Block() + BlockDim<128>());
using MLKEM768Encaps = decltype(ML_KEM_768() + Function<function::Encaps>() + Block() + BlockDim<128>());
using MLKEM768Decaps = decltype(ML_KEM_768() + Function<function::Decaps>() + Block() + BlockDim<128>());

using MLDSA65Key = decltype(ML_DSA_65() + Function<function::Keygen>() + Block() + BlockDim<128>());
using MLDSA65Sign = decltype(ML_DSA_65() + Function<function::Sign>() + Block() + BlockDim<128>());
using MLDSA65Verify = decltype(ML_DSA_65() + Function<function::Verify>() + Block() + BlockDim<128>());

static constexpr const char* MSG = "PQ-Bench test message: post-quantum signatures on Nosana GPUs";

static size_t padded_sig_size() {
    return ((static_cast<size_t>(MLDSA65Sign::signature_size) + 7) / 8) * 8;
}

template <class Key>
__global__ void kem_keygen_kernel(uint8_t* public_keys, uint8_t* secret_keys, uint8_t* workspace, uint8_t* randombytes) {
    __shared__ uint8_t smem_ptr[Key::shared_memory_size];
    int block = blockIdx.x;
    auto public_key = public_keys + block * Key::public_key_size;
    auto secret_key = secret_keys + block * Key::secret_key_size;
    auto entropy = randombytes + block * Key::entropy_size;
    auto work = workspace + block * Key::workspace_size;
    Key().execute(public_key, secret_key, entropy, work, smem_ptr);
}

template <class Enc>
__global__ void kem_encaps_kernel(uint8_t* ciphertexts, uint8_t* shared_secrets, const uint8_t* public_keys,
                                 uint8_t* workspace, uint8_t* randombytes) {
    __shared__ uint8_t smem_ptr[Enc::shared_memory_size];
    int block = blockIdx.x;
    auto ciphertext = ciphertexts + block * Enc::ciphertext_size;
    auto shared_secret = shared_secrets + block * Enc::shared_secret_size;
    auto public_key = public_keys + block * Enc::public_key_size;
    auto entropy = randombytes + block * Enc::entropy_size;
    auto work = workspace + block * Enc::workspace_size;
    Enc().execute(ciphertext, shared_secret, public_key, entropy, work, smem_ptr);
}

template <class Dec>
__global__ void kem_decaps_kernel(uint8_t* shared_secrets, const uint8_t* ciphertexts, const uint8_t* secret_keys,
                                 uint8_t* workspace) {
    __shared__ uint8_t smem_ptr[Dec::shared_memory_size];
    int block = blockIdx.x;
    auto shared_secret = shared_secrets + block * Dec::shared_secret_size;
    auto ciphertext = ciphertexts + block * Dec::ciphertext_size;
    auto secret_key = secret_keys + block * Dec::secret_key_size;
    auto work = workspace + block * Dec::workspace_size;
    Dec().execute(shared_secret, ciphertext, secret_key, work, smem_ptr);
}

template <class Key>
__global__ void dsa_keygen_kernel(uint8_t* public_keys, uint8_t* secret_keys, uint8_t* randombytes, uint8_t* workspace) {
    __shared__ uint8_t smem_ptr[Key::shared_memory_size];
    int block = blockIdx.x;
    auto public_key = public_keys + block * Key::public_key_size;
    auto secret_key = secret_keys + block * Key::secret_key_size;
    auto entropy = randombytes + block * Key::entropy_size;
    auto work = workspace + block * Key::workspace_size;
    Key().execute(public_key, secret_key, entropy, work, smem_ptr);
}

template <class Sign>
__global__ void dsa_sign_kernel(uint8_t* signatures, const uint8_t* messages, const size_t message_size,
                               const uint8_t* secret_keys, uint8_t* randombytes, uint8_t* workspace) {
    __shared__ uint8_t smem_ptr[Sign::shared_memory_size];
    int block = blockIdx.x;
    auto signature = signatures + block * ((Sign::signature_size + 7) / 8 * 8);
    auto message = messages + block * message_size;
    auto secret_key = secret_keys + block * Sign::secret_key_size;
    auto entropy = randombytes + block * Sign::entropy_size;
    auto work = workspace + block * Sign::workspace_size;
    Sign().execute(signature, message, message_size, secret_key, entropy, work, smem_ptr);
}

template <class Verify, class Sign>
__global__ void dsa_verify_kernel(bool* valids, const uint8_t* signatures, const uint8_t* messages,
                                 const size_t message_size, const uint8_t* public_keys, uint8_t* workspace) {
    __shared__ uint8_t smem_ptr[Verify::shared_memory_size];
    int block = blockIdx.x;
    auto signature = signatures + block * ((Sign::signature_size + 7) / 8 * 8);
    auto message = messages + block * message_size;
    auto public_key = public_keys + block * Verify::public_key_size;
    auto work = workspace + block * Verify::workspace_size;
    valids[block] = Verify().execute(message, message_size, signature, public_key, work, smem_ptr);
}

static std::string json_escape(const std::string& s) {
    std::ostringstream o;
    for (unsigned char c : s) {
        if (c == '"' || c == '\\') {
            o << '\\' << c;
        } else if (c == '\n') {
            o << "\\n";
        } else if (c < 0x20) {
            o << "\\u" << std::hex << std::setw(4) << std::setfill('0') << int(c);
        } else {
            o << c;
        }
    }
    return o.str();
}

struct Timing {
    bool ok = false;
    std::string skip_reason;
    double median_ms = 0;
    double mean_ms = 0;
    double min_ms = 0;
    double ops_per_sec = 0;
    int batch = 0;
    int timed_launches = 0;
};

static double median_of(std::vector<float> v) {
    if (v.empty()) return 0;
    std::sort(v.begin(), v.end());
    size_t n = v.size();
    if (n % 2 == 1) return v[n / 2];
    return 0.5 * (v[n / 2 - 1] + v[n / 2]);
}

template <class Launch>
static Timing time_launches(int batch, int warmup, int launches, Launch launch_fn) {
    Timing t;
    t.batch = batch;
    try {
        for (int i = 0; i < warmup; i++) {
            launch_fn();
        }
        CUDA_CHECK(cudaGetLastError());
        CUDA_CHECK(cudaDeviceSynchronize());

        cudaEvent_t start, stop;
        CUDA_CHECK(cudaEventCreate(&start));
        CUDA_CHECK(cudaEventCreate(&stop));
        std::vector<float> samples;
        samples.reserve(launches);
        for (int i = 0; i < launches; i++) {
            CUDA_CHECK(cudaEventRecord(start));
            launch_fn();
            CUDA_CHECK(cudaEventRecord(stop));
            CUDA_CHECK(cudaEventSynchronize(stop));
            float ms = 0;
            CUDA_CHECK(cudaEventElapsedTime(&ms, start, stop));
            samples.push_back(ms);
        }
        CUDA_CHECK(cudaEventDestroy(start));
        CUDA_CHECK(cudaEventDestroy(stop));

        t.ok = true;
        t.timed_launches = launches;
        t.median_ms = median_of(samples);
        t.min_ms = *std::min_element(samples.begin(), samples.end());
        t.mean_ms = std::accumulate(samples.begin(), samples.end(), 0.0) / samples.size();
        if (t.median_ms > 0) {
            t.ops_per_sec = (static_cast<double>(batch) * 1000.0) / t.median_ms;
        }
    } catch (const std::exception& ex) {
        t.ok = false;
        t.skip_reason = ex.what();
        cudaGetLastError();
    }
    return t;
}

static std::string timing_json(const Timing& t) {
    std::ostringstream o;
    o << std::setprecision(6);
    if (!t.ok) {
        o << "{\"ok\":false,\"batch\":" << t.batch << ",\"skip_reason\":\"" << json_escape(t.skip_reason) << "\"}";
        return o.str();
    }
    o << "{\"ok\":true,\"batch\":" << t.batch
      << ",\"timed_launches\":" << t.timed_launches
      << ",\"median_ms\":" << t.median_ms
      << ",\"mean_ms\":" << t.mean_ms
      << ",\"min_ms\":" << t.min_ms
      << ",\"ops_per_sec\":" << t.ops_per_sec
      << "}";
    return o.str();
}

static uint8_t* cuda_malloc_or_throw(size_t bytes, const char* label) {
    uint8_t* p = nullptr;
    cudaError_t err = cudaMalloc(reinterpret_cast<void**>(&p), bytes);
    if (err != cudaSuccess) {
        std::ostringstream oss;
        oss << "cudaMalloc(" << label << ", " << bytes << " bytes) failed: " << cudaGetErrorString(err);
        throw std::runtime_error(oss.str());
    }
    return p;
}

struct DeviceInfo {
    std::string name;
    int major = 0;
    int minor = 0;
    size_t memory_bytes = 0;
    int driver_version = 0;
    int runtime_version = 0;
    std::string nvidia_smi;
};

static DeviceInfo query_device() {
    DeviceInfo d;
    int n = 0;
    CUDA_CHECK(cudaGetDeviceCount(&n));
    if (n < 1) throw std::runtime_error("no CUDA device visible");
    cudaDeviceProp prop{};
    CUDA_CHECK(cudaGetDeviceProperties(&prop, 0));
    d.name = prop.name;
    d.major = prop.major;
    d.minor = prop.minor;
    d.memory_bytes = prop.totalGlobalMem;
    CUDA_CHECK(cudaDriverGetVersion(&d.driver_version));
    CUDA_CHECK(cudaRuntimeGetVersion(&d.runtime_version));
    FILE* fp = popen("nvidia-smi --query-gpu=name,memory.total,driver_version,compute_cap --format=csv", "r");
    if (fp) {
        char buf[1024];
        std::string out;
        while (fgets(buf, sizeof(buf), fp)) out += buf;
        pclose(fp);
        // trim trailing newline
        while (!out.empty() && (out.back() == '\n' || out.back() == '\r')) out.pop_back();
        d.nvidia_smi = out;
    }
    return d;
}

struct KemResult {
    std::vector<Timing> keygen, encaps, decaps;
    int correct_batch = 0;
    int correct_matched = 0;
    bool correctness_ok = false;
    std::string correctness_note;
};

static KemResult bench_mlkem768(const std::vector<int>& batches, int warmup, int launches) {
    using Key = MLKEM768Key;
    using Enc = MLKEM768Encaps;
    using Dec = MLKEM768Decaps;
    KemResult out;

    // Correctness on a modest batch, with host copies.
    const int cbatch = 32;
    try {
        std::vector<uint8_t> h_pk(Key::public_key_size * cbatch);
        std::vector<uint8_t> h_sk(Key::secret_key_size * cbatch);
        std::vector<uint8_t> h_ct(Enc::ciphertext_size * cbatch);
        std::vector<uint8_t> h_ss_enc(Enc::shared_secret_size * cbatch);
        std::vector<uint8_t> h_ss_dec(Dec::shared_secret_size * cbatch);

        auto* d_pk = cuda_malloc_or_throw(h_pk.size(), "kem.pk");
        auto* d_sk = cuda_malloc_or_throw(h_sk.size(), "kem.sk");
        auto* d_ct = cuda_malloc_or_throw(h_ct.size(), "kem.ct");
        auto* d_ss_enc = cuda_malloc_or_throw(h_ss_enc.size(), "kem.ss_enc");
        auto* d_ss_dec = cuda_malloc_or_throw(h_ss_dec.size(), "kem.ss_dec");
        auto workspace_k = make_workspace<Key>(cbatch);
        auto entropy_k = get_entropy<Key>(cbatch);
        kem_keygen_kernel<Key><<<cbatch, Key::BlockDim>>>(d_pk, d_sk, workspace_k, entropy_k);
        CUDA_CHECK(cudaGetLastError());
        CUDA_CHECK(cudaDeviceSynchronize());

        auto workspace_e = make_workspace<Enc>(cbatch);
        auto entropy_e = get_entropy<Enc>(cbatch);
        kem_encaps_kernel<Enc><<<cbatch, Enc::BlockDim>>>(d_ct, d_ss_enc, d_pk, workspace_e, entropy_e);
        CUDA_CHECK(cudaGetLastError());
        CUDA_CHECK(cudaDeviceSynchronize());

        auto workspace_d = make_workspace<Dec>(cbatch);
        kem_decaps_kernel<Dec><<<cbatch, Dec::BlockDim>>>(d_ss_dec, d_ct, d_sk, workspace_d);
        CUDA_CHECK(cudaGetLastError());
        CUDA_CHECK(cudaDeviceSynchronize());

        CUDA_CHECK(cudaMemcpy(h_ss_enc.data(), d_ss_enc, h_ss_enc.size(), cudaMemcpyDeviceToHost));
        CUDA_CHECK(cudaMemcpy(h_ss_dec.data(), d_ss_dec, h_ss_dec.size(), cudaMemcpyDeviceToHost));

        int matched = 0;
        const size_t sslen = Enc::shared_secret_size;
        for (int i = 0; i < cbatch; i++) {
            if (std::memcmp(h_ss_enc.data() + i * sslen, h_ss_dec.data() + i * sslen, sslen) == 0) matched++;
        }
        out.correct_batch = cbatch;
        out.correct_matched = matched;
        out.correctness_ok = (matched == cbatch);
        out.correctness_note = out.correctness_ok ? "encaps and decaps shared secrets matched"
                                                  : "shared secret mismatch";

        destroy_workspace(workspace_k);
        destroy_workspace(workspace_e);
        destroy_workspace(workspace_d);
        release_entropy(entropy_k);
        release_entropy(entropy_e);
        cudaFree(d_pk);
        cudaFree(d_sk);
        cudaFree(d_ct);
        cudaFree(d_ss_enc);
        cudaFree(d_ss_dec);
        CUDA_CHECK(cudaDeviceSynchronize());
    } catch (const std::exception& ex) {
        out.correctness_ok = false;
        out.correctness_note = ex.what();
        cudaGetLastError();
    }

    // Timed, device-resident path (no H2D/D2H inside the timed region).
    for (int batch : batches) {
        std::cerr << "ML-KEM-768 batch=" << batch << std::endl;
        uint8_t *d_pk = nullptr, *d_sk = nullptr, *d_ct = nullptr, *d_ss_enc = nullptr, *d_ss_dec = nullptr;
        uint8_t *ws_k = nullptr, *ent_k = nullptr, *ws_e = nullptr, *ent_e = nullptr, *ws_d = nullptr;
        try {
            d_pk = cuda_malloc_or_throw(static_cast<size_t>(Key::public_key_size) * batch, "kem.pk");
            d_sk = cuda_malloc_or_throw(static_cast<size_t>(Key::secret_key_size) * batch, "kem.sk");
            d_ct = cuda_malloc_or_throw(static_cast<size_t>(Enc::ciphertext_size) * batch, "kem.ct");
            d_ss_enc = cuda_malloc_or_throw(static_cast<size_t>(Enc::shared_secret_size) * batch, "kem.ss_enc");
            d_ss_dec = cuda_malloc_or_throw(static_cast<size_t>(Dec::shared_secret_size) * batch, "kem.ss_dec");
            ws_k = make_workspace<Key>(batch);
            ent_k = get_entropy<Key>(batch);
            ws_e = make_workspace<Enc>(batch);
            ent_e = get_entropy<Enc>(batch);
            ws_d = make_workspace<Dec>(batch);

            // Prime buffers so later encaps/decaps have valid inputs.
            kem_keygen_kernel<Key><<<batch, Key::BlockDim>>>(d_pk, d_sk, ws_k, ent_k);
            CUDA_CHECK(cudaDeviceSynchronize());
            kem_encaps_kernel<Enc><<<batch, Enc::BlockDim>>>(d_ct, d_ss_enc, d_pk, ws_e, ent_e);
            CUDA_CHECK(cudaDeviceSynchronize());

            out.keygen.push_back(time_launches(batch, warmup, launches, [&]() {
                kem_keygen_kernel<Key><<<batch, Key::BlockDim>>>(d_pk, d_sk, ws_k, ent_k);
            }));
            out.encaps.push_back(time_launches(batch, warmup, launches, [&]() {
                kem_encaps_kernel<Enc><<<batch, Enc::BlockDim>>>(d_ct, d_ss_enc, d_pk, ws_e, ent_e);
            }));
            out.decaps.push_back(time_launches(batch, warmup, launches, [&]() {
                kem_decaps_kernel<Dec><<<batch, Dec::BlockDim>>>(d_ss_dec, d_ct, d_sk, ws_d);
            }));
        } catch (const std::exception& ex) {
            Timing skip;
            skip.ok = false;
            skip.batch = batch;
            skip.skip_reason = ex.what();
            if (out.keygen.size() < out.encaps.size() + out.decaps.size() + 1) {
                // If we failed during alloc, skip all three ops for this batch.
            }
            // Only fill missing ops so each vector stays aligned.
            if (out.keygen.size() == out.encaps.size() && out.keygen.size() == out.decaps.size()) {
                out.keygen.push_back(skip);
                out.encaps.push_back(skip);
                out.decaps.push_back(skip);
            } else {
                if (out.keygen.size() <= out.encaps.size()) out.keygen.push_back(skip);
                if (out.encaps.size() <= out.decaps.size()) out.encaps.push_back(skip);
                if (out.decaps.size() < out.keygen.size()) out.decaps.push_back(skip);
            }
            cudaGetLastError();
            std::cerr << "  skip batch " << batch << ": " << ex.what() << std::endl;
        }
        if (ws_k) destroy_workspace(ws_k);
        if (ws_e) destroy_workspace(ws_e);
        if (ws_d) destroy_workspace(ws_d);
        if (ent_k) release_entropy(ent_k);
        if (ent_e) release_entropy(ent_e);
        if (d_pk) cudaFree(d_pk);
        if (d_sk) cudaFree(d_sk);
        if (d_ct) cudaFree(d_ct);
        if (d_ss_enc) cudaFree(d_ss_enc);
        if (d_ss_dec) cudaFree(d_ss_dec);
        cudaDeviceSynchronize();
    }
    return out;
}

struct DsaResult {
    std::vector<Timing> keygen, sign, verify;
    int correct_batch = 0;
    int correct_matched = 0;
    bool correctness_ok = false;
    std::string correctness_note;
};

static DsaResult bench_mldsa65(const std::vector<int>& batches, int warmup, int launches) {
    using Key = MLDSA65Key;
    using Sign = MLDSA65Sign;
    using Ver = MLDSA65Verify;
    DsaResult out;
    const size_t msg_len = std::strlen(MSG);
    const size_t sig_pad = padded_sig_size();

    const int cbatch = 32;
    try {
        std::vector<uint8_t> h_pk(Key::public_key_size * cbatch);
        std::vector<uint8_t> h_sk(Key::secret_key_size * cbatch);
        std::vector<uint8_t> h_sig(sig_pad * cbatch);
        std::vector<uint8_t> h_msg(msg_len * cbatch);
        for (int i = 0; i < cbatch; i++) {
            std::memcpy(h_msg.data() + i * msg_len, MSG, msg_len);
        }

        auto* d_pk = cuda_malloc_or_throw(h_pk.size(), "dsa.pk");
        auto* d_sk = cuda_malloc_or_throw(h_sk.size(), "dsa.sk");
        auto* d_sig = cuda_malloc_or_throw(h_sig.size(), "dsa.sig");
        auto* d_msg = cuda_malloc_or_throw(h_msg.size(), "dsa.msg");
        auto* d_ok = reinterpret_cast<bool*>(cuda_malloc_or_throw(sizeof(bool) * cbatch, "dsa.valids"));

        auto ws_k = make_workspace<Key>(cbatch);
        auto ent_k = get_entropy<Key>(cbatch);
        dsa_keygen_kernel<Key><<<cbatch, Key::BlockDim>>>(d_pk, d_sk, ent_k, ws_k);
        CUDA_CHECK(cudaDeviceSynchronize());

        CUDA_CHECK(cudaMemcpy(d_msg, h_msg.data(), h_msg.size(), cudaMemcpyHostToDevice));
        auto ws_s = make_workspace<Sign>(cbatch);
        auto ent_s = get_entropy<Sign>(cbatch);
        dsa_sign_kernel<Sign><<<cbatch, Sign::BlockDim>>>(d_sig, d_msg, msg_len, d_sk, ent_s, ws_s);
        CUDA_CHECK(cudaDeviceSynchronize());

        auto ws_v = make_workspace<Ver>(cbatch);
        dsa_verify_kernel<Ver, Sign><<<cbatch, Ver::BlockDim>>>(d_ok, d_sig, d_msg, msg_len, d_pk, ws_v);
        CUDA_CHECK(cudaDeviceSynchronize());

        std::vector<char> valids(cbatch, 0);
        CUDA_CHECK(cudaMemcpy(valids.data(), d_ok, sizeof(bool) * cbatch, cudaMemcpyDeviceToHost));
        int matched = 0;
        for (int i = 0; i < cbatch; i++) if (valids[i]) matched++;
        out.correct_batch = cbatch;
        out.correct_matched = matched;
        out.correctness_ok = (matched == cbatch);
        out.correctness_note = out.correctness_ok ? "all signatures verified"
                                                  : "one or more signatures failed verification";

        destroy_workspace(ws_k);
        destroy_workspace(ws_s);
        destroy_workspace(ws_v);
        release_entropy(ent_k);
        release_entropy(ent_s);
        cudaFree(d_pk);
        cudaFree(d_sk);
        cudaFree(d_sig);
        cudaFree(d_msg);
        cudaFree(d_ok);
        CUDA_CHECK(cudaDeviceSynchronize());
    } catch (const std::exception& ex) {
        out.correctness_ok = false;
        out.correctness_note = ex.what();
        cudaGetLastError();
    }

    for (int batch : batches) {
        std::cerr << "ML-DSA-65 batch=" << batch << std::endl;
        uint8_t *d_pk = nullptr, *d_sk = nullptr, *d_sig = nullptr, *d_msg = nullptr;
        bool* d_ok = nullptr;
        uint8_t *ws_k = nullptr, *ent_k = nullptr, *ws_s = nullptr, *ent_s = nullptr, *ws_v = nullptr;
        try {
            d_pk = cuda_malloc_or_throw(static_cast<size_t>(Key::public_key_size) * batch, "dsa.pk");
            d_sk = cuda_malloc_or_throw(static_cast<size_t>(Key::secret_key_size) * batch, "dsa.sk");
            d_sig = cuda_malloc_or_throw(sig_pad * batch, "dsa.sig");
            d_msg = cuda_malloc_or_throw(msg_len * batch, "dsa.msg");
            d_ok = reinterpret_cast<bool*>(cuda_malloc_or_throw(sizeof(bool) * batch, "dsa.valids"));
            ws_k = make_workspace<Key>(batch);
            ent_k = get_entropy<Key>(batch);
            ws_s = make_workspace<Sign>(batch);
            ent_s = get_entropy<Sign>(batch);
            ws_v = make_workspace<Ver>(batch);

            std::vector<uint8_t> h_msg(msg_len * batch);
            for (int i = 0; i < batch; i++) std::memcpy(h_msg.data() + i * msg_len, MSG, msg_len);
            CUDA_CHECK(cudaMemcpy(d_msg, h_msg.data(), h_msg.size(), cudaMemcpyHostToDevice));

            dsa_keygen_kernel<Key><<<batch, Key::BlockDim>>>(d_pk, d_sk, ent_k, ws_k);
            CUDA_CHECK(cudaDeviceSynchronize());
            dsa_sign_kernel<Sign><<<batch, Sign::BlockDim>>>(d_sig, d_msg, msg_len, d_sk, ent_s, ws_s);
            CUDA_CHECK(cudaDeviceSynchronize());

            out.keygen.push_back(time_launches(batch, warmup, launches, [&]() {
                dsa_keygen_kernel<Key><<<batch, Key::BlockDim>>>(d_pk, d_sk, ent_k, ws_k);
            }));
            out.sign.push_back(time_launches(batch, warmup, launches, [&]() {
                dsa_sign_kernel<Sign><<<batch, Sign::BlockDim>>>(d_sig, d_msg, msg_len, d_sk, ent_s, ws_s);
            }));
            out.verify.push_back(time_launches(batch, warmup, launches, [&]() {
                dsa_verify_kernel<Ver, Sign><<<batch, Ver::BlockDim>>>(d_ok, d_sig, d_msg, msg_len, d_pk, ws_v);
            }));
        } catch (const std::exception& ex) {
            Timing skip;
            skip.ok = false;
            skip.batch = batch;
            skip.skip_reason = ex.what();
            if (out.keygen.size() == out.sign.size() && out.keygen.size() == out.verify.size()) {
                out.keygen.push_back(skip);
                out.sign.push_back(skip);
                out.verify.push_back(skip);
            } else {
                if (out.keygen.size() <= out.sign.size()) out.keygen.push_back(skip);
                if (out.sign.size() <= out.verify.size()) out.sign.push_back(skip);
                if (out.verify.size() < out.keygen.size()) out.verify.push_back(skip);
            }
            cudaGetLastError();
            std::cerr << "  skip batch " << batch << ": " << ex.what() << std::endl;
        }
        if (ws_k) destroy_workspace(ws_k);
        if (ws_s) destroy_workspace(ws_s);
        if (ws_v) destroy_workspace(ws_v);
        if (ent_k) release_entropy(ent_k);
        if (ent_s) release_entropy(ent_s);
        if (d_pk) cudaFree(d_pk);
        if (d_sk) cudaFree(d_sk);
        if (d_sig) cudaFree(d_sig);
        if (d_msg) cudaFree(d_msg);
        if (d_ok) cudaFree(d_ok);
        cudaDeviceSynchronize();
    }
    return out;
}

static std::string timings_map_json(const std::vector<Timing>& ts) {
    std::ostringstream o;
    o << "{";
    for (size_t i = 0; i < ts.size(); i++) {
        if (i) o << ",";
        o << "\"" << ts[i].batch << "\":" << timing_json(ts[i]);
    }
    o << "}";
    return o.str();
}

static void usage() {
    std::cerr << "Usage: pqbench-gpu [--out FILE] [--warmup N] [--launches N] [--batches 1,32,128,512,2048]\n";
}

int main(int argc, char** argv) {
    std::string out_path = "results/gpu.json";
    int warmup = 5;
    int launches = 30;
    std::vector<int> batches = {1, 32, 128, 512, 2048};

    for (int i = 1; i < argc; i++) {
        std::string a = argv[i];
        auto need = [&](const char* flag) -> std::string {
            if (i + 1 >= argc) {
                usage();
                std::exit(2);
            }
            return argv[++i];
        };
        if (a == "--out") {
            out_path = need("--out");
        } else if (a == "--warmup") {
            warmup = std::atoi(need("--warmup").c_str());
        } else if (a == "--launches") {
            launches = std::atoi(need("--launches").c_str());
        } else if (a == "--batches") {
            batches.clear();
            std::stringstream ss(need("--batches"));
            std::string tok;
            while (std::getline(ss, tok, ',')) {
                if (!tok.empty()) batches.push_back(std::atoi(tok.c_str()));
            }
        } else if (a == "--help" || a == "-h") {
            usage();
            return 0;
        } else {
            std::cerr << "unknown arg: " << a << "\n";
            usage();
            return 2;
        }
    }

    try {
        DeviceInfo dev = query_device();
        std::cerr << "GPU: " << dev.name << " SM " << dev.major << "." << dev.minor
                  << " mem " << (dev.memory_bytes / (1024 * 1024)) << " MiB\n";
        if (dev.major < 8) {
            throw std::runtime_error("cuPQC 0.6.0 requires compute capability 8.0 or newer");
        }

        KemResult kem = bench_mlkem768(batches, warmup, launches);
        DsaResult dsa = bench_mldsa65(batches, warmup, launches);

        std::ostringstream json;
        json << std::setprecision(6);
        json << "{\n";
        json << "  \"tool\": \"pq-bench-gpu\",\n";
        json << "  \"schema\": 1,\n";
        json << "  \"sdk\": \"cuPQC 0.6.0\",\n";
        json << "  \"library\": \"cuPQC-PK\",\n";
        json << "  \"timing_note\": \"Throughput is kernel-only (buffers already on the device; no host memcpy in the timed region).\",\n";
        json << "  \"config\": {\n";
        json << "    \"warmup_launches\": " << warmup << ",\n";
        json << "    \"timed_launches\": " << launches << ",\n";
        json << "    \"batch_sizes\": [";
        for (size_t i = 0; i < batches.size(); i++) {
            if (i) json << ", ";
            json << batches[i];
        }
        json << "],\n";
        json << "    \"message_bytes\": " << std::strlen(MSG) << ",\n";
        json << "    \"compile_arch\": \"sm_86\"\n";
        json << "  },\n";
        json << "  \"environment\": {\n";
        json << "    \"device_name\": \"" << json_escape(dev.name) << "\",\n";
        json << "    \"compute_capability\": \"" << dev.major << "." << dev.minor << "\",\n";
        json << "    \"memory_bytes\": " << dev.memory_bytes << ",\n";
        json << "    \"cuda_driver_version\": " << dev.driver_version << ",\n";
        json << "    \"cuda_runtime_version\": " << dev.runtime_version << ",\n";
        json << "    \"nvidia_smi\": \"" << json_escape(dev.nvidia_smi) << "\"\n";
        json << "  },\n";
        json << "  \"results\": {\n";
        json << "    \"ML-KEM-768\": {\n";
        json << "      \"sizes_bytes\": {\"public_key\": " << MLKEM768Key::public_key_size
             << ", \"secret_key\": " << MLKEM768Key::secret_key_size
             << ", \"ciphertext\": " << MLKEM768Encaps::ciphertext_size
             << ", \"shared_secret\": " << MLKEM768Encaps::shared_secret_size << "},\n";
        json << "      \"correctness\": {\"ok\": " << (kem.correctness_ok ? "true" : "false")
             << ", \"batch\": " << kem.correct_batch
             << ", \"matched\": " << kem.correct_matched
             << ", \"note\": \"" << json_escape(kem.correctness_note) << "\"},\n";
        json << "      \"keygen\": " << timings_map_json(kem.keygen) << ",\n";
        json << "      \"encaps\": " << timings_map_json(kem.encaps) << ",\n";
        json << "      \"decaps\": " << timings_map_json(kem.decaps) << "\n";
        json << "    },\n";
        json << "    \"ML-DSA-65\": {\n";
        json << "      \"sizes_bytes\": {\"public_key\": " << MLDSA65Key::public_key_size
             << ", \"secret_key\": " << MLDSA65Key::secret_key_size
             << ", \"signature\": " << MLDSA65Sign::signature_size
             << ", \"signature_padded\": " << padded_sig_size() << "},\n";
        json << "      \"correctness\": {\"ok\": " << (dsa.correctness_ok ? "true" : "false")
             << ", \"batch\": " << dsa.correct_batch
             << ", \"matched\": " << dsa.correct_matched
             << ", \"note\": \"" << json_escape(dsa.correctness_note) << "\"},\n";
        json << "      \"keygen\": " << timings_map_json(dsa.keygen) << ",\n";
        json << "      \"sign\": " << timings_map_json(dsa.sign) << ",\n";
        json << "      \"verify\": " << timings_map_json(dsa.verify) << "\n";
        json << "    }\n";
        json << "  }\n";
        json << "}\n";

        // Ensure parent dir exists via a simple check; pqbench.py creates results/.
        std::ofstream f(out_path);
        if (!f) throw std::runtime_error("cannot write " + out_path);
        f << json.str();
        f.close();
        std::cout << "wrote " << out_path << std::endl;
        std::cout << json.str();
        return kem.correctness_ok && dsa.correctness_ok ? 0 : 1;
    } catch (const std::exception& ex) {
        std::cerr << "pqbench-gpu failed: " << ex.what() << std::endl;
        return 1;
    }
}
