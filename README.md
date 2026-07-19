# VPP/SPDK NVMe/TCP benchmark results

This repository contains the anonymized raw data and reproducible analysis for
a physical 100 GbE NVMe/TCP comparison on NVIDIA BlueField-3.

All qualified targets use four polling cores pinned to the same CPUs. The
primary metric is throughput per whole-system busy CPU core, so kernel TCP and
softirq work used by POSIX and io_uring is counted rather than hidden outside
the SPDK process cgroup.

## Headline result

Across fourteen workloads, the VPP/SPDK in-process plugin has the highest
geometric-mean whole-system efficiency:

| Comparator | Plugin efficiency ratio | Plugin wins |
|---|---:|---:|
| SPDK/POSIX, optimized | 2.999x | 13/14 |
| SPDK/io_uring, optimized | 2.858x | 13/14 |
| SPDK/XLIO, confirmation run | 1.357x | 10/14 |

The important exception is 1 MiB sequential read: the plugin reaches
1.631 GB/s/core, versus 2.095 GB/s/core for POSIX and 2.025 GB/s/core for
io_uring. The data therefore supports broad superiority, but not a claim that
the plugin wins every individual workload.

## 2026-07-19 WIP lock qualification

A separate SPDK 26.05 checkpoint qualifies the latest Gerrit WIP plugin. The
retained implementation uses direct per-worker session lookup and lockless
owner-thread group queues, while keeping socket-state locks. It is 1.074x more
efficient than its pre-optimization baseline using whole-system CPU.

Against the prior four-reactor XLIO reference it reaches 1.364x geometric-mean
whole-system efficiency and wins 11/14 workloads. The three QD1 workloads
remain behind. Because the XLIO reference was collected the previous day with
a longer runtime, this is an interim reference comparison, not the final
matched-run blog result. See
[the lock qualification report](reports/BF3_PLUGIN_LOCK_QUALIFICATION_20260719.md).

## Repository contents

- `raw/`: fio JSON and exact before/after CPU counters for each run.
- `derived/`: per-workload medians and pairwise comparison CSV files.
- `reports/`: detailed findings and qualification notes.
- `configurations/`: public, redacted configuration description.
- `scripts/`: benchmark, summarization, comparison, and validation scripts.
- `MANIFEST.sha256`: checksums generated after the privacy audit.

Qualified matrices contain 42 fio samples each: fourteen workloads, three
repetitions. Diagnostic datasets are explicitly named and are not used for the
headline comparison.

## Reproduce the analysis

Validate all archived runs:

```bash
./scripts/validate_archive.sh
```

Summarize one run using whole-system CPU:

```bash
CPU_SOURCE=system ./scripts/summarize_efficiency.sh \
  raw/vpp-spdk-plugin
```

Compare the plugin with optimized POSIX:

```bash
./scripts/compare_efficiency.sh \
  raw/vpp-spdk-plugin \
  raw/spdk-posix-optimized system
```

See [the detailed report](reports/BF3_BACKEND_COMPARISON_20260718.md) and
[the methodology](METHODOLOGY.md) before reusing the numbers.
