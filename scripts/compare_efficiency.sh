#!/usr/bin/env bash
set -euo pipefail

if [[ $# -ne 3 ]]; then
  echo "usage: $0 <numerator-directory> <denominator-directory> <system|cgroup|process>" >&2
  exit 2
fi

numerator=$1
denominator=$2
cpu_source=$3
export CPU_SOURCE=$cpu_source
script_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
numerator_csv=$(mktemp)
denominator_csv=$(mktemp)
trap 'rm -f "$numerator_csv" "$denominator_csv"' EXIT

CPU_SOURCE=$cpu_source "$script_dir/summarize_efficiency.sh" "$numerator" >"$numerator_csv"
CPU_SOURCE=$cpu_source "$script_dir/summarize_efficiency.sh" "$denominator" >"$denominator_csv"

awk -F, '
  BEGIN {
    OFS = ","
    print "case,numerator_iops,denominator_iops,raw_ratio,numerator_cpu_cores,denominator_cpu_cores,numerator_iops_per_cpu,denominator_iops_per_cpu,efficiency_ratio"
  }
  NR == FNR {
    if (FNR == 1) next
    niops[$1] = $3
    ncpu[$1] = $5
    neff[$1] = $6
    next
  }
  FNR == 1 { next }
  {
    name = $1
    if (!(name in niops)) {
      print "missing numerator case: " name > "/dev/stderr"
      exit 1
    }
    raw = niops[name] / $3
    eff = neff[name] / $6
    printf "%s,%.6f,%.6f,%.6f,%.4f,%.4f,%.6f,%.6f,%.6f\n", \
           name, niops[name], $3, raw, ncpu[name], $5, neff[name], $6, eff
    raw_log += log(raw)
    eff_log += log(eff)
    raw_wins += raw > 1
    eff_wins += eff > 1
    count++
  }
  END {
    if (count == 0) exit 1
    printf "SUMMARY,cases=%u,raw_geomean_ratio=%.6f,raw_wins=%u,efficiency_geomean_ratio=%.6f,efficiency_wins=%u,cpu_source=%s\n", \
           count, exp(raw_log / count), raw_wins, exp(eff_log / count), eff_wins, ENVIRON["CPU_SOURCE"] > "/dev/stderr"
  }
' "$numerator_csv" "$denominator_csv"
