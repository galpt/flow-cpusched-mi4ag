# flow-cpusched-mi4ag

**flow-cpusched-mi4ag** is an OpenWrt 25.12.6 firmware for one router, the Xiaomi Mi Router 4A Gigabit Edition v1. Its Linux 6.12.112 kernel has the *Earliest Eligible Virtual Deadline First* (EEVDF) scheduler patched to decide the way the default mode of [scx_flow](https://github.com/sched-ext/scx/tree/main/scheds/experimental/scx_flow) 5.3.17 does.

Runnable tasks are ordered by how latency-critical they are rather than by virtual deadline alone. This favours the short, interactive and wake-up-driven work that a router runs.

The change is compiled into the kernel, so flow is active from the moment the router powers on, with no program to load and no service to start. Apart from the scheduler, the firmware keeps the stock OpenWrt package set of the device.

> [!NOTE]
> Every change is tested on the actual Xiaomi Mi Router 4A Gigabit Edition v1 before it reaches a release. The build workflow only compiles the firmware from the source already in this repository, so the *draft* label on a release reflects a final check of that particular binary rather than any doubt about the change, which has already run on the hardware. Each release is therefore expected to work on a real device.

## Contents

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
  - [Task groups](#task-groups)
- [Building from source](#building-from-source)
  - [File permissions](#file-permissions)
  - [Releases](#releases)
- [Limitations](#limitations)
- [See also](#see-also)
- [License](#license)

## Hardware

The firmware supports a single board, the Xiaomi Mi Router 4A Gigabit Edition in hardware revision v1, which OpenWrt identifies as `xiaomi_mi-router-4a-gigabit`. The board uses the MediaTek MT7621 system-on-chip with 128 MB of RAM and 16 MB of NOR flash.

The image must not be flashed on any other device, because firmware built for the wrong board can leave a router unable to boot. This includes routers sold under nearly the same name.

- The Mi Router 4A 100M Edition and the Mi Router 4C use the MT7628 on a different board.
- The Gigabit Edition v2 and later revisions have different flash.

A sysupgrade refuses an image whose board name does not match, but a flash through the bootloader's recovery mode performs no such check, so the hardware has to be confirmed before any recovery flash. The model is printed on the sticker underneath the router and described on the [OpenWrt device page](https://openwrt.org/toh/xiaomi/xiaomi_mi_router_4a_gigabit_edition). A router that cannot be identified with certainty as the Gigabit Edition v1 should not be flashed.

### Verification

The image was flashed with sysupgrade on a Gigabit Edition v1 and checked on the running router.

- The router booted fully, and SSH, dnsmasq and LuCI were available.
- Both LAN ports and the WAN port linked at 1 Gbit/s on the mt7530 DSA switch.
- The kernel log contained no BUG, oops, panic or stall.
- `kernel.sched_flow` read 1 straight from boot, and flow was still on after a full reboot.
- The statistics table reported live scheduling activity, which a short CPU load test moved.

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

A value of 1 means that flow is deciding, and 0 means that stock EEVDF is.

### Switching flow on and off

The `kernel.sched_flow` sysctl takes effect immediately, without a reboot:

```sh
sysctl -w kernel.sched_flow=0   # stock EEVDF
sysctl -w kernel.sched_flow=1   # flow, the default
```

A choice other than the default is kept across reboots by a line in `/etc/sysctl.conf` or in a file under `/etc/sysctl.d/`:

```
kernel.sched_flow=0
```

### Statistics

The file `/proc/sys/kernel/sched_flow_stats` prints a table of what the scheduler has decided since boot, similar in spirit to the `infinity_stats` table of the [infinity-scheduler](https://github.com/galpt/infinity-scheduler) project:

```sh
cat /proc/sys/kernel/sched_flow_stats
```

```
Flow scheduler (scx_flow 5.3.17 on EEVDF): on

+------------------------+------------+------------------------------+
| WAKEUPS                |      COUNT | SHARE                        |
+------------------------+------------+------------------------------+
| Wakeups scored         |    1799571 |                              |
| Found an idle CPU      |     188825 |  10.4% of wakeups            |
| Found a victim         |       1440 |   0.0% of wakeups            |
| Joined a queue         |       3610 |   0.2% of wakeups            |
+------------------------+------------+------------------------------+
| SLICES                 |      COUNT | SHARE                        |
+------------------------+------------+------------------------------+
| Tasks started          |    1883222 |                              |
| Kept the CPU           |     908923 |  32.5% of slices             |
| sched_yield() calls    |          0 |                              |
+------------------------+------------+------------------------------+
| PREEMPTIONS            |      COUNT | SHARE                        |
+------------------------+------------+------------------------------+
| By a brief task        |      37530 |                              |
| By an urgent task      |      27234 |                              |
| By the tick            |       8496 |                              |
+------------------------+------------+------------------------------+
| URGENT TASKS           |      COUNT | SHARE                        |
+------------------------+------------+------------------------------+
| Started on time        |     427526 |  98.4% of those that waited  |
| Started late           |       6877 |   1.5% of those that waited  |
+------------------------+------------+------------------------------+
| SCORES                 |        NOW |                              |
+------------------------+------------+------------------------------+
| Average                |        858 |                              |
| Highest                |        982 |                              |
| Needed to be urgent    |        920 |                              |
+------------------------+------------+------------------------------+
```

#### Wakeups

The wakeups block counts how the scheduler placed each woken task. The task either went to an idle CPU, preempted a running task chosen as the *victim*, or was left to join a queue.

#### Slices

The slices block counts how often a task, once started, kept the CPU until its slice expired rather than being replaced. It also records the number of `sched_yield()` calls.

#### Preemptions

The preemptions block counts running tasks that were replaced early, separately for those displaced by a brief task, by an urgent task, and by the scheduler tick.

#### Urgent tasks

The urgent-tasks block considers only the latency-critical tasks that had to wait, and shows how many of them started on time and how many started late.

#### Scores

Unlike the other blocks, the scores block is a snapshot rather than a running count. It shows the average and the highest latency-criticality score among runnable tasks, along with the score a task must reach to be treated as urgent.

## Design

The patch replaces the pick-next decision of EEVDF in the fair scheduling class, `kernel/sched/fair.c`, and adds two small headers, `kernel/sched/flow.h` and `kernel/sched/flow_stats.h`. Each task carries a `sched_flow_entity` that records how long and how often it runs. From that record the scheduler derives a latency-criticality score, and orders the runqueue by it. The logic is switched through a static key, which the `kernel.sched_flow` sysctl controls.

### Built into the fair class

A sched_ext scheduler, written in BPF, has to be loaded and kept running, and a fault in it can stall the system. Building the logic into the fair class, which is always present, removes that moving part, which matters on a router that runs unattended.

### Task groups

The flow ordering is applied only to task entities on the root `cfs_rq`. Group entities, and the tasks inside child task groups, keep the ordering of stock EEVDF. The two schemes therefore never compete for the same runqueue, and the kernel keeps `CONFIG_FAIR_GROUP_SCHED=y` and with it the cgroup cpu controller. A normal OpenWrt system creates no task group, so in practice flow governs all of user space.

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

- Only the default mode of scx_flow is implemented. Nice values are honoured, while the max-frequency and helicoprion behaviours of the original are left out, and the cgroup `cpu.weight` does not influence the flow score.
- The patch is written against kernel 6.12.112 as shipped in OpenWrt 25.12.6. Another kernel version may need the patch refreshed.

## See also

- [Xiaomi Mi Router 4A Gigabit Edition](https://openwrt.org/toh/xiaomi/xiaomi_mi_router_4a_gigabit_edition) in the OpenWrt Table of Hardware
- [EEVDF scheduler](https://docs.kernel.org/scheduler/sched-eevdf.html) in the Linux kernel documentation
- [Extensible scheduler class](https://docs.kernel.org/scheduler/sched-ext.html) (sched_ext) in the Linux kernel documentation

## License

flow-cpusched-mi4ag patches the Linux kernel, and is therefore available under the same license, the [GNU General Public License, version 2 only](LICENSE).
