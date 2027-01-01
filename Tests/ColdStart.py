"""Time database loading separately from scanning with a fresh macOS worker."""
import os
from pathlib import Path
import subprocess
import resource
import sys
from statistics import median, quantiles
import tempfile
from time import monotonic

brew = next(p for p in (Path('/opt/homebrew'), Path('/usr/local'))
            if (p / 'lib/libclamav.12.dylib').exists())
env = dict(os.environ, CVD_CERTS_DIR=str(brew / 'etc/clamav/certs'))
with tempfile.TemporaryDirectory() as tmp:
    folder = Path(tmp)
    for i in range(6000):
        (folder / f'{i}.txt').write_text(f'Ordinary harmless file for testing {i}')
    rounds=int(os.environ.get("KLAR_ROUNDS","1"))
    if rounds < 1: raise ValueError("KLAR_ROUNDS must be positive")
    for exe in sys.argv[1:] or ['Klar.app/Contents/MacOS/KlarAV']:
        samples={}
        for iteration in range(rounds):
            print(exe, flush=True)
            (folder / '123.txt').write_text('Ordinary harmless file for testing 123')
            before = resource.getrusage(resource.RUSAGE_CHILDREN)
            start = monotonic()
            with subprocess.Popen([exe, str(brew), "--foreground"], text=True, env=env, stdin=subprocess.PIPE,
                                  stdout=subprocess.PIPE) as worker:
                for label, expected in [('load','0 0'),('first','6000 0'),('repeat','0 6000'),('changed','1 5999')]:
                    if label == 'changed':
                        (folder / '123.txt').write_text('changed content')
                    request = '' if label == 'load' else os.fsencode(folder).hex()
                    worker.stdin.write(request + '\n')
                    worker.stdin.flush()
                    result = worker.stdout.readline().strip()
                    elapsed=monotonic()-start
                    samples.setdefault(label,[]).append(elapsed)
                    print(label, round(elapsed,3), result, flush=True)
                    assert result == f'D {expected} 0 0', result
                    start = monotonic()
                worker.stdin.close()
                assert worker.wait(timeout=30) == 0
            after = resource.getrusage(resource.RUSAGE_CHILDREN)
            cpu = after.ru_utime + after.ru_stime - before.ru_utime - before.ru_stime
            # Darwin reports bytes, and ru_maxrss is the maximum across all children.
            print(f"worker CPU={cpu:.3f}s peak RSS across runs={after.ru_maxrss / 2**20:.1f} MiB")

        for label,values in samples.items():
            p95=f"{quantiles(values,n=100,method='inclusive')[94]:.3f}s" if rounds>=20 else "n/a"
            print(f"{label} n={rounds} median={median(values):.3f}s p95={p95}")
