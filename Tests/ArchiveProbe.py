"""Use the installed Mac library and an isolated, harmless test signature."""
import os
from pathlib import Path
import subprocess
import tempfile
import zipfile

root = Path(__file__).resolve().parents[1]
brew = next(p for p in (Path('/opt/homebrew'), Path('/usr/local'))
            if (p / 'lib/libclamav.12.dylib').exists())
with tempfile.TemporaryDirectory() as tmp:
    work = Path(tmp)
    db = work / 'testdb'
    db.mkdir()
    marker = b"KLAR-ARCHIVE-TEST-2026-ABCDEFGHIJ"
    signature = db / 'local.ndb'
    signature.write_text('Klar.Test:0:*:' + marker.hex() + '\n')
    subprocess.run(['rustc', '--edition','2021','--cfg','klar_archive_test','-O',
                    root / 'Core/av_worker.rs','-o',work / 'worker'], cwd=work, check=True)
    archive = work / 'sample.zip'
    def write(data):
        with zipfile.ZipFile(archive, 'w', compression=zipfile.ZIP_DEFLATED) as z:
            z.writestr('nested/sample.txt', data)
    request = os.fsencode(archive).hex() + '\n'
    env = dict(os.environ, KLAR_READY_SIGNAL='1', CVD_CERTS_DIR=str(brew / 'etc/clamav/certs'))
    with (work / 'probe.log').open('w') as log, subprocess.Popen(['./worker', str(brew)], cwd=work, text=True, env=env,
                          stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=log) as worker:
        def expect(response, alert=False):
            worker.stdin.write(request)
            worker.stdin.flush()
            if alert:
                assert worker.stdout.readline().startswith('F ' + request.strip() + ' ')
            actual = worker.stdout.readline().strip()
            assert actual == response, (actual, response)
        write(b'a' * len(marker))
        expect('D 1 0 0 0')
        expect('D 0 1 0 0')
        write(marker)
        expect('D 1 0 0 0', True)
        expect('D 1 0 0 0', True)
        signature.write_text(signature.read_text() + '\n')
        expect('RELOAD')
        assert worker.wait(timeout=10) == 0
    phases=[line for line in (work / 'probe.log').read_text().splitlines() if line.startswith('KLAR_AV_')]
    assert phases == ['KLAR_AV_COMPILING','KLAR_AV_READY'], phases
    decisions = [s for s in (work / 'probe.log').read_text().splitlines() if s.startswith('verified decision')]
    assert decisions == ['verified decision 0', 'verified decision 1', 'verified decision 1'], decisions
    print('OK: archive, cache, changed file, repeat alert, signature reload')
    # Exercise the process boundary with the same compressed fixture.
    subprocess.run([root / 'Endpoint/check.command'], cwd=root, check=True)
    (work / 'fdworker').symlink_to(root / '.checks/fdworker')
    signature.write_text('Klar.Test:0:*:' + marker.hex() + '\n')
    subprocess.run([root / '.checks/fdprobe', str(brew)], cwd=work, env=env, check=True, timeout=15)
