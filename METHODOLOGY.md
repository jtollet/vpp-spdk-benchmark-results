# Methodology

## Physical topology

- x86_64 NVMe/TCP initiator.
- NVIDIA BlueField-3 target.
- Physical 100 GbE Ethernet connection; no TAP device.
- Four target data-plane addresses and four NVMe/TCP paths.
- MTU 9000 end to end.

Addresses, machine names, usernames, interface identifiers, PCI addresses,
MAC addresses, UUIDs, serial numbers, and private filesystem paths are not
included in this public archive.

## Target controls

- Four target workers/reactors pinned to CPUs 2, 3, 4, and 5.
- TSO enabled and GRO disabled for the qualified plugin, POSIX, and io_uring
  matrices.
- VPP packet MTU 9000 and HostStack `tcp { mtu 9000 }`.
- VPP native mlx5 RDMA-DV driver with four RX queues, RX 512, TX 1024, and no
  striding RQ.
- Identical malloc-backed SPDK bdev and NVMf queue configuration.
- SPDK 26.09-pre from commit
  `253f241cd808b8deee9b30d856c21a8be192c36c`.

XLIO uses its qualified `nvme_bf3` profile, including its own LRO and striding
settings. This represents the best stable XLIO configuration found during the
tuning campaign, not an attempt to force identical internal mechanisms.

## Workloads

The full matrix contains:

- 4 KiB random read, write, and 70/30 read/write at QD1, one job;
- 4 KiB random read and write at QD32, one job;
- 4 KiB random read, write, and 70/30 read/write at QD32, eight jobs;
- 16 KiB random read and write at QD32, eight jobs;
- 128 KiB sequential read and write at QD32, six jobs;
- 1 MiB sequential read and write at QD16, four jobs.

Each sample uses fio 3.36 with libaio, direct I/O, a 3-second ramp, and a
12-second measurement interval. Each workload has three repetitions. The
reported value is the median.

Single-job fio is pinned to initiator CPU 1. Multijob fio uses a fixed split
CPU list. The same initiator placement is used for every qualified matrix.

### Matched SPDK 26.05 large-I/O matrix

The 2026-07-19 large-I/O campaign is a separate, fully version-matched matrix:

- VPP/SPDK plugin, SPDK/POSIX, SPDK/io_uring, and SPDK/XLIO all use SPDK
  26.05;
- XLIO is version 3.70.3;
- fio uses 2, 4, and 8 MiB sequential reads and writes;
- four jobs run at QD2 per job;
- the aggregate in-flight data is therefore 16, 32, or 64 MiB;
- all samples use fio 3.36, libaio, direct I/O, a 3-second ramp, a 12-second
  measurement interval, and three repetitions.

The qualified SPDK transport advertises a 1 MiB maximum I/O size. Linux splits
the larger fio requests into NVMe commands no larger than 1 MiB. The matrix
therefore measures large fio/application requests while preserving the same
qualified target transport configuration.

The standalone SPDK 26.05 build enables both POSIX and io_uring socket
modules. XLIO requires a compatibility fallback because it returns
`ENOPROTOOPT` for `SO_RCVLOWAT`; the fallback is accepted only for a requested
one-byte low-water mark, which is already the default behavior.

## CPU accounting

Each sample records exact counters before and after fio:

- target process CPU ticks;
- target cgroup `usage_usec`;
- aggregate busy ticks from `/proc/stat`.

The primary result uses aggregate target-system busy cores. This includes the
kernel TCP and softirq cost of POSIX and io_uring. Cgroup results are retained
as a secondary view, but do not include all asynchronous kernel work.

Efficiency is IOPS divided by measured busy cores. Because each pairwise
comparison uses the same workload and block size, its IOPS ratio is also its
bandwidth ratio. Overall ratios are geometric means of the fourteen
per-workload ratios.

## Qualification

A full matrix is qualified only when it has:

- 42 non-empty fio JSON files;
- fio error 0 for every job;
- 42 exact CPU samples;
- no matched NVMe timeout, reset, reconnect, controller-down, or I/O error in
  the post-run kernel-journal filter.

The POSIX and io_uring settings were tuned before qualification. The rejected
or diagnostic settings remain clearly separated from the headline data.

The matched large-I/O matrix applies the same rule with six workloads: 18 fio
JSON files, 18 exact CPU samples, zero fio job errors, and an empty filtered
kernel-error report for each backend.
