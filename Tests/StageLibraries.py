"""Prepare local copies for an isolated KlarAV build. Never modify Homebrew."""
from pathlib import Path
import shutil
import subprocess
import sys

target = Path(sys.argv[1])
target.mkdir(parents=True, exist_ok=False)
brew = next(p for p in (Path('/opt/homebrew'), Path('/usr/local'))
            if (p / 'opt/clamav/lib/libclamav.12.dylib').exists())
sources = {}

def stage(path):
    src = path.resolve(strict=True)
    if brew not in src.parents or path.suffix != '.dylib':
        raise ValueError(path)
    if path.name in sources:
        if sources[path.name] != src:
            raise ValueError(f'Conflicting libraries: {path}')
        return
    sources[path.name] = src
    dest = target / path.name
    shutil.copyfile(src, dest)
    changes = ['-id', '@loader_path/' + path.name]
    deps = subprocess.check_output(['otool', '-L', src], text=True).splitlines()[2:]
    for row in deps:
        dep = row.strip().split(' (compatibility version')[0]
        if dep.startswith(('/usr/lib/', '/System/Library/')):
            continue
        child = Path(dep)
        if dep.startswith(('@loader_path/', '@rpath/')):
            child = src.parent / child.name
        stage(child)
        changes += ['-change', dep, '@loader_path/' + child.name]
    subprocess.run(['install_name_tool', *changes, dest], check=True)
    subprocess.run(['codesign', '--force', '-s', '-', dest], check=True)
    print(src, '->', dest)

stage(brew / 'opt/clamav/lib/libclamav.12.dylib')
