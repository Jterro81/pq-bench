#!/bin/sh
# Local run on a box without Docker. Needs the venv and liboqs built under ./.oqs (see README).
cd "$(dirname "$0")" && . .venv/bin/activate && \
OQS_INSTALL_PATH="$PWD/.oqs" LD_LIBRARY_PATH="$PWD/.oqs/lib" python pqbench.py "$@"
