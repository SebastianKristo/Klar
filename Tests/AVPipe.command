#!/bin/zsh
# Verify that a short reply on a pipe that remains open completes immediately.
set -eu
cd "${0:A:h:h}"
mkdir -p .checks/pipe
./Core/build.command
swiftc -import-objc-header Core/scan.h .checks/libklar.a ResidentAV.swift Tests/AVProbe.swift -o .checks/pipe/probe
cat > .checks/pipe/KlarAV <<'WORKER'
#!/bin/sh
echo "warning: KLAR_AV_READY" >&2
printf KLAR_AV_COMP >&2
echo ILING >&2
read -r request
echo KLAR_AV_READY >&2
if [ -z "$request" ]; then
    echo 'D 0 0 0 0'
    read -r request
fi
echo 'D 1 0 0'
read -r request
echo 'D 0 1 0 4'
read -r request
echo 'D 1 0 0'
read -r request
echo 'D 0 1 0 0'
read -r request
echo 'D 0 0 0 0'
read -r request
echo 'D 0 0 0 1'
read -r request
test -z "$request" || exit 1
echo RELOAD
WORKER
chmod +x .checks/pipe/KlarAV
python3 -c 'import subprocess; subprocess.run([".checks/pipe/probe"], timeout=15, check=True)'
