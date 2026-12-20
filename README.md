# flow-cpusched-mi4ag

An OpenWrt 25.12.6 firmware for the *Xiaomi Mi Router 4A Gigabit Edition* whose
built-in *EEVDF* process scheduler has been patched to make its scheduling
decisions the way *scx_flow* 5.3.17 does. The change lives entirely inside the
kernel's fair-class scheduler (`kernel/sched/fair.c`), so there is no
`sched_ext` program to load, nothing to start at boot, and nothing to keep
alive. The scheduler is active from the moment the router powers on.

The patch orders runnable tasks by how *latency-critical* they are rather than
purely by virtual deadline, which favours short, interactive and
wake-up-driven work — the traffic a home router actually runs. It is the
*default mode* of *scx_flow*: `nice` values are honoured, while the
`max-frequency` and `helicoprion` behaviours of the original are left out.

---

> [!CAUTION]
> **This firmware is only for the *Xiaomi Mi Router 4A Gigabit Edition*,
> hardware revision *v1* (SoC *MediaTek MT7621*, 128 MB RAM, 16 MB NOR
> flash).** It is the model OpenWrt calls `xiaomi_mi-router-4a-gigabit`.
>
> **Do not flash it on any other device.** In particular it is *not* for:
> - the *Mi Router 4A* **100M** edition (a different board, *MT7628*),
> - the *Mi Router 4C* (also *MT7628*),
> - a *Gigabit Edition v2* or any later revision with different flash.
>
> Flashing firmware built for the wrong board can leave the router unable to
> boot. A `sysupgrade` refuses a mismatched board name, but a *recovery* flash
> does not — so check your hardware first. The sticker under the router and the
> [OpenWrt device page](https://openwrt.org/toh/xiaomi/xiaomi_mi_router_4a_gigabit_edition)
> both identify the model. If you are not certain you have the Gigabit Edition
> v1, do not flash.

## Table of Contents
- [Status](#status)
- [What the patch does](#what-the-patch-does)
- [Tested on](#tested-on)
- [Download and flash](#download-and-flash)
- [Confirming that flow is running](#confirming-that-flow-is-running)
- [Turning flow on and off](#turning-flow-on-and-off)
- [Reading the statistics](#reading-the-statistics)
- [Design notes](#design-notes)
- [Building from source](#building-from-source)
- [Recovery](#recovery)
- [Limitations and next steps](#limitations-and-next-steps)
- [Contributing](#contributing)
- [License](#license)

## Status
- Working. The patched image boots on real *Gigabit Edition v1* hardware, brings
  up the network, LuCI and all services, and runs the flow scheduler from boot.
  It survives a reboot and shows no kernel warnings. See [Tested on](#tested-on).
- Released images are published as *drafts* and are only made public after the
  exact attached file has been flashed and confirmed on hardware.

## What the patch does
- Replaces *EEVDF*'s pick-next decision, in the fair class only, with the
  ordering logic of *scx_flow* 5.3.17's default mode. Tasks are ranked by a
  latency-criticality *score* derived from how briefly and how often they run,
  so interactive and wake-up-driven work is served first.
- Is **on from boot**, through a compiled-in static key. No service, module or
  user-space helper is involved.
- Is **reversible at run time**: writing `0` to `kernel.sched_flow` falls back
  to stock *EEVDF* immediately, and `1` returns to flow.
- **Coexists with the cgroup `cpu` controller** (`CONFIG_FAIR_GROUP_SCHED=y`).
  Flow decides for the tasks of the *root* task group; anything placed in a
  child task group is scheduled by stock *EEVDF*. On a normal OpenWrt system no
  task group is created, so in practice flow governs all of user space.
- Keeps the stock OpenWrt package set for the device. Nothing is added or
  removed beyond the scheduler change.

[&#8593; Back to Table of Contents](#table-of-contents)

## Tested on
- **Xiaomi Mi Router 4A Gigabit Edition v1** (`xiaomi_mi-router-4a-gigabit`,
  *MT7621*), OpenWrt 25.12.6, kernel 6.12.112.

Verified on 20 Dec 2026: the image was flashed over `sysupgrade`, the router
booted fully (SSH, `dnsmasq`, LuCI, both LAN ports and WAN up at 1 Gbit/s on
the `mt7530` DSA switch), `dmesg` showed no `BUG`, oops, panic or stall,
`kernel.sched_flow` read `1` straight from boot, the statistics table reported
live scheduling activity, a short CPU load test moved the counters, and the
router came back with flow still on after a full reboot.

[&#8593; Back to Table of Contents](#table-of-contents)

## Download and flash
Download the `*-squashfs-sysupgrade.bin` for your release and verify it against
the published `SHA256SUMS` before flashing:

```sh
sha256sum -c SHA256SUMS 2>/dev/null | grep sysupgrade
```

If the router is **already running OpenWrt**, flash through LuCI at
*System -> Backup / Flash firmware -> Flash image*, or from the command line:

```sh
sysupgrade -v /tmp/openwrt-25.12.6-ramips-mt7621-xiaomi_mi-router-4a-gigabit-squashfs-sysupgrade.bin
```

Keeping settings across the flash is optional; add `-n` to start from defaults.

If the router is **still on the stock Xiaomi firmware**, this `sysupgrade`
image cannot be used for the first install. Follow the one-time OpenWrt
installation for this model first (via the Xiaomi-firmware exploit or the
bootloader's TFTP recovery), as described on the
[OpenWrt device page](https://openwrt.org/toh/xiaomi/xiaomi_mi_router_4a_gigabit_edition);
once OpenWrt is on the device, use `sysupgrade` as above.

[&#8593; Back to Table of Contents](#table-of-contents)

## Confirming that flow is running
Flow is compiled on, so nothing has to be started. After boot:

```sh
cat /proc/sys/kernel/sched_flow
```

A value of `1` means the flow scheduler is deciding; `0` means stock *EEVDF*.

[&#8593; Back to Table of Contents](#table-of-contents)

## Turning flow on and off
Flow can be toggled at any time without a reboot:

```sh
sysctl -w kernel.sched_flow=0   # fall back to stock EEVDF
sysctl -w kernel.sched_flow=1   # return to flow (the default)
```

To keep a non-default choice across reboots, set it from
`/etc/sysctl.conf` (or a file in `/etc/sysctl.d/`):

```
kernel.sched_flow=0
```

[&#8593; Back to Table of Contents](#table-of-contents)

## Reading the statistics
`/proc/sys/kernel/sched_flow_stats` prints a table of what the scheduler has
decided since boot, similar in spirit to the `infinity_stats` table of the
*infinity-scheduler* project:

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

The *wakeups* block counts how placement decisions were resolved — an idle CPU
found, a running task chosen as a *victim* to preempt, or the woken task left
to *join a queue*. The *slices* block counts how often a task, once started,
*kept the CPU* rather than being replaced. Further blocks report *preemptions*,
whether *urgent* tasks started on time, and the current *score* distribution.

[&#8593; Back to Table of Contents](#table-of-contents)

## Design notes
- **Where the change lives.** The patch modifies the fair class
  (`kernel/sched/fair.c`) and adds two small headers (`kernel/sched/flow.h`,
  `kernel/sched/flow_stats.h`). Each task carries a `sched_flow_entity` that
  records how long and how often it runs; from that the scheduler computes a
  latency-criticality *score* and orders the runqueue by it.
- **Why not `sched_ext`.** A `sched_ext` (BPF) scheduler has to be loaded and
  kept running, and a fault in it can stall the system. Building the logic into
  the always-present fair class removes that moving part entirely, which matters
  on an unattended router.
- **Coexisting with task groups.** The flow ordering is applied only to task
  entities on the *root* `cfs_rq`. Group entities, and tasks inside child task
  groups, keep stock *EEVDF* ordering. This lets the kernel keep
  `CONFIG_FAIR_GROUP_SCHED=y` (and therefore the cgroup `cpu` controller)
  without the two schemes fighting over the same runqueue.
- **Default mode only.** Only the default behaviour of *scx_flow* is ported.
  `nice` values are honoured. The `max-frequency` logic and the *helicoprion*
  logic of the original are deliberately omitted, so cgroup `cpu.weight` does
  not influence the flow score.
- **A readable build.** The firmware is built with `umask 022`. A stricter
  umask at checkout time would give the root filesystem's files modes `0600`
  and `0700`, which OpenWrt copies verbatim into the *squashfs*; the
  unprivileged `ubus` user could then not execute `/sbin/ubusd`, `procd` would
  stall before starting any service, and the router would boot to a dead
  network with no error. `build.sh` sets the umask for exactly this reason.

[&#8593; Back to Table of Contents](#table-of-contents)

## Building from source
The build is reproducible with the included script. A readable `umask` is set
inside it; do not override it.

```sh
git clone https://github.com/galpt/flow-cpusched-mi4ag.git
cd flow-cpusched-mi4ag
./build.sh
```

The script clones OpenWrt at tag `v25.12.6`, installs the feeds, copies
`patches/999-sched-fair-coexist-fair-group.patch` into the *ramips* 6.12 patch
set, enables `CONFIG_SCHED_FLOW`, seeds the device profile from
`config/mi4ag.seed.config`, and builds. The finished image is left in
`openwrt/bin/targets/ramips/mt7621/`.

The same script runs in continuous integration (`.github/workflows/build.yml`),
which attaches the image, its `SHA256SUMS`, the build manifest, the expanded
`.config` and a source archive to a *draft* release on every `v*` tag.

[&#8593; Back to Table of Contents](#table-of-contents)

## Recovery
If a flash goes wrong, the *Gigabit Edition* can be recovered through the
bootloader's TFTP mode:

1. On a computer wired to a LAN port, run a combined *DHCP* and *TFTP* server
   (for example `dnsmasq`, or Xiaomi's own repair tool) and place a
   Xiaomi-signed stock image named `test.bin` in its TFTP root.
2. Power the router on while holding *reset* until the indicator blinks
   quickly; the bootloader then takes an address by *DHCP*, requests `test.bin`
   over *TFTP*, and writes it.

Use the exact addressing and a suitable stock image from the device page below,
rather than guessing — the details differ between setups.

Only a genuine Xiaomi-format signed image is accepted here (an OpenWrt
`sysupgrade` file is not). After the stock firmware is back, reinstall OpenWrt
by the normal route. The recovery procedure and suitable stock images are
documented on the
[OpenWrt device page](https://openwrt.org/toh/xiaomi/xiaomi_mi_router_4a_gigabit_edition)
and its linked forum threads.

[&#8593; Back to Table of Contents](#table-of-contents)

## Limitations and next steps
- Built and verified for one device only, the *Gigabit Edition v1*. Other
  *MT7621* boards are not covered and are not recommended.
- Only the default mode of *scx_flow* is implemented; the `max-frequency` and
  *helicoprion* behaviours are out of scope.
- The scheduler change is tied to kernel 6.12.112 as shipped in OpenWrt
  25.12.6. A different kernel version may need the patch refreshed.

[&#8593; Back to Table of Contents](#table-of-contents)

## Contributing
- Open an issue or a pull request with fixes or with support for another
  verified device. Please state the exact hardware you tested on.

[&#8593; Back to Table of Contents](#table-of-contents)

## License
This project patches the Linux kernel, which is licensed under the *GNU General
Public License, version 2*. The patch and the rest of this repository are
therefore released under **GPL-2.0-only**. See [LICENSE](LICENSE).

[&#8593; Back to Table of Contents](#table-of-contents)
