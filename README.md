# flow-cpusched-mi4ag

| **English** | [Bahasa Indonesia](README_id_ID.md) | [简体中文](README_zh_CN.md) |
|---|---|---|

**flow-cpusched-mi4ag** is an OpenWrt 25.12.6 firmware for one router, the Xiaomi Mi Router 4A Gigabit Edition v1. OpenWrt's default CPU scheduler is *Earliest Eligible Virtual Deadline First* (EEVDF), and the Linux 6.12.112 kernel of this firmware has it patched to decide the way the default mode of [scx_flow](https://github.com/galpt/scx_flow_new/tree/archive/5.3.19) 5.3.19 does.

Tasks are scored by how latency-critical they are. A task that wakes up takes an idle CPU or that of a clearly less critical task, and otherwise waits by a virtual deadline derived from its score. This favours the short, interactive and wake-up-driven work that a router runs.

The change is compiled into the kernel, so flow is active from the moment the router powers on, with no program to load and no service to start. Apart from the scheduler, the firmware keeps the stock OpenWrt package set of the device.

> [!NOTE]
> Every change is tested on the actual Xiaomi Mi Router 4A Gigabit Edition v1 before it reaches a release. The build workflow only compiles the firmware from the source already in this repository, so the *draft* label on a release reflects a final check of that particular binary rather than any doubt about the change, which has already run on the hardware. Each release is therefore expected to work on a real device.

## Contents

- [Comparison with OpenWrt's default CPU scheduler](#comparison-with-openwrts-default-cpu-scheduler)
- [Hardware](#hardware)
  - [Verification](#verification)
- [Installation](#installation)
  - [From OpenWrt](#from-openwrt)
  - [From the stock firmware](#from-the-stock-firmware)
  - [Recovery](#recovery)
- [Usage](#usage)
  - [Switching flow on and off](#switching-flow-on-and-off)
  - [Statistics](#statistics)
- [Design](#design)
  - [Built into the fair class](#built-into-the-fair-class)
  - [Queues](#queues)
  - [Switching](#switching)
  - [Task groups](#task-groups)
  - [Differences from the original](#differences-from-the-original)
- [Building from source](#building-from-source)
  - [File permissions](#file-permissions)
  - [Releases](#releases)
- [Limitations](#limitations)
- [See also](#see-also)
- [License](#license)

## Comparison with OpenWrt's default CPU scheduler

> [!NOTE]
> In this README, a *CPU* is what Linux counts as a CPU, a single hardware thread, and not the whole chip. The MT7621 of this router is one chip with two cores, and each core runs two CPUs through [simultaneous multithreading](https://en.wikipedia.org/wiki/Simultaneous_multithreading) (SMT), which makes four.

The number of cores and the clock speed of a router are fixed. Once its CPUs are busy, the way to keep it responsive is to decide better which task runs next. Flow is an alternative to the default scheduler, EEVDF, for exactly that situation.

A router can go from idle to busy in less than a second, and *Smart Queue Management* (SQM) alone can be enough to cause it. An SQM shaper such as CAKE handles each direction of traffic on one CPU at a time, unless it is a multi-queue variant such as `cake_mq`. In download tests through CAKE on this router, the busiest CPU was 83% to 98% occupied.

With only two physical cores, this leaves limited room for everything else, such as the DNS server, the DHCP server, and the LuCI dashboard. The first person to go online while the router is idle gets a quick response, but everyone who follows competes for the CPU time that is left. Flow recognises short, urgent tasks and lets them run ahead of long computations, even when all CPUs are busy.

The table shows how long a short task waited for a CPU on the router with `v25.12.6-r3`. The task woke up every millisecond while 8 threads kept all four CPUs busy.

| Wakeup delay | Flow | Default scheduler |
|---|---|---|
| Median | 0.12 ms | 0.10 ms |
| 99th percentile | 0.15–0.20 ms | 8.9–11.6 ms |

The 99th percentile is the delay that only the slowest 1% of wakeups exceed, and such delays can add up to a noticeable hiccup. At that point, the delay with flow was more than 40 times shorter.

This does not come at the expense of speed. Download throughput through CAKE did not differ measurably between the two schedulers, and on an idle router they were about equally fast. Flow can also be switched off and on at any time without a reboot, so both can be tried on the same router, as described in [Switching flow on and off](#switching-flow-on-and-off).

## Hardware

The firmware supports a single board, the Xiaomi Mi Router 4A Gigabit Edition in hardware revision v1, which OpenWrt identifies as `xiaomi_mi-router-4a-gigabit`. The board uses the MediaTek MT7621 system-on-chip with 128 MB of RAM and 16 MB of NOR flash.

The image must not be flashed on any other device, because firmware built for the wrong board can leave a router unable to boot. This includes routers sold under nearly the same name.

- The Mi Router 4A 100M Edition and the Mi Router 4C use the MT7628 on a different board.
- The Gigabit Edition v2 and later revisions have different flash.

A sysupgrade refuses an image whose board name does not match, but a flash through the bootloader's recovery mode performs no such check, so the hardware has to be confirmed before any recovery flash. The model is printed on the sticker underneath the router and described on the [OpenWrt device page](https://openwrt.org/toh/xiaomi/xiaomi_mi_router_4a_gigabit_edition). A router that cannot be identified with certainty as the Gigabit Edition v1 should not be flashed.

### Verification

The patch of `v25.12.6-r3` was built into a local image, which also contains the packages its owner uses. That image was flashed with sysupgrade on a Gigabit Edition v1 and checked on the running router.

- The router booted fully, and SSH, dnsmasq and LuCI were available.
- The WAN port and the LAN port in use linked at 1 Gbit/s on the mt7530 DSA switch. The second LAN port was last checked on the first release.
- The kernel log contained no BUG, oops, panic or stall.
- `kernel.sched_flow` read 1 after a full reboot, and switching it repeatedly under load left the kernel log clean.
- The statistics table reported live scheduling activity.

## Installation

Each release contains a `*-squashfs-sysupgrade.bin` image and a `SHA256SUMS` file. The image should be checked against the file before it is flashed:

```sh
sha256sum -c SHA256SUMS 2>/dev/null | grep sysupgrade
```

### From OpenWrt

On a router that already runs OpenWrt, the image is flashed in LuCI under *System*, *Backup / Flash firmware*, *Flash image*, or on the command line:

```sh
sysupgrade -v /tmp/openwrt-25.12.6-ramips-mt7621-xiaomi_mi-router-4a-gigabit-squashfs-sysupgrade.bin
```

Settings are kept across the flash unless the `-n` option is given, which starts from the defaults.

### From the stock firmware

The sysupgrade image cannot be installed over Xiaomi's stock firmware. OpenWrt has to be installed once beforehand, either through an exploit of the stock firmware or through the bootloader's TFTP recovery, as the device page describes. The image is then flashed from OpenWrt as above.

### Recovery

A router whose flash went wrong can be returned to the stock firmware through the TFTP recovery mode of its bootloader:

1. On a computer wired to a LAN port, run a combined DHCP and TFTP server, for example dnsmasq or Xiaomi's own repair tool, and place a Xiaomi-signed stock image named `test.bin` in its TFTP root.
2. Power the router on while holding the reset button until the indicator blinks quickly. The bootloader then takes an address by DHCP, requests `test.bin` over TFTP, and writes it.

The bootloader accepts only images in Xiaomi's signed format, so an OpenWrt image cannot be written this way. The addressing and a suitable stock image differ between setups, and should be taken from the device page and the forum threads it links to rather than guessed. Once the stock firmware is back, OpenWrt is installed again as described above.

## Usage

Flow needs no configuration. Its state can be read at any time:

```sh
cat /proc/sys/kernel/sched_flow
```

A value of 1 means that flow is deciding, and 0 means that the default scheduler is.

### Switching flow on and off

The `kernel.sched_flow` sysctl takes effect immediately, without a reboot. Every task moves between the queues of flow and those of the default scheduler, and neither side takes over any scheduling state of the other:

```sh
sysctl -w kernel.sched_flow=0   # the default scheduler
sysctl -w kernel.sched_flow=1   # flow, on from boot
```

To keep flow off across reboots, add a line to `/etc/sysctl.conf` or to a file under `/etc/sysctl.d/`:

```
kernel.sched_flow=0
```

### Statistics

The file `/proc/sys/kernel/sched_flow_stats` prints a table of what flow has decided since boot, similar in spirit to the `infinity_stats` table of the [infinity-scheduler](https://github.com/galpt/infinity-scheduler) project:

```sh
cat /proc/sys/kernel/sched_flow_stats
```

```
Flow scheduler (scx_flow 5.3.19): on

+------------------------+------------+
| PLACEMENT              |      COUNT |
+------------------------+------------+
| Sent to a CPU          |      26202 |
| Taken from a queue     |      15138 |
| Idle CPU woken up      |       5817 |
+------------------------+------------+
| SLICES                 |      COUNT |
+------------------------+------------+
| Kept the CPU           |       9073 |
| Stopped while runnable |       4977 |
| Asked to give up a CPU |       4037 |
| sched_yield() gave way |          0 |
+------------------------+------------+
| STARTED LATE           |      COUNT |
+------------------------+------------+
| Latency critical tasks |         83 |
| Other tasks            |        770 |
+------------------------+------------+
| SCORES                 |        NOW |
+------------------------+------------+
| Average                |        722 |
| Highest                |       1080 |
| Latency critical from  |        901 |
+------------------------+------------+
```

The counters only move while flow is on.

#### Placement

The placement block counts tasks sent straight to a CPU as they woke up, tasks that a CPU took from a queue, and idle CPUs woken up for a queued task.

#### Slices

The slices block counts how often a task kept the CPU on a new slice, was stopped while still runnable, or was asked to give up its CPU for another. The last row counts the calls of `sched_yield()` that let a waiting task run. Few programs on a router use that call, so it usually stays at or near zero.

#### Started late

Every queued task has a time by which it should run. This block counts the tasks that started after it, separately for latency-critical tasks and for others.

#### Scores

Unlike the other blocks, the scores block is a snapshot rather than a running count. It shows the average and the highest latency-criticality score of recent periods, along with the score from which a task counts as latency-critical.

## Design

The patch works inside the fair scheduling class, `kernel/sched/fair.c`. Each entry point of the class checks `kernel.sched_flow` first. While it is on, the entry point branches to `kernel/sched/flow.h`, and while it is off, the unmodified EEVDF code below the branch runs. The formulas are kept apart in `kernel/sched/flow_calc.h`, and the statistics in `kernel/sched/flow_stats.h`.

### Built into the fair class

A sched_ext scheduler is written in BPF and has to be loaded and kept running. That is not possible on this router, because the kernel lacks the BPF trampolines that sched_ext needs on MIPS. The logic is therefore part of the fair class, which is always present.

### Queues

Tasks that may move wait in one queue shared by all CPUs, and tasks bound to a CPU wait in a queue of that CPU. Both are ordered by virtual deadline on a single system-wide virtual clock. The *nice* value sets how fast a task is charged for CPU time and is part of its score, but it does not change the length of its slice.

### Switching

A write to `kernel.sched_flow` stops all CPUs for a moment, takes every task out of the queues of one side, resets its scheduling state, and queues it on the other side.

### Task groups

Task groups are flat while flow is on, as in the default mode of the original, so the `cpu.weight` and `cpu.max` settings of cgroups have no effect. They work as usual while flow is off. A normal OpenWrt system uses neither.

### Differences from the original

- The checks that the original makes at each tick run from a timer once per millisecond while tasks wait, so they do not depend on the tick rate of the kernel, which is 100 Hz on this router.
- The deadline server of the kernel, which keeps realtime tasks from starving all others, stays in effect.
- The parts for hybrid CPUs, several last-level caches, frequency scaling and idle states are left out, because the hardware has none of these. The optional helicoprion mode is left out as well.

## Building from source

A single script produces the image:

```sh
git clone https://github.com/galpt/flow-cpusched-mi4ag.git
cd flow-cpusched-mi4ag
./build.sh
```

The script works through four steps:

1. It clones OpenWrt at tag `v25.12.6` and installs its feeds.
2. It copies `patches/999-sched-fair-coexist-fair-group.patch` into the ramips 6.12 patch set.
3. It enables `CONFIG_SCHED_FLOW` in the kernel configuration and seeds the device profile from `config/mi4ag.seed.config`.
4. It builds the image, which is placed in `openwrt/bin/targets/ramips/mt7621/`.

Contributions are welcome, whether they fix a problem or add support for another device. A report about hardware should name the exact model it was tested on.

### File permissions

The script sets `umask 022`, which should not be overridden. Under a stricter umask, the files of the root filesystem are checked out with modes 0600 and 0700, which OpenWrt copies unchanged into the squashfs image. The unprivileged ubus user then cannot execute `/sbin/ubusd`, procd stalls before it starts any service, and the router boots to a dead network without reporting an error.

### Releases

The workflow `.github/workflows/build.yml` runs the same script for every tag that matches `v*`.

#### Draft release

The workflow attaches the image, its `SHA256SUMS`, a `BUILD_INFO.txt` that records the OpenWrt commit and the patch, the build manifest, the expanded `.config` and a source archive to a draft release. The draft is published after a build from the same tagged source has been flashed and confirmed on the hardware.

#### Reproducibility

An OpenWrt image is not bit-for-bit reproducible, so the attached binary is not identical to any other build of the same source. It is checked against its `SHA256SUMS` and the provenance recorded in `BUILD_INFO.txt`, not by reflashing the release binary.

## Limitations

- Only the default mode of scx_flow is implemented, and the cgroup settings `cpu.weight` and `cpu.max` have no effect while flow is on.
- Tasks of a higher priority get a smaller advantage over others than with the default scheduler.
- The patch is written against kernel 6.12.112 as shipped in OpenWrt 25.12.6. Another kernel version may need the patch refreshed.

## See also

- [Xiaomi Mi Router 4A Gigabit Edition](https://openwrt.org/toh/xiaomi/xiaomi_mi_router_4a_gigabit_edition) in the OpenWrt Table of Hardware
- [EEVDF scheduler](https://docs.kernel.org/scheduler/sched-eevdf.html) in the Linux kernel documentation
- [Extensible scheduler class](https://docs.kernel.org/scheduler/sched-ext.html) (sched_ext) in the Linux kernel documentation

## License

flow-cpusched-mi4ag patches the Linux kernel, and is therefore available under the same license, the [GNU General Public License, version 2 only](LICENSE).
