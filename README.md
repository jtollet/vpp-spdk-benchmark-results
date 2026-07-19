# VPP/SPDK NVMe/TCP benchmark results

This repository contains anonymized raw data and reproducible analysis for a
physical 100 GbE NVMe/TCP comparison on NVIDIA BlueField-3.

The central result is clear: in the fully matched large-I/O matrix, the
in-process VPP/SPDK plugin is the fastest option and the most CPU-efficient
option for every tested workload. It wins 6/6 against standalone SPDK/POSIX,
SPDK/io_uring, and SPDK/XLIO.

## The four approaches

| Target | TCP data path | Integration model |
|---|---|---|
| **VPP/SPDK plugin** | VPP HostStack over native mlx5 RDMA-DV | SPDK NVMf runs inside VPP; native SPDK thread APIs are polled by four VPP workers |
| SPDK/POSIX | Linux kernel TCP | Standalone `nvmf_tgt` using SPDK POSIX sockets |
| SPDK/io_uring | Linux kernel TCP | Standalone `nvmf_tgt` using the SPDK io_uring socket backend |
| SPDK/XLIO | XLIO userspace TCP offload | Standalone `nvmf_tgt` with XLIO interposed on the POSIX socket API |

All four targets in the new matrix use SPDK 26.05, four polling
workers/reactors pinned to CPUs 2-5, the same malloc-backed SPDK bdevs, the
same NVMf queue configuration, four NVMe/TCP paths, and the same fio placement.
XLIO is version 3.70.3 and uses its tuned `nvme_bf3` profile.

## Physical topology

```text
x86_64 fio initiator                          BlueField-3 target
+----------------------+     100 GbE      +---------------------------+
| Linux NVMe/TCP       |==================| one of four target stacks |
| four paths, MTU 9000 |  direct Ethernet | four workers/reactors     |
+----------------------+                  +---------------------------+
```

There is no TAP or virtual Ethernet device in the data path. VPP uses its
native mlx5 RDMA-DV driver. MTU 9000 is configured both on the VPP interface
and in the HostStack TCP section; TSO is enabled and GRO is disabled.

## Headline: large-I/O CPU efficiency

The primary metric is GB/s per whole-system busy CPU core on the target. It
counts reactor/worker CPU as well as kernel TCP, softirq, interrupt, and other
asynchronous target work. This avoids making POSIX or io_uring appear cheaper
by counting only the standalone SPDK process.

Each point below is the median of three valid fio runs. The workload uses four
jobs at QD2 per job. Fio request sizes are 2, 4, and 8 MiB, giving 16, 32, and
64 MiB of aggregate data in flight. The qualified target retains a 1 MiB NVMe
maximum I/O size, so Linux splits the large fio requests into NVMe commands no
larger than 1 MiB.

| Workload | **VPP/SPDK plugin** | SPDK/POSIX | SPDK/io_uring | SPDK/XLIO | Winner |
|---|---:|---:|---:|---:|---|
| Read 2 MiB | **1.943 GB/s/core** | 1.170 | 1.131 | 1.256 | **Plugin** |
| Read 4 MiB | **1.705 GB/s/core** | 1.250 | 1.244 | 1.311 | **Plugin** |
| Read 8 MiB | **1.585 GB/s/core** | 1.270 | 1.267 | 1.310 | **Plugin** |
| Write 2 MiB | **1.312 GB/s/core** | 0.419 | 0.360 | 1.027 | **Plugin** |
| Write 4 MiB | **1.203 GB/s/core** | 0.479 | 0.341 | 0.964 | **Plugin** |
| Write 8 MiB | **1.197 GB/s/core** | 0.475 | 0.349 | 0.935 | **Plugin** |

The plugin wins every row. Its geometric-mean advantage in whole-system CPU
efficiency is:

| Comparator | Plugin efficiency ratio | Plugin raw-throughput ratio | Plugin wins |
|---|---:|---:|---:|
| SPDK/POSIX | **1.956x** | **1.527x** | **6/6** |
| SPDK/io_uring | **2.251x** | **1.869x** | **6/6** |
| SPDK/XLIO | **1.306x** | **1.321x** | **6/6** |

## Raw throughput

CPU normalization does not hide a throughput tradeoff: the plugin also has
the highest raw bandwidth in every large-I/O workload.

| Workload | **VPP/SPDK plugin** | SPDK/POSIX | SPDK/io_uring | SPDK/XLIO |
|---|---:|---:|---:|---:|
| Read 2 MiB | **7.967 GB/s** | 5.832 | 5.499 | 5.109 |
| Read 4 MiB | **7.050 GB/s** | 6.345 | 6.152 | 5.297 |
| Read 8 MiB | **6.495 GB/s** | 6.440 | 6.295 | 5.294 |
| Write 2 MiB | **5.361 GB/s** | 2.229 | 1.817 | 4.158 |
| Write 4 MiB | **4.938 GB/s** | 2.655 | 1.689 | 3.896 |
| Write 8 MiB | **4.925 GB/s** | 2.667 | 1.713 | 3.852 |

All four matrices contain 18/18 valid fio JSON samples, zero fio job errors,
18 exact CPU samples, and an empty filtered kernel-error report.

See the [matched large-I/O report](reports/BF3_LARGE_IO_FOUR_BACKEND_20260719.md)
for configuration details, per-comparator ratios, and qualification notes.

## Broader workload matrix

The earlier fourteen-workload campaign covers QD1 latency-sensitive traffic,
4 KiB random I/O, 16 KiB random I/O, 128 KiB sequential I/O, and 1 MiB
sequential I/O. Its geometric-mean whole-system efficiency also ranks the
VPP/SPDK plugin first:

| Comparator | Plugin efficiency ratio | Plugin wins |
|---|---:|---:|
| SPDK/POSIX, optimized | 2.999x | 13/14 |
| SPDK/io_uring, optimized | 2.858x | 13/14 |
| SPDK/XLIO, confirmation run | 1.357x | 10/14 |

This older matrix used SPDK 26.09-pre for its standalone targets and is kept as
a separate qualification campaign. It does not support the claim that the
plugin wins every individual small-I/O workload: the remaining exceptions are
documented in the
[full backend report](reports/BF3_BACKEND_COMPARISON_20260718.md). The new
large-I/O matrix is version-matched and does support a 6/6 absolute win.

## Why the plugin wins here

The plugin combines SPDK's asynchronous NVMf processing with VPP's polled
userspace TCP data path. SPDK is polled through its native external-thread APIs
on the owner VPP worker. Receive placement and completion publication stay on
that worker, and the extended FIFO provisioning API allows multiple
non-overlapping asynchronous reads to target FIFO regions before ordered
publication. This removes the standalone socket/kernel boundary while keeping
session affinity.

The benchmark does not infer zero copies from throughput alone. It reports the
configured direct receive path and validates results using measured end-to-end
behavior and whole-system CPU counters.

## Repository contents

- `raw/`: anonymized fio JSON and exact CPU counters for every retained run.
- `derived/`: per-workload medians and pairwise comparison CSV files.
- `reports/`: detailed findings and qualification notes.
- `configurations/`: public, redacted descriptions of the tested targets.
- `article-assets/`: publication-ready architecture, topology, and result figures.
- `scripts/`: benchmark, summarization, comparison, and validation scripts.
- `MANIFEST.sha256`: checksums generated after the privacy audit.

## Reproduce the new comparison

Validate every archived matrix:

```bash
./scripts/validate_archive.sh
```

Summarize the plugin using whole-system CPU:

```bash
CPU_SOURCE=system ./scripts/summarize_efficiency.sh \
  raw/2026-07-19-large-io-vpp-spdk-plugin
```

Compare it with XLIO:

```bash
./scripts/compare_efficiency.sh \
  raw/2026-07-19-large-io-vpp-spdk-plugin \
  raw/2026-07-19-large-io-spdk-xlio system
```

Read [the methodology](METHODOLOGY.md) and [the sanitization record](SANITIZATION.md)
before reusing or publishing the numbers.
