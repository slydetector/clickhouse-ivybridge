#!/bin/bash
# Verify that a ClickHouse binary is Ivy Bridge-safe.
#
# Usage: verify-ivybridge.sh <clickhouse-binary> [build-directory]
#
# Gate 2 (always): qemu runtime proof — run real query workloads under
#   `-cpu IvyBridge` (faithful CPUID emulation). Authoritative gate.
# Gate 1 (only when build-directory is given): static scan of every linked
#   object for AVX2+/BMI instructions. The baseline compiles with
#   -march=ivybridge (no AVX2), so any ymm/zmm or scalar BMI instruction must
#   live in a runtime-dispatch-gated object (contrib libs with their own CPUID
#   checks, or ClickHouse's Deflate CRC32 tiers guarded by
#   `features.avx2 && features.vpclmulqdq`). Ungated occurrences = FAIL.
set -u
BIN=${1:?usage: verify-ivybridge.sh <clickhouse-binary> [build-directory]}
BUILD=${2:-}
[ -x "$BIN" ] || { echo "not an executable: $BIN"; exit 2; }
fails=0

if [ -n "$BUILD" ]; then
  echo "== gate 1: static object scan =="
  # Objects allowed to contain AVX2+/BMI instructions (all runtime-dispatched):
  ALLOW='StringZilla-cmake|SimSIMD-cmake|simdjson-cmake|croaring-cmake|openssl-cmake|zxc-cmake|libllvmlibc-cmake|llvm-project-cmake|IO/Deflate'
  while IFS= read -r o; do
    echo "$o" | grep -qE "$ALLOW" && continue
    if objdump -d --no-show-raw-insn "$o" 2>/dev/null | \
       grep -qE '\byymm[0-9]+|\bzmm[0-9]+|\t(andn|bzhi|lzcnt|movbe|pdep|pext|rorx|sarx|shlx|shrx|adcx|mulx)\b'; then
      echo "  FAIL: ungated AVX2+/BMI code in: $o"
      fails=1
    fi
  done < <(find "$BUILD" -name '*.o' -path '*/src/*' -o -name '*.o' -path '*/programs/*' | sort)
  [ $fails -eq 0 ] && echo "  OK: all AVX2+/BMI code is in dispatch-gated objects"
else
  echo "== gate 1: skipped (no build-directory given) =="
fi

echo "== gate 2: qemu runtime proof (-cpu IvyBridge) =="
run_q() {
  local q="$1" expect="${2:-}" out rc
  out=$(timeout 600 qemu-x86_64 -cpu IvyBridge "$BIN" local -q "$q" 2>&1); rc=$?
  if [ $rc -ne 0 ]; then
    echo "  FAIL (exit $rc): $q"; echo "    $(echo "$out" | tail -1)"; fails=1; return
  fi
  if [ -n "$expect" ] && ! echo "$out" | grep -q "$expect"; then
    echo "  FAIL (unexpected output): $q"; echo "    got: $(echo "$out" | tail -1)"; fails=1; return
  fi
  echo "  OK: $q"
}
run_q "SELECT 1" "1"
run_q "SELECT count() FROM numbers(10000000)" "10000000"
run_q "SELECT sum(number), max(length(toString(number))) FROM numbers(1000000)" "499999500000"
run_q "SELECT sum(cityHash64(toString(number))) FROM numbers(1000000)" ""
run_q "SELECT sum(length(upper('some test string'))) FROM numbers(1000000)" "16000000"

[ $fails -eq 0 ] && echo "ALL GATES PASS" || echo "GATES FAILED"
exit $fails
