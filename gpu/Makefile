# Build the PQ-Bench GPU binary against a local NVIDIA cuPQC SDK tree.
# CUPQC_SDK_DIR should point at the extracted cupqc-sdk-0.6.0-x86_64 directory.
# The SDK is not stored in git; download it at build time (see the Dockerfile).

NVCC ?= nvcc
CUPQC_SDK_DIR ?= /opt/cupqc-sdk-0.6.0-x86_64

# sm_86 is RTX 3060 / 3060 Ti (Nosana nvidia-3060 market). cuPQC 0.6.0 needs CC 8.0+.
NVCC_FLAGS ?= -std=c++17 -O3 -dlto -gencode arch=compute_86,code=sm_86

INCLUDES = -I$(CUPQC_SDK_DIR)/include -I$(CUPQC_SDK_DIR)/include/cupqc
LIBS = -L$(CUPQC_SDK_DIR)/lib -lcupqc-pk

.PHONY: all clean

all: pqbench-gpu

pqbench-gpu: pqbench_gpu.cu
	$(NVCC) $(NVCC_FLAGS) $(INCLUDES) $(LIBS) -o $@ $<

clean:
	rm -f pqbench-gpu
