#!/usr/bin/env bash
set -euo pipefail

if [[ $# -ne 4 ]]; then
  echo "usage: $0 <label> <nvme-device> <output-directory> <target-pid>" >&2
  exit 2
fi

label=$1
device=$2
output_dir=$3
target_pid=$4
initiator=${INITIATOR:?set INITIATOR to the initiator SSH destination}
target=${TARGET:?set TARGET to the target SSH destination}
runtime=${RUNTIME:-12}
ramp_time=${RAMP_TIME:-3}
repetitions=${REPETITIONS:-3}
cpu_list=${CPU_LIST:-0,4,8,12,16,20,24,28}
single_job_cpu=${SINGLE_JOB_CPU:-0}
invalidate=${INVALIDATE:-1}
ioengine=${IOENGINE:-libaio}
case_list=${CASE_LIST:-}
journal_start=$(ssh "$initiator" date -Iseconds)
latent_timeout_wait=${LATENT_TIMEOUT_WAIT:-35}
# fio may spend substantial time draining large outstanding I/O after its
# nominal runtime.  Keep a hard bound, but leave enough headroom that a valid
# 1 MiB run is not killed during teardown.
fio_timeout=${FIO_TIMEOUT:-$((runtime + ramp_time + 105))}
target_ncpus=$(ssh "$target" nproc)
target_clk_tck=$(ssh "$target" getconf CLK_TCK)
legacy_cpu_monitors=${LEGACY_CPU_MONITORS:-0}

mkdir -p "$output_dir"

{
  echo "label=$label"
  echo "device=$device"
  echo "runtime=$runtime"
  echo "ramp_time=$ramp_time"
  echo "repetitions=$repetitions"
  echo "cpu_list=$cpu_list"
  echo "single_job_cpu=$single_job_cpu"
  echo "invalidate=$invalidate"
  echo "ioengine=$ioengine"
  echo "case_list=${case_list:-all}"
  echo "target_pid=$target_pid"
  echo "journal_start=$journal_start"
  echo "latent_timeout_wait=$latent_timeout_wait"
  echo "fio_timeout=$fio_timeout"
  echo "target_ncpus=$target_ncpus"
  echo "target_clk_tck=$target_clk_tck"
  echo "legacy_cpu_monitors=$legacy_cpu_monitors"
  echo "initiator=$initiator"
  echo "target=$target"
  date -Iseconds
  ssh "$initiator" "fio --version; nvme version"
  ssh "$target" "ps -o pid,psr,pcpu,comm -p $target_pid -L"
} >"$output_dir/metadata.txt"

run_case() {
  local name=$1
  local rw=$2
  local bs=$3
  local iodepth=$4
  local jobs=$5
  local mix_read=${6:-}
  local rep output cpu_output cpu_samples cpu_monitor_pid
  local system_cpu_output system_cpu_samples system_cpu_monitor_pid
  local exact_before exact_after exact_output
  local -a args

  if [[ -n "$case_list" ]]; then
    case ",$case_list," in
      *",$name,"*) ;;
      *) return ;;
    esac
  fi

  for rep in $(seq 1 "$repetitions"); do
    output="$output_dir/${label}_${name}_r${rep}.json"
    cpu_output="$output_dir/${label}_${name}_r${rep}.target-cpu.txt"
    cpu_samples="$output_dir/${label}_${name}_r${rep}.target-pidstat.txt"
    system_cpu_output="$output_dir/${label}_${name}_r${rep}.target-system-cpu.txt"
    system_cpu_samples="$output_dir/${label}_${name}_r${rep}.target-mpstat.txt"
    exact_before="$output_dir/${label}_${name}_r${rep}.target-cpu-exact-before.txt"
    exact_after="$output_dir/${label}_${name}_r${rep}.target-cpu-exact-after.txt"
    exact_output="$output_dir/${label}_${name}_r${rep}.target-cpu-exact.txt"
    if [[ ${RESUME:-0} == 1 && -s "$output" && -s "$exact_output" ]] &&
       jq -e '.jobs | length > 0 and all(.[]; .error == 0)' "$output" >/dev/null; then
      echo "[$label] $name repetition $rep/$repetitions already complete"
      continue
    fi
    echo "[$label] $name repetition $rep/$repetitions"
    args=(
      --name="$name"
      --filename="$device"
      --rw="$rw"
      --bs="$bs"
      --ioengine="$ioengine"
      --direct=1
      --iodepth="$iodepth"
      --numjobs="$jobs"
      --size=1800m
      --time_based=1
      --runtime="$runtime"
      --ramp_time="$ramp_time"
      --group_reporting=1
      --norandommap=1
      --randrepeat=0
      --invalidate="$invalidate"
      --clat_percentiles=1
      --percentile_list=50:90:95:99:99.9:99.99
      --eta=never
      --output-format=json
    )
    if [[ -n "$mix_read" ]]; then
      args+=(--rwmixread="$mix_read")
    fi

    ssh "$target" "
      read uptime_s unused </proc/uptime
      process_ticks=\$(awk '{ print \$14 + \$15 }' /proc/$target_pid/stat)
      cgroup_path=\$(awk -F: '\$1 == \"0\" { print \$3 }' /proc/$target_pid/cgroup)
      cgroup_usec=\$(awk '\$1 == \"usage_usec\" { print \$2 }' /sys/fs/cgroup\"\$cgroup_path\"/cpu.stat)
      awk -v uptime_s=\"\$uptime_s\" -v process_ticks=\"\$process_ticks\" \
          -v cgroup_usec=\"\$cgroup_usec\" '
        /^cpu / {
          busy = \$2 + \$3 + \$4 + \$7 + \$8 + \$9
          total = busy + \$5 + \$6
          printf \"%.2f %.0f %.0f %.0f %.0f\\n\", uptime_s, process_ticks,
                 cgroup_usec, busy, total
          exit
        }' /proc/stat
    " >"$exact_before"
    if [[ "$legacy_cpu_monitors" == 1 ]]; then
      ssh "$target" "pidstat -h -p $target_pid 1" >"$cpu_samples" &
      cpu_monitor_pid=$!
      ssh "$target" "mpstat -P ALL 1" >"$system_cpu_samples" &
      system_cpu_monitor_pid=$!
    fi
    if ((jobs == 1)); then
      ssh "$initiator" sudo timeout --kill-after=5s "${fio_timeout}s" \
        taskset -c "$single_job_cpu" fio "${args[@]}" >"$output"
    else
      args+=(--cpus_allowed="$cpu_list" --cpus_allowed_policy=split)
      ssh "$initiator" sudo timeout --kill-after=5s "${fio_timeout}s" \
        fio "${args[@]}" >"$output"
    fi
    ssh "$target" "
      read uptime_s unused </proc/uptime
      process_ticks=\$(awk '{ print \$14 + \$15 }' /proc/$target_pid/stat)
      cgroup_path=\$(awk -F: '\$1 == \"0\" { print \$3 }' /proc/$target_pid/cgroup)
      cgroup_usec=\$(awk '\$1 == \"usage_usec\" { print \$2 }' /sys/fs/cgroup\"\$cgroup_path\"/cpu.stat)
      awk -v uptime_s=\"\$uptime_s\" -v process_ticks=\"\$process_ticks\" \
          -v cgroup_usec=\"\$cgroup_usec\" '
        /^cpu / {
          busy = \$2 + \$3 + \$4 + \$7 + \$8 + \$9
          total = busy + \$5 + \$6
          printf \"%.2f %.0f %.0f %.0f %.0f\\n\", uptime_s, process_ticks,
                 cgroup_usec, busy, total
          exit
        }' /proc/stat
    " >"$exact_after"
    awk -v hz="$target_clk_tck" -v cpus="$target_ncpus" '
      NR == FNR {
        before_uptime = $1
        before_process = $2
        before_cgroup = $3
        before_busy = $4
        before_total = $5
        next
      }
      {
        elapsed = $1 - before_uptime
        process_cores = (($2 - before_process) / hz) / elapsed
        cgroup_cores = (($3 - before_cgroup) / 1000000) / elapsed
        system_cores = cpus * (($4 - before_busy) / ($5 - before_total))
        printf "elapsed_seconds=%.4f\n", elapsed
        printf "target_process_cpu_cores=%.6f\n", process_cores
        printf "target_cgroup_cpu_cores=%.6f\n", cgroup_cores
        printf "target_system_busy_cores=%.6f\n", system_cores
      }
    ' "$exact_before" "$exact_after" >"$exact_output"
    if [[ "$legacy_cpu_monitors" == 1 ]]; then
      kill "$cpu_monitor_pid" 2>/dev/null || true
      wait "$cpu_monitor_pid" 2>/dev/null || true
      kill "$system_cpu_monitor_pid" 2>/dev/null || true
      wait "$system_cpu_monitor_pid" 2>/dev/null || true
      awk '$1 ~ /^[0-9][0-9]:/ && $8 ~ /^[0-9.]+$/ { sum += $8; n++ }
           END {
             if (!n) exit 1;
             printf "samples=%u\ntarget_cpu_percent=%.2f\ntarget_cpu_cores=%.4f\n",
                    n, sum / n, sum / n / 100;
           }' "$cpu_samples" >"$cpu_output"
      awk -v cpus="$target_ncpus" '
           $NF ~ /^[0-9.]+$/ {
             for (i = 1; i <= NF; i++)
               if ($i == "all") {
                 busy += 100 - $NF;
                 n++;
                 break;
               }
           }
           END {
             if (!n) exit 1;
             printf "samples=%u\ntarget_system_busy_percent=%.2f\ntarget_system_busy_cores=%.4f\n",
                    n, busy / n, cpus * busy / n / 100;
           }' "$system_cpu_samples" >"$system_cpu_output"
    fi
    jq -e '.jobs | length > 0 and all(.[]; .error == 0)' "$output" >/dev/null
    sleep 1
  done
}

run_case rr4k_qd1_j1 randread 4k 1 1
run_case rw4k_qd1_j1 randwrite 4k 1 1
run_case mix4k_qd1_j1 randrw 4k 1 1 70
run_case rr4k_qd32_j1 randread 4k 32 1
run_case rw4k_qd32_j1 randwrite 4k 32 1
run_case rr4k_qd32_j8 randread 4k 32 8
run_case rw4k_qd32_j8 randwrite 4k 32 8
run_case mix4k_qd32_j8 randrw 4k 32 8 70
run_case rr16k_qd32_j8 randread 16k 32 8
run_case rw16k_qd32_j8 randwrite 16k 32 8
run_case read128k_qd32_j6 read 128k 32 6
run_case write128k_qd32_j6 write 128k 32 6
run_case read1m_qd16_j4 read 1m 16 4
run_case write1m_qd16_j4 write 1m 16 4

sleep "$latent_timeout_wait"
ssh "$initiator" "sudo journalctl -k --since '$journal_start' --no-pager" \
  >"$output_dir/kernel-journal-new.txt"
grep -Ei 'unsupported pdu|I/O.*error|reset|reconnect|controller is down|queue.*timeout' \
  "$output_dir/kernel-journal-new.txt" >"$output_dir/kernel-errors-after.txt" || true
ssh "$initiator" "sudo nvme list-subsys" >"$output_dir/nvme-subsystems-after.txt"
echo "[$label] benchmark complete"
