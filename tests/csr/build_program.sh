#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
mkdir -p tests/build/csr
python3 tests/csr/generate.py
riscv64-unknown-elf-gcc -march=rv32im_zicsr -mabi=ilp32 -nostdlib -mno-relax \
    -T tests/csr/program.ld tests/build/csr/program.S -o tests/build/csr/program.elf
riscv64-unknown-elf-objcopy -O binary tests/build/csr/program.elf tests/build/csr/program.bin
riscv64-unknown-elf-objdump -d tests/build/csr/program.elf > tests/build/csr/program.dis
python3 - <<'PY'
from pathlib import Path
b=Path('tests/build/csr/program.bin').read_bytes();b+=bytes(-len(b)%4)
Path('tests/build/csr/program.hex').write_text('\n'.join(f'{int.from_bytes(b[i:i+4],"little"):08x}' for i in range(0,len(b),4))+'\n')
PY
