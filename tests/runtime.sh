#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
PICO=${PICOLIBC:-/usr/lib/picolibc/riscv64-unknown-elf}
PORT=doomgeneric/doomgeneric
mkdir -p tests/build
python3 tests/div_vectors.py
riscv64-unknown-elf-gcc -march=rv32im -mabi=ilp32 -mno-relax \
    -msmall-data-limit=0 -O2 -g -ffreestanding -fno-strict-aliasing -mstrict-align -nostdlib \
    -isystem "$PICO/include" -T "$PORT/linker.ld" \
    "$PORT/crt0.S" tests/runtime.c tests/division.S "$PORT/syscalls.c" \
    -L"$PICO/lib/release/rv32im/ilp32" -Wl,--start-group -lc \
    "$(riscv64-unknown-elf-gcc -march=rv32im -mabi=ilp32 -print-libgcc-file-name)" \
    -Wl,--end-group -o tests/build/runtime.elf
riscv64-unknown-elf-objcopy -O binary tests/build/runtime.elf tests/build/runtime.bin
./obj_dir/VtopCPU --headless --rom tests/build/runtime.bin --max-cycles 20000000 | tee tests/build/runtime.log
rg -q '^PASS:' tests/build/runtime.log
