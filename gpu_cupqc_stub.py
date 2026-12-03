"""GPU track stub: NVIDIA cuPQC-PK (ML-KEM / ML-DSA on GPU). NOT IMPLEMENTED.

Why a stub (checked Dec 3, 2026, CT, from NVIDIA's pages):
  * cuPQC-PK covers ML-KEM-512/768/1024 and ML-DSA-44/65/87 on NVIDIA GPUs, batched.
  * It is a device-side C++/CUDA library (CUDA 12.8+, compute capability 8.0+, i.e. RTX 30xx and newer),
    not a Python package. Using it means writing and compiling a CUDA benchmark kernel against the SDK.
  * The SDK (cuPQC 0.6.0 tarball) is under NVIDIA's Software License Agreement, not open source.
    It can't be bundled in a public repo/image without checking redistribution terms
    (binaries/headers may be distributed only inside an application with material added functionality).
    The samples repo (github.com/NVIDIA/cuPQC) is Apache-2.0.
  * Nosana hosts have RTX 3090/4090/5090 etc., so the hardware fits; the open question is the
    license and a CUDA toolchain image, plus an NVIDIA developer download we have not done.

Plan if approved: build a separate CUDA image that downloads the SDK at build time (so we do not redistribute it),
runs batched keygen/encaps/decaps/sign/verify, and emits JSON in the same schema as pqbench.py.
"""
import sys

def main():
    print("cuPQC GPU benchmark not implemented yet; see docstring.", file=sys.stderr)
    return 2

if __name__ == "__main__":
    sys.exit(main())
