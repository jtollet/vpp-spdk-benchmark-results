# BF3 matched large-I/O four-backend comparison

Date: 2026-07-19

## Result

The VPP/SPDK in-process plugin is the raw-throughput and whole-system
CPU-efficiency winner for all six qualified workloads. The result is matched
across SPDK version, polling-core count, core placement, physical link, MTU,
NVMf configuration, storage backend, initiator placement, and fio parameters.

| Comparator | Raw geomean ratio | Raw wins | System-efficiency geomean ratio | Efficiency wins |
|---|---:|---:|---:|---:|
| Plugin / SPDK-POSIX | 1.527x | 6/6 | 1.956x | 6/6 |
| Plugin / SPDK-io_uring | 1.869x | 6/6 | 2.251x | 6/6 |
| Plugin / SPDK-XLIO | 1.321x | 6/6 | 1.306x | 6/6 |

## Compared targets

- VPP/SPDK plugin: SPDK 26.05 NVMf embedded in VPP, VPP HostStack TCP, native
  mlx5 RDMA-DV, and native `spdk_thread_poll()` integration on four VPP
  workers.
- SPDK/POSIX: standalone SPDK 26.05 `nvmf_tgt` with Linux kernel TCP and the
  SPDK POSIX socket backend.
- SPDK/io_uring: the same standalone SPDK 26.05 build with the SPDK io_uring
  socket backend.
- SPDK/XLIO: the same standalone SPDK 26.05 build with XLIO 3.70.3 interposed
  on the POSIX socket API and its `nvme_bf3` profile.

XLIO does not implement `SO_RCVLOWAT`. A minimal compatibility patch treats
`ENOPROTOOPT` as success only when SPDK requests a one-byte receive low-water
mark, which is already the default socket behavior. Native POSIX successfully
applies the option and does not take this fallback. The patch does not alter
the VPP socket backend. The exact
[compatibility patch](../configurations/spdk-26.05-xlio-rcvlowat.patch) is
archived with the results.

## Common controls

- Physical 100 GbE direct Ethernet link; no TAP device.
- x86_64 Linux NVMe/TCP initiator and BlueField-3 target.
- Four NVMe/TCP paths and MTU 9000 end to end.
- Four target polling workers/reactors pinned to CPUs 2-5.
- Same initiator CPU set for all four matrices.
- Same malloc-backed SPDK bdevs, TCP transport settings, and queue limits.
- TSO enabled and GRO disabled for VPP and kernel TCP.
- VPP packet MTU 9000 and HostStack TCP MTU 9000.
- Fio 3.36, libaio, direct I/O, 3-second ramp, 12-second measurement, and
  three repetitions.
- Four fio jobs at QD2 per job.

Fio request sizes are 2, 4, and 8 MiB, producing 16, 32, and 64 MiB of
aggregate data in flight. The qualified target uses `max_io_size=1 MiB`, so
the Linux NVMe initiator splits each larger fio request into NVMe commands no
larger than 1 MiB. These results describe large application-level transfers,
not single multi-megabyte NVMe commands.

## Whole-system CPU efficiency

| Workload | Plugin GB/s/core | POSIX GB/s/core | io_uring GB/s/core | XLIO GB/s/core |
|---|---:|---:|---:|---:|
| Read 2 MiB | **1.943** | 1.170 | 1.131 | 1.256 |
| Read 4 MiB | **1.705** | 1.250 | 1.244 | 1.311 |
| Read 8 MiB | **1.585** | 1.270 | 1.267 | 1.310 |
| Write 2 MiB | **1.312** | 0.419 | 0.360 | 1.027 |
| Write 4 MiB | **1.203** | 0.479 | 0.341 | 0.964 |
| Write 8 MiB | **1.197** | 0.475 | 0.349 | 0.935 |

The denominator is the median aggregate busy CPU on the entire target during
each sample. Median target usage was approximately 4.10 busy cores for the
plugin, 4.96-5.55 for POSIX, 4.87-5.25 for io_uring, and 4.04-4.12 for XLIO.
This accounts for asynchronous kernel networking work rather than restricting
the measurement to the SPDK process.

## Raw throughput

| Workload | Plugin GB/s | POSIX GB/s | io_uring GB/s | XLIO GB/s |
|---|---:|---:|---:|---:|
| Read 2 MiB | **7.967** | 5.832 | 5.499 | 5.109 |
| Read 4 MiB | **7.050** | 6.345 | 6.152 | 5.297 |
| Read 8 MiB | **6.495** | 6.440 | 6.295 | 5.294 |
| Write 2 MiB | **5.361** | 2.229 | 1.817 | 4.158 |
| Write 4 MiB | **4.938** | 2.655 | 1.689 | 3.896 |
| Write 8 MiB | **4.925** | 2.667 | 1.713 | 3.852 |

## Qualification

Each backend produced:

- 18 non-empty fio JSON files;
- zero fio job errors;
- 18 exact process, cgroup, and whole-system CPU samples;
- no matched timeout, reset, reconnect, controller-down, or I/O error in the
  filtered post-run kernel journal.

The values are per-workload medians, not best-of-run values. Pairwise overall
ratios are geometric means of the six median ratios.

The earlier exploratory XLIO large-I/O matrix used a different SPDK revision
and is not used here. All numbers in this report come from the matched SPDK
26.05 campaign archived under the `2026-07-19-large-io-*` raw directories.
