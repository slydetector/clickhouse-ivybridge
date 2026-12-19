#!/bin/bash
# Simple ISA gate: start the binary under qemu with an emulated IvyBridge CPU
# and ask it to print the version. If any instruction in the startup path is
# not supported by the emulated CPU (e.g. ungated AVX2/BMI), qemu raises
# SIGILL and the check fails. Fast (~1s) and faithful for CPUID emulation.
#
# Usage: verify-ivybridge.sh <clickhouse-binary>
set -u
BIN=${1:?usage: verify-ivybridge.sh <clickhouse-binary>}
[ -x "$BIN" ] || { echo "not an executable: $BIN"; exit 2; }

echo "== qemu runtime check: qemu-x86_64 -cpu IvyBridge --version =="
timeout 600 qemu-x86_64 -cpu IvyBridge "$BIN" --version
rc=$?
if [ $rc -eq 0 ]; then
  echo "PASS: binary starts and runs under emulated IvyBridge"
else
  echo "FAIL: qemu -cpu IvyBridge --version exited with $rc"
fi
exit $rc
