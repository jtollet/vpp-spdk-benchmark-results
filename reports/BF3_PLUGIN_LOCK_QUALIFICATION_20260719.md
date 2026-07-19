# BlueField-3 VPP/SPDK lock qualification checkpoint

Date: 2026-07-19

## Outcome

The retained VPP/SPDK plugin uses a per-worker session map and lockless
owner-thread socket-group event and flush queues. Socket-state locks remain in
place, as do locks for listeners and cross-worker notifications.

Removing the remaining socket-state locks was functionally stable, but it did
not provide a reproducible performance benefit. Relative to that rejected
variant, the retained version is 1.003x more efficient using whole-system CPU
and 1.013x using process CPU. The difference is small; it does not justify the
reduced synchronization margin.

Relative to the pre-optimization plugin baseline, the retained version is
1.074x more efficient using whole-system CPU and 1.094x using process CPU. It
wins 11 of 14 workloads by either CPU measure. The 128 KiB and 1 MiB read
results remain slightly below the baseline in raw throughput, so this
checkpoint does not claim that every workload improved.

## XLIO reference

Against the prior qualified four-reactor XLIO reference, the retained plugin
has the following aggregate ratios:

| Metric | Ratio | Plugin wins |
| --- | ---: | ---: |
| Raw throughput | 1.358x | 11/14 |
| Throughput/process CPU | 1.368x | 11/14 |
| Throughput/whole-system CPU | 1.364x | 11/14 |

The three exceptions are all 4 KiB QD1 workloads. Using whole-system CPU, the
plugin ratios are 0.820x for random read, 0.887x for random write, and 0.833x
for the 70/30 mixed workload. Every tested QD32, 16 KiB, 128 KiB, and 1 MiB
workload is ahead of this XLIO reference.

The XLIO matrix was collected on 2026-07-18 with a 12-second runtime and a
3-second ramp. The plugin matrices were collected on 2026-07-19 with an
8-second runtime and a 2-second ramp. Both use three repetitions, the same
workload definitions, four polling cores, and exact CPU accounting, but the
XLIO result is a prior reference rather than a fresh same-session rerun. The
ratios in this checkpoint must therefore not be presented as the final
matched-run blog result without a fresh XLIO confirmation.

## Qualified plugin configuration

- Physical 100 GbE link and four NVMe/TCP paths.
- Four VPP workers and four SPDK lightweight threads on CPUs 2-5.
- Native mlx5 RDMA-DV driver, four RX queues, RX 512 and TX 1024 descriptors.
- Deterministic IPv4 RSS, producing 17/17/17/17 socket placement.
- MTU 9000 at the physical, VPP interface, and VPP TCP layers.
- TSO and GSO enabled, GRO and TCP pacing disabled.
- 32 KiB VPP packet buffers and 65,536 buffers per NUMA node.
- Sixteen I/O queue pairs per controller and initiator queue depth 64.
- SPDK 26.05, malloc bdev, NVMf zero-copy enabled, direct C2H socket buffers,
  and `c2h_success=false`.
- Native `spdk_thread_poll()` driven from the VPP workers.
- No striding RQ; the striding experiment regressed the aggregate and QD1
  results.

## Functional validation

- 512 MiB written and read back with CRC32C verification.
- 42/42 valid fio samples in each archived matrix.
- Zero fio errors and empty filtered kernel-error files.
- 68 successful session placements, zero placement misses, and zero affinity
  errors.
- All four NVMe/TCP paths remained live after the matrix.

## Code references

- VPP/SPDK plugin: [Gerrit 46292](https://gerrit.fd.io/r/c/vpp/+/46292)
- SPDK external dependency: [Gerrit 46291](https://gerrit.fd.io/r/c/vpp/+/46291)
- FIFO provisioning API: [Gerrit 46280](https://gerrit.fd.io/r/c/vpp/+/46280)

The raw directories with `final`, `socket-lockless-rejected`, `baseline`, and
`xlio-reference` in their names are the complete source for this report.
