#!/usr/bin/env bash
set -euo pipefail

repo_dir=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)

check_run() {
  local name=$1
  local expected=$2
  local directory="$repo_dir/raw/$name"
  local json_count exact_count file

  json_count=$(find "$directory" -maxdepth 1 -name '*.json' | wc -l | tr -d ' ')
  exact_count=$(find "$directory" -maxdepth 1 -name '*.target-cpu-exact.txt' | wc -l | tr -d ' ')
  [[ "$json_count" == "$expected" ]] || {
    echo "$name: expected $expected JSON files, found $json_count" >&2
    exit 1
  }
  [[ "$exact_count" == "$expected" ]] || {
    echo "$name: expected $expected exact CPU files, found $exact_count" >&2
    exit 1
  }
  for file in "$directory"/*.json; do
    jq -e '.jobs | length > 0 and all(.[]; .error == 0)' "$file" >/dev/null
  done
  [[ ! -s "$directory/kernel-errors-after.txt" ]] || {
    echo "$name: kernel error filter is not empty" >&2
    exit 1
  }
  echo "$name: $json_count valid fio samples"
}

check_run vpp-spdk-plugin 42
check_run spdk-posix-optimized 42
check_run spdk-io-uring-optimized 42
check_run spdk-xlio-confirmation-1 42
check_run spdk-xlio-confirmation-2 42
check_run diagnostic-posix-zerocopy-threshold-zero 42
check_run diagnostic-io-uring-without-c2h-success 9
check_run 2026-07-19-vpp-spdk-plugin-final 42
check_run 2026-07-19-vpp-spdk-plugin-socket-lockless-rejected 42
check_run 2026-07-19-vpp-spdk-plugin-baseline 42
check_run 2026-07-19-spdk-xlio-reference 42
check_run 2026-07-19-large-io-vpp-spdk-plugin 18
check_run 2026-07-19-large-io-spdk-posix 18
check_run 2026-07-19-large-io-spdk-io-uring 18
check_run 2026-07-19-large-io-spdk-xlio 18

echo "archive validation passed"
