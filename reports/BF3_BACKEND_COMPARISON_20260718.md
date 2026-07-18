# BlueField-3 NVMe/TCP backend comparison

Date: 2026-07-18

## Result

With four target polling cores in every configuration, the VPP/SPDK in-process
plugin has the highest geometric-mean throughput per whole-system CPU core:

| Comparator | Plugin raw throughput ratio | Plugin whole-system efficiency ratio | Plugin wins |
|---|---:|---:|---:|
| SPDK/POSIX, optimized | 2.611x | 2.999x | 13/14 |
| SPDK/io_uring, optimized | 2.490x | 2.858x | 13/14 |
| SPDK/XLIO, confirmation run | 1.350x | 1.357x | 10/14 |

Ratios are geometric means of the per-workload ratios. A win means strictly
higher throughput per whole-system busy CPU core for the VPP/SPDK plugin.

The plugin loses only the 1 MiB sequential-read workload against POSIX and
io_uring:

| Backend | Raw bandwidth | Whole-system busy cores | Bandwidth/core |
|---|---:|---:|---:|
| VPP/SPDK plugin | 6.676 GB/s | 4.112 | 1.631 GB/s/core |
| SPDK/POSIX | 10.132 GB/s | 4.829 | 2.095 GB/s/core |
| SPDK/io_uring | 9.913 GB/s | 4.847 | 2.025 GB/s/core |

This exception must remain visible in the blog; the plugin is not yet faster
for every individual workload.

## Test controls

- Physical 100 GbE link to the BlueField-3 target.
- MTU 9000 on the physical interfaces.
- VPP packet MTU 9000 and `tcp { mtu 9000 }` for plugin tests.
- TSO enabled and GRO disabled for all qualified runs.
- Four target reactors/workers pinned to CPUs 2-5.
- Four NVMe/TCP paths and identical malloc-backed SPDK bdevs.
- Fourteen fio workloads, 12 seconds plus a 3-second ramp, three repetitions.
- Single-job fio pinned to initiator CPU 1; multijob fio split over a fixed CPU list.
- Median of three repetitions reported per workload.
- Exact before/after CPU accounting for the target process, cgroup, and entire
  target system.
- Kernel journal checked after every matrix for NVMe timeout, reset,
  reconnection, and I/O error patterns.

Whole-system CPU is the primary metric. POSIX and io_uring execute TCP work in
kernel and softirq context that is not fully charged to the SPDK process
cgroup. Reporting only process or cgroup CPU would therefore favor those
backends.

## Qualified configurations

### VPP/SPDK plugin

- SPDK 26.09-pre, base commit `253f241cd808b8deee9b30d856c21a8be192c36c`.
- VPP native mlx5 RDMA-DV driver, four RX queues.
- RX descriptors 512, TX descriptors 1024, no striding.
- 32K VPP buffer allocation, TCP pacing disabled.
- SPDK NVMf zero-copy enabled, direct C2H socket path enabled,
  `c2h_success=false`.
- SPDK lightweight threads assigned to the four VPP workers through
  `spdk_thread_lib_init_ext()` and polled with `spdk_thread_poll()`.

### SPDK/POSIX

- Same SPDK base and relevant NVMf/socket changes.
- Linux kernel TCP, TSO enabled, GRO disabled.
- SPDK socket send zero-copy enabled only for sends of 32 KiB and larger.
- `c2h_success=false`.

The inherited SPDK default (`zerocopy_threshold=0`) reduced QD1 4 KiB reads to
about 93 IOPS because every small send waited for a zero-copy completion. That
matrix is preserved as a diagnostic but excluded from the qualified result.
Using a 32 KiB threshold restored approximately 15-17 kIOPS at QD1 while
retaining zero-copy for large reads.

### SPDK/io_uring

- Same SPDK base and relevant NVMf/socket changes, built with `CONFIG_URING=y`.
- Linux kernel TCP, TSO enabled, GRO disabled.
- Socket send zero-copy threshold of 32 KiB.
- `c2h_success=true`.

Without `c2h_success`, QD1 reads also fell to about 93 IOPS, independently of
socket send zero-copy. Completing the command in the final C2H data PDU
restored approximately 16 kIOPS and was therefore used for the qualified
matrix.

### SPDK/XLIO

- SPDK 26.09-pre with the XLIO socket provider.
- Four reactors pinned to the same target CPUs.
- Qualified confirmation matrix using the best stable XLIO configuration found during tuning.

## Data integrity

Every qualified matrix contains 42 valid fio JSON files and 42 exact CPU
samples. All fio jobs report error 0, and the filtered kernel error file is
empty for every matrix. The public archive contains anonymized raw data,
derived CSV files, analysis scripts, and checksums.
