# flow-cpusched-mi4ag

flow-cpusched-mi4ag is an OpenWrt 25.12.6 firmware for the Xiaomi Mi Router 4A Gigabit Edition whose built-in EEVDF process scheduler has been patched to make its scheduling decisions the way scx_flow 5.3.17 does. The change lives entirely inside the kernel's fair-class scheduler (`kernel/sched/fair.c`), so there is no sched_ext program to load, nothing to start at boot and nothing to keep alive. The scheduler is active from the moment the router powers on.

The patch orders runnable tasks by how latency-critical they are rather than purely by virtual deadline, which favours the short, interactive and wake-up-driven work that a home router actually runs. It ports the default mode of scx_flow, in which nice values are honoured while the max-frequency and helicoprion behaviours of the original are left out.

This firmware is built and tested for one board only, the Xiaomi Mi Router 4A Gigabit Edition hardware revision v1, which uses the MediaTek MT7621 system-on-chip with 128 MB of RAM and 16 MB of NOR flash and which OpenWrt identifies as `xiaomi_mi-router-4a-gigabit`. It must not be flashed on any other device, because firmware built for the wrong board can leave a router unable to boot. In particular it is not for the Mi Router 4A in its 100M edition or the Mi Router 4C, both of which use the MT7628 on a different board, nor for a Gigabit Edition v2 or any later revision with different flash. A sysupgrade refuses an image whose board name does not match, but a bootloader recovery flash does not, so the hardware has to be confirmed before any recovery flash. The sticker underneath the router and the [OpenWrt device page](https://openwrt.org/toh/xiaomi/xiaomi_mi_router_4a_gigabit_edition) both identify the model, and if there is any doubt that the board is the Gigabit Edition v1 it should not be flashed.

## Status

The firmware works. The patched image boots on real Gigabit Edition v1 hardware, brings up the network, LuCI and every service, and runs the flow scheduler from boot; it survives a reboot and shows no kernel warnings. Released images are published as drafts and are made public only after the exact attached file has been flashed and confirmed on hardware.

## What the patch does

The patch replaces EEVDF's pick-next decision, in the fair class only, with the ordering logic of scx_flow 5.3.17's default mode. Tasks are ranked by a latency-criticality score derived from how briefly and how often they run, so that interactive and wake-up-driven work is served first. The logic is compiled in and runs from boot through a static key, with no service, module or user-space helper involved, and it is reversible at run time, since writing 0 to `kernel.sched_flow` falls back to stock EEVDF immediately and 1 returns to flow.

The patch coexists with the cgroup cpu controller, so the kernel keeps `CONFIG_FAIR_GROUP_SCHED=y`. Flow decides for the tasks of the root task group, while anything placed in a child task group is scheduled by stock EEVDF; on a normal OpenWrt system no task group is created, so in practice flow governs all of user space. The firmware otherwise keeps the stock OpenWrt package set for the device and adds or removes nothing beyond the scheduler change.

## Tested on

The firmware has been built and verified on the Xiaomi Mi Router 4A Gigabit Edition v1 (`xiaomi_mi-router-4a-gigabit`, MT7621) running OpenWrt 25.12.6 with kernel 6.12.112. The image was flashed over sysupgrade and the router booted fully, with SSH, dnsmasq and LuCI all available and both LAN ports and the WAN link up at 1 Gbit/s on the mt7530 DSA switch. The kernel log reported no BUG, oops, panic or stall, `kernel.sched_flow` read 1 straight from boot, and the statistics table reported live scheduling activity that a short CPU load test moved. Flow was still on after a full reboot.

## Download and flash

Download the `*-squashfs-sysupgrade.bin` for the release and verify it against the published `SHA256SUMS` before flashing.

```sh
sha256sum -c SHA256SUMS 2>/dev/null | grep sysupgrade
```

When the router is already running OpenWrt, the image can be flashed through LuCI under System, then Backup / Flash firmware, then Flash image, or from the command line.

```sh
sysupgrade -v /tmp/openwrt-25.12.6-ramips-mt7621-xiaomi_mi-router-4a-gigabit-squashfs-sysupgrade.bin
```

Keeping settings across the flash is optional, and adding `-n` starts from defaults.

When the router is still on the stock Xiaomi firmware this sysupgrade image cannot be used for the first install. The one-time OpenWrt installation for this model, through the Xiaomi-firmware exploit or the bootloader's TFTP recovery, has to be done first as described on the [OpenWrt device page](https://openwrt.org/toh/xiaomi/xiaomi_mi_router_4a_gigabit_edition); once OpenWrt is on the device, sysupgrade works as above.

## Confirming that flow is running

Flow is compiled on, so nothing has to be started. After boot its state can be read directly.

```sh
cat /proc/sys/kernel/sched_flow
```

A value of 1 means the flow scheduler is deciding, and 0 means stock EEVDF.

## Turning flow on and off

Flow can be toggled at any time without a reboot.

```sh
sysctl -w kernel.sched_flow=0   # fall back to stock EEVDF
sysctl -w kernel.sched_flow=1   # return to flow (the default)
```

A non-default choice is kept across reboots by setting it from `/etc/sysctl.conf` or a file in `/etc/sysctl.d/`.

```
kernel.sched_flow=0
```

## Reading the statistics

The file `/proc/sys/kernel/sched_flow_stats` prints a table of what the scheduler has decided since boot, similar in spirit to the `infinity_stats` table of the infinity-scheduler project.

```sh
cat /proc/sys/kernel/sched_flow_stats
```

```
Flow scheduler (scx_flow 5.3.17 on EEVDF): on

+------------------------+------------+------------------------------+
| WAKEUPS                |      COUNT | SHARE                        |
+------------------------+------------+------------------------------+
| Wakeups scored         |      18754 |                              |
| Found an idle CPU      |      14391 |  76.7% of wakeups            |
| Found a victim         |        306 |   1.6% of wakeups            |
| Joined a queue         |       1011 |   5.3% of wakeups            |
+------------------------+------------+------------------------------+
| SLICES                 |      COUNT | SHARE                        |
+------------------------+------------+------------------------------+
| Tasks started          |      23040 |                              |
| Kept the CPU           |     907449 |  97.5% of slices             |
| sched_yield() calls    |          0 |                              |
+------------------------+------------+------------------------------+
```

The wakeups block counts how placement decisions were resolved, whether by finding an idle CPU, by choosing a running task as a victim to preempt, or by leaving the woken task to join a queue. The slices block counts how often a task, once started, kept the CPU rather than being replaced. Further blocks report preemptions, whether urgent tasks started on time, and the current distribution of scores.

## Design notes

The patch modifies the fair class in `kernel/sched/fair.c` and adds two small headers, `kernel/sched/flow.h` and `kernel/sched/flow_stats.h`. Each task carries a `sched_flow_entity` that records how long and how often it runs, and from that the scheduler computes a latency-criticality score and orders the runqueue by it.

A sched_ext (BPF) scheduler would have to be loaded and kept running, and a fault in it can stall the system. Building the logic into the always-present fair class removes that moving part entirely, which matters on an unattended router.

The flow ordering is applied only to task entities on the root `cfs_rq`. Group entities, and the tasks inside child task groups, keep stock EEVDF ordering, which lets the kernel keep `CONFIG_FAIR_GROUP_SCHED=y`, and therefore the cgroup cpu controller, without the two schemes fighting over the same runqueue.

Only the default behaviour of scx_flow is ported, so nice values are honoured while the max-frequency logic and the helicoprion logic of the original are omitted, and cgroup `cpu.weight` does not influence the flow score.

The firmware is built with `umask 022`. A stricter umask at checkout time would give the root filesystem's files modes 0600 and 0700, which OpenWrt copies verbatim into the squashfs; the unprivileged ubus user could then not execute `/sbin/ubusd`, procd would stall before starting any service, and the router would boot to a dead network with no error. The build script sets the umask for exactly this reason.

## Building from source

The build is reproducible with the included script, which sets a readable umask of its own that should not be overridden.

```sh
git clone https://github.com/galpt/flow-cpusched-mi4ag.git
cd flow-cpusched-mi4ag
./build.sh
```

The script clones OpenWrt at tag `v25.12.6`, installs the feeds, copies `patches/999-sched-fair-coexist-fair-group.patch` into the ramips 6.12 patch set, enables `CONFIG_SCHED_FLOW`, seeds the device profile from `config/mi4ag.seed.config`, and builds. The finished image is left in `openwrt/bin/targets/ramips/mt7621/`. The same script runs in continuous integration through `.github/workflows/build.yml`, which attaches the image, its `SHA256SUMS`, the build manifest, the expanded `.config` and a source archive to a draft release on every `v*` tag.

## Recovery

If a flash goes wrong, the Gigabit Edition can be recovered through the bootloader's TFTP mode.

1. On a computer wired to a LAN port, run a combined DHCP and TFTP server, for example dnsmasq or Xiaomi's own repair tool, and place a Xiaomi-signed stock image named `test.bin` in its TFTP root.
2. Power the router on while holding reset until the indicator blinks quickly. The bootloader then takes an address by DHCP, requests `test.bin` over TFTP, and writes it.

The exact addressing and a suitable stock image should be taken from the device page rather than guessed, because the details differ between setups. Only a genuine Xiaomi-format signed image is accepted here, so an OpenWrt sysupgrade file does not work. After the stock firmware is back, OpenWrt is reinstalled by the normal route. The recovery procedure and suitable stock images are documented on the [OpenWrt device page](https://openwrt.org/toh/xiaomi/xiaomi_mi_router_4a_gigabit_edition) and its linked forum threads.

## Limitations and next steps

The firmware has been built and verified for one device only, the Gigabit Edition v1, so other MT7621 boards are neither covered nor recommended. Only the default mode of scx_flow is implemented, and the max-frequency and helicoprion behaviours are out of scope. The scheduler change is tied to kernel 6.12.112 as shipped in OpenWrt 25.12.6, and a different kernel version may need the patch refreshed.

## Contributing

Issues and pull requests are welcome, whether they fix a problem or add support for another verified device. A contribution that reports hardware should state the exact model it was tested on.

## License

This project patches the Linux kernel, which is licensed under the GNU General Public License, version 2. The patch and the rest of this repository are therefore released under GPL-2.0-only. See [LICENSE](LICENSE).
