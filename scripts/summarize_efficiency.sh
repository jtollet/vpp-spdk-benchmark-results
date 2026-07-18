#!/usr/bin/env bash
set -euo pipefail

if [[ $# -ne 1 ]]; then
  echo "usage: $0 <benchmark-directory>" >&2
  exit 2
fi

directory=$1
metadata="$directory/metadata.txt"
cpu_source=${CPU_SOURCE:-system}

case "$cpu_source" in
  system) exact_cpu_key=target_system_busy_cores ;;
  cgroup) exact_cpu_key=target_cgroup_cpu_cores ;;
  process) exact_cpu_key=target_process_cpu_cores ;;
  *)
    echo "invalid CPU_SOURCE: $cpu_source (expected system, cgroup, or process)" >&2
    exit 2
    ;;
esac

if [[ ! -f "$metadata" ]]; then
  echo "missing benchmark metadata: $metadata" >&2
  exit 1
fi

label=$(awk -F= '$1 == "label" { print substr($0, index($0, "=") + 1); exit }' "$metadata")
if [[ -z "$label" ]]; then
  echo "missing label in $metadata" >&2
  exit 1
fi

samples=$(mktemp)
trap 'rm -f "$samples"' EXIT

shopt -s nullglob
json_files=("$directory"/"$label"_*.json)
if ((${#json_files[@]} == 0)); then
  echo "no fio JSON files found in $directory for label $label" >&2
  exit 1
fi

for json in "${json_files[@]}"; do
  base=${json%.json}
  cpu_file="$base.target-cpu-exact.txt"
  cpu_key=$exact_cpu_key
  if [[ ! -s "$cpu_file" && "$cpu_source" == system ]]; then
    cpu_file="$base.target-system-cpu.txt"
    cpu_key=target_system_busy_cores
  fi
  if [[ ! -s "$cpu_file" ]]; then
    echo "missing $cpu_source CPU sample for $json" >&2
    exit 1
  fi

  filename=${json##*/}
  case_name=${filename#"$label"_}
  case_name=${case_name%_r[0-9]*.json}
  cpu=$(awk -F= -v key="$cpu_key" '$1 == key { print $2; exit }' "$cpu_file")
  read -r iops bandwidth errors < <(
    jq -r '[
      ([.jobs[] | (.read.iops + .write.iops)] | add),
      ([.jobs[] | (.read.bw_bytes + .write.bw_bytes)] | add),
      ([.jobs[] | .error] | add)
    ] | @tsv' "$json"
  )
  if [[ "$errors" != 0 || -z "$cpu" || "$cpu" == 0 ]]; then
    echo "invalid benchmark sample: $json" >&2
    exit 1
  fi

  awk -v c="$case_name" -v i="$iops" -v b="$bandwidth" -v p="$cpu" \
    'BEGIN { printf "%s\t%.9f\t%.9f\t%.9f\t%.9f\t%.9f\n", c, i, b, p, i / p, b / p }' \
    >>"$samples"
done

awk -F '\t' '
  function median(kind, name, count,    i, j, tmp, value) {
    for (i = 1; i <= count; i++)
      work[i] = values[kind, name, i]
    for (i = 1; i <= count; i++)
      for (j = i + 1; j <= count; j++)
        if (work[j] < work[i]) {
          tmp = work[i]
          work[i] = work[j]
          work[j] = tmp
        }
    if (count % 2)
      value = work[(count + 1) / 2]
    else
      value = (work[count / 2] + work[count / 2 + 1]) / 2
    delete work
    return value
  }
  {
    name = $1
    if (!(name in seen)) {
      seen[name] = 1
      order[++case_count] = name
    }
    sample_count[name]++
    for (column = 2; column <= 6; column++)
      values[column, name, sample_count[name]] = $column
  }
  END {
    print "case,repetitions,iops,bw_Bps,cpu_cores,iops_per_cpu,bw_Bps_per_cpu"
    for (case_index = 1; case_index <= case_count; case_index++) {
      name = order[case_index]
      count = sample_count[name]
      printf "%s,%u,%.6f,%.0f,%.4f,%.6f,%.0f\n", name, count,
             median(2, name, count), median(3, name, count),
             median(4, name, count), median(5, name, count),
             median(6, name, count)
    }
  }
' "$samples" | sort -t, -k1,1
