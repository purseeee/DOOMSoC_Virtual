#!/usr/bin/env python3
"""Sequential, repeated equal-work benchmark; fail on any observable mismatch."""
import argparse
import hashlib
import json
import statistics
import subprocess
import time
from pathlib import Path

p = argparse.ArgumentParser()
p.add_argument('executables', nargs='+')
p.add_argument('--cycles', type=int, default=100_000_000)
p.add_argument('--repeats', type=int, default=3)
p.add_argument('--output', default='tests/build/performance/benchmark.json')
a = p.parse_args()
results = {exe: [] for exe in a.executables}
reference = None
for repeat in range(a.repeats):
    # Alternate order to reduce thermal/order bias.
    order = a.executables if repeat % 2 == 0 else list(reversed(a.executables))
    for exe in order:
        start = time.perf_counter()
        run = subprocess.run([str(Path(exe).resolve()), '--headless', '--max-cycles', str(a.cycles)],
                             stdout=subprocess.PIPE, stderr=subprocess.STDOUT, check=True)
        elapsed = time.perf_counter() - start
        if reference is None:
            reference = run.stdout
        if run.stdout != reference:
            raise RuntimeError(f'Guest output/cycle mismatch: {exe}')
        results[exe].append(elapsed)
        print(f'{exe}: {elapsed:.3f}s, {a.cycles / elapsed / 1e6:.3f} million cycles/s', flush=True)
report = {'cycles': a.cycles, 'repeats': a.repeats,
          'output_sha256': hashlib.sha256(reference).hexdigest(),
          'results': {exe: {'seconds': samples, 'median_seconds': statistics.median(samples),
                           'million_cycles_per_second': a.cycles / statistics.median(samples) / 1e6}
                      for exe, samples in results.items()}}
Path(a.output).write_text(json.dumps(report, indent=2) + '\n')
print(json.dumps(report, indent=2))
