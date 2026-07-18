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
