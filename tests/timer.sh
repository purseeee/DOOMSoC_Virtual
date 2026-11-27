#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p tests/build/performance
riscv64-unknown-elf-gcc -march=rv32im -mabi=ilp32 -nostdlib -mno-relax -T tests/csr/program.ld tests/timer.S -o tests/build/performance/timer.elf
riscv64-unknown-elf-objcopy -O binary tests/build/performance/timer.elf tests/build/performance/timer.bin
python3 - "${1:-tests/build/performance/baseline}" "${2:-obj_dir/VtopCPU}" <<'PY'
import subprocess
import sys
for hz in [1, 1234567, 50000000, 0]:
    logs = []
    for exe in sys.argv[1:]:
        run = subprocess.run([exe, '--headless', '--rom', 'tests/build/performance/timer.bin',
                              '--clock-hz', str(hz), '--max-cycles', '2000000'],
                             stdout=subprocess.PIPE, stderr=subprocess.STDOUT, check=True)
        assert b'guest status=0' in run.stdout, run.stdout
        logs.append(run.stdout)
    if hz:
        assert logs[0] == logs[1], (hz, logs)
    print(f'PASS timer {hz} Hz: ' + ('identical cycles/output' if hz else 'wall-clock completion'))
PY
