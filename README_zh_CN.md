# flow-cpusched-mi4ag

| [English](README.md) | [Bahasa Indonesia](README_id_ID.md) | **简体中文** |
|---|---|---|

**flow-cpusched-mi4ag**是一个只适用于一款路由器的OpenWrt 25.12.6固件，即小米路由器4A千兆版v1（Xiaomi Mi Router 4A Gigabit Edition v1）。OpenWrt默认的CPU调度器是EEVDF（英语：Earliest Eligible Virtual Deadline First），本固件的Linux 6.12.112内核为其加入了补丁，使它按照[scx_flow](https://github.com/galpt/scx_flow_new/tree/archive/5.3.19) 5.3.19默认模式的方式作出决策。

每个任务都会根据其对延迟的敏感程度获得一个分数。任务被唤醒时，会使用空闲的CPU，或者接管明显不那么敏感的任务所占用的CPU；如果两者都没有，则按照由分数得出的虚拟截止时间排队等待。这种方式优先照顾简短的、交互式的、由唤醒驱动的工作，而这正是路由器通常运行的工作。

这项改动直接编译在内核中，因此flow从路由器通电启动时就已生效，无需加载程序，也无需启动服务。除调度器之外，本固件保留了OpenWrt为该设备提供的标准软件包。

> [!NOTE]
> 每项改动在进入发行版之前，都会在真实的小米路由器4A千兆版v1上进行测试。构建工作流只是用本仓库中已有的源代码编译固件，因此发行版上的“draft”（草稿）标签表示该二进制文件尚待最后检查，而不是对改动本身存疑，因为这些改动已经在硬件上运行过。因此，每个发行版都应当能在真实设备上正常工作。

## 目录

- [与OpenWrt默认CPU调度器的比较](#与openwrt默认cpu调度器的比较)
- [硬件](#硬件)
  - [验证](#验证)
- [安装](#安装)
  - [从OpenWrt安装](#从openwrt安装)
  - [从原厂固件安装](#从原厂固件安装)
  - [恢复](#恢复)
- [使用](#使用)
  - [开启和关闭flow](#开启和关闭flow)
  - [统计信息](#统计信息)
- [设计](#设计)
  - [内置于fair调度类](#内置于fair调度类)
  - [队列](#队列)
  - [切换](#切换)
  - [任务组](#任务组)
  - [与原版的区别](#与原版的区别)
- [从源代码构建](#从源代码构建)
  - [文件权限](#文件权限)
  - [发行版](#发行版)
- [局限](#局限)
- [参见](#参见)
- [许可证](#许可证)

## 与OpenWrt默认CPU调度器的比较

> [!NOTE]
> 在本文中，“CPU”指Linux所计算的CPU，即单个硬件线程，而不是整个芯片。这款路由器的MT7621是一个双核芯片，每个核心通过[同时多线程](https://zh.wikipedia.org/wiki/同时多线程)（SMT）运行两个CPU，因此共有四个。

路由器的核心数量和时钟频率是固定的。当CPU都处于忙碌状态时，要让路由器保持响应迅速，就要更好地决定下一个运行哪个任务。Flow正是针对这种情况，为默认调度器EEVDF提供的一种替代方案。

路由器可以在不到一秒内从空闲变为忙碌，仅仅是智能队列管理（SQM，英语：Smart Queue Management）就足以造成这种情况。CAKE等SQM整形器在同一时间只用一个CPU处理一个方向的流量，除非是`cake_mq`这样的多队列变体。在这款路由器上通过CAKE进行的下载测试中，最忙的CPU占用率达到83%至98%。

由于只有两个物理核心，留给其他工作的余地十分有限，例如DNS服务器、DHCP服务器和LuCI管理界面。在路由器空闲时，第一个上网的人能得到迅速的响应，而之后的每个人都要争用剩余的CPU时间。Flow能够识别简短而紧急的任务，即使所有CPU都在忙碌，也让它们先于长时间的计算运行。

下表显示了在运行`v25.12.6-r3`的路由器上，一个简短的任务等待CPU的时间。该任务每毫秒被唤醒一次，同时有8个线程使全部四个CPU保持忙碌。

| 唤醒延迟 | Flow | 默认调度器 |
|---|---|---|
| 中位数 | 0.12 ms | 0.10 ms |
| 第99百分位数 | 0.15–0.20 ms | 8.9–11.6 ms |

第99百分位数是指只有最慢的1%的唤醒才会超过的延迟，这样的延迟累积起来可能会形成明显的卡顿。在这一点上，使用flow时的延迟不到默认调度器的四十分之一。

这并不以牺牲速度为代价。两种调度器通过CAKE的下载吞吐率没有可测量的差异，在空闲的路由器上两者的速度也大致相同。Flow还可以随时关闭和开启，无需重启，因此可以在同一台路由器上试用两者，具体方法见[开启和关闭flow](#开启和关闭flow)。

## 硬件

本固件只支持一种主板，即硬件版本为v1的小米路由器4A千兆版，OpenWrt将其识别为`xiaomi_mi-router-4a-gigabit`。该主板采用联发科（MediaTek）MT7621系统单芯片，配有128 MB内存和16 MB NOR闪存。

切勿将本镜像刷入任何其他设备，因为为错误主板构建的固件可能导致路由器无法启动。名称几乎相同的路由器也不例外。

- 小米路由器4A百兆版（100M Edition）和小米路由器4C采用MT7628，主板也不同。
- 千兆版v2及之后的版本采用不同的闪存。

如果镜像的主板名称不匹配，sysupgrade会拒绝刷入，但通过引导加载程序的恢复模式刷机时不会进行这项检查，因此在以恢复模式刷机之前必须先确认硬件。型号印在路由器底部的标签上，[OpenWrt设备页面](https://openwrt.org/toh/xiaomi/xiaomi_mi_router_4a_gigabit_edition)也有说明。如果不能确定路由器就是千兆版v1，则不应刷入本固件。

### 验证

`v25.12.6-r3`的补丁被构建为一个本地镜像，其中还包含其所有者使用的软件包。该镜像通过sysupgrade刷入一台千兆版v1，并在运行中的路由器上进行了检查。

- 路由器完全启动，SSH、dnsmasq和LuCI均可使用。
- WAN口和正在使用的LAN口在mt7530 DSA交换机上以1 Gbit/s建立连接。第二个LAN口最近一次检查是在首个发行版上进行的。
- 内核日志中没有BUG、oops、panic或stall。
- 完全重启后，`kernel.sched_flow`的值为1；在负载下反复切换后，内核日志中也没有出现问题。
- 统计表显示了实时的调度活动。

## 安装

每个发行版都包含一个`*-squashfs-sysupgrade.bin`镜像和一个`SHA256SUMS`文件。刷入之前，应当用该文件校验镜像：

```sh
sha256sum -c SHA256SUMS 2>/dev/null | grep sysupgrade
```

### 从OpenWrt安装

如果路由器已经在运行OpenWrt，可以在LuCI的“System”、“Backup / Flash firmware”、“Flash image”中刷入镜像，也可以使用命令行：

```sh
sysupgrade -v /tmp/openwrt-25.12.6-ramips-mt7621-xiaomi_mi-router-4a-gigabit-squashfs-sysupgrade.bin
```

刷机后会保留设置，除非使用了`-n`选项，该选项会从默认设置开始。

### 从原厂固件安装

sysupgrade镜像不能直接刷入小米的原厂固件。必须事先安装一次OpenWrt，可以利用原厂固件的漏洞，也可以通过引导加载程序的TFTP恢复功能，具体方法见设备页面。之后再按照上述方法从OpenWrt刷入镜像。

### 恢复

刷机失败的路由器可以通过引导加载程序的TFTP恢复模式恢复到原厂固件：

1. 在用网线连接到LAN口的计算机上，运行同时提供DHCP和TFTP的服务器，例如dnsmasq或小米官方的修复工具，并将带有小米签名的原厂镜像命名为`test.bin`，放在TFTP根目录中。
2. 按住重置按钮并接通路由器电源，直到指示灯快速闪烁。随后，引导加载程序会通过DHCP获取地址，通过TFTP请求`test.bin`，并将其写入。

引导加载程序只接受采用小米签名格式的镜像，因此无法用这种方法写入OpenWrt镜像。地址设置和适用的原厂镜像因环境而异，应当以设备页面及其链接的论坛帖子为准，而不应猜测。恢复原厂固件后，再按照上述方法重新安装OpenWrt。

## 使用

Flow无需配置。可以随时读取其状态：

```sh
cat /proc/sys/kernel/sched_flow
```

值为1表示由flow作出决策，值为0表示由默认调度器作出决策。

### 开启和关闭flow

`kernel.sched_flow`这一sysctl参数会立即生效，无需重启。所有任务都会在flow的队列与默认调度器的队列之间转移，任何一方都不会沿用另一方的调度状态：

```sh
sysctl -w kernel.sched_flow=0   # 默认调度器
sysctl -w kernel.sched_flow=1   # flow，启动时即开启
```

若要在重启后仍保持flow关闭，请在`/etc/sysctl.conf`或`/etc/sysctl.d/`下的某个文件中添加一行：

```
kernel.sched_flow=0
```

### 统计信息

文件`/proc/sys/kernel/sched_flow_stats`会输出一个表格，列出flow自启动以来作出的决策，与[infinity-scheduler](https://github.com/galpt/infinity-scheduler)项目的`infinity_stats`表格类似：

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

只有在flow开启时，计数器才会变化。

#### 放置

`PLACEMENT`部分统计的是：唤醒时直接送往某个CPU的任务、由CPU从队列中取出的任务，以及为排队的任务而被唤醒的空闲CPU。

#### 时间片

`SLICES`部分统计的是：任务获得新的时间片并继续占用CPU的次数、仍可运行时被停止的次数，以及被要求将CPU让给其他任务的次数。最后一行统计的是让等待中的任务得以运行的`sched_yield()`调用。路由器上很少有程序使用这个调用，因此该值通常为零或接近零。

#### 启动过晚

每个排队的任务都有一个应当开始运行的时间。`STARTED LATE`部分统计的是在此时间之后才开始运行的任务，并将对延迟敏感的任务与其他任务分开计算。

#### 分数

与其他部分不同，`SCORES`部分显示的是当前状态，而不是累计数值。它显示最近几个周期中延迟敏感度分数的平均值和最高值，以及任务被视为对延迟敏感所需达到的分数。

## 设计

本补丁在fair调度类（`kernel/sched/fair.c`）内部工作。该调度类的每个入口点都会先检查`kernel.sched_flow`。开启时，入口点会转到`kernel/sched/flow.h`；关闭时，则运行分支下方未经修改的EEVDF代码。计算公式单独放在`kernel/sched/flow_calc.h`中，统计信息则放在`kernel/sched/flow_stats.h`中。

### 内置于fair调度类

sched_ext调度器用BPF编写，必须加载并保持运行。这在这款路由器上无法实现，因为其内核缺少sched_ext在MIPS上所需的BPF trampoline。因此，相关逻辑被做成fair调度类的一部分，而该调度类始终存在。

### 队列

可以迁移的任务在一个由所有CPU共享的队列中等待，绑定到某个CPU的任务则在该CPU自己的队列中等待。两者都依据全系统统一的虚拟时钟，按虚拟截止时间排序。nice值决定了任务的CPU时间以多快的速度计费，也是其分数的一部分，但不会改变时间片的长度。

### 切换

写入`kernel.sched_flow`时，所有CPU会短暂停止，每个任务都会从一方的队列中取出，重置其调度状态，再放入另一方的队列。

### 任务组

与原版的默认模式一样，flow开启时任务组不分层级，因此cgroup的`cpu.weight`和`cpu.max`设置不起作用。flow关闭时，它们照常工作。普通的OpenWrt系统不会使用这两项设置。

### 与原版的区别

- 原版在每个时钟节拍（tick）进行的检查，在这里由一个定时器在有任务等待时每毫秒执行一次，因此不依赖内核的节拍频率，而这款路由器的节拍频率为100 Hz。
- 内核的deadline server可以防止实时任务使其他所有任务陷入饥饿，它仍然有效。
- 用于混合架构CPU、多个末级缓存、频率调节和空闲状态的部分均被省略，因为该硬件不具备这些特性。可选的helicoprion模式也被省略。

## 从源代码构建

只需一个脚本即可生成镜像：

```sh
git clone https://github.com/galpt/flow-cpusched-mi4ag.git
cd flow-cpusched-mi4ag
./build.sh
```

该脚本依次执行四个步骤：

1. 克隆OpenWrt的`v25.12.6`标签，并安装其feeds。
2. 将`patches/999-sched-fair-coexist-fair-group.patch`复制到ramips 6.12的补丁集中。
3. 在内核配置中启用`CONFIG_SCHED_FLOW`，并用`config/mi4ag.seed.config`设定设备配置。
4. 构建镜像，并将其放在`openwrt/bin/targets/ramips/mt7621/`中。

欢迎参与贡献，无论是修复问题还是增加对其他设备的支持。有关硬件的报告应当写明测试所用的确切型号。

### 文件权限

该脚本设置了`umask 022`，不应将其改为其他值。如果umask更为严格，根文件系统的文件在检出时权限会变为0600和0700，而OpenWrt会将其原样复制到squashfs镜像中。这样，没有特权的ubus用户就无法执行`/sbin/ubusd`，procd会在启动任何服务之前停住，路由器启动后网络完全不通，而且不会报告任何错误。

### 发行版

工作流`.github/workflows/build.yml`会为每个匹配`v*`的标签运行同一个脚本。

#### 草稿发行版

该工作流会将镜像、镜像的`SHA256SUMS`、记录OpenWrt提交和补丁的`BUILD_INFO.txt`、构建清单、完整的`.config`以及源代码归档附加到一个草稿发行版中。用同一标签的源代码构建的固件刷入硬件并确认正常后，草稿才会发布。

#### 可重现性

OpenWrt镜像无法做到逐位可重现，因此所附的二进制文件与用同一源代码构建的其他文件并不完全相同。对它的检查依据是`SHA256SUMS`和`BUILD_INFO.txt`中记录的来源信息，而不是重新刷入发行版的二进制文件。

## 局限

- 只实现了scx_flow的默认模式，并且在flow开启时，cgroup的`cpu.weight`和`cpu.max`设置不起作用。
- 与默认调度器相比，优先级较高的任务相对于其他任务的优势较小。
- 本补丁针对OpenWrt 25.12.6所附带的6.12.112内核编写。用于其他内核版本时，可能需要更新补丁。

## 参见

- OpenWrt硬件列表（Table of Hardware）中的[Xiaomi Mi Router 4A Gigabit Edition](https://openwrt.org/toh/xiaomi/xiaomi_mi_router_4a_gigabit_edition)
- Linux内核文档中的[EEVDF调度器](https://docs.kernel.org/scheduler/sched-eevdf.html)
- Linux内核文档中的[可扩展调度器类](https://docs.kernel.org/scheduler/sched-ext.html)（sched_ext）

## 许可证

flow-cpusched-mi4ag是对Linux内核的补丁，因此采用与其相同的许可证，即[GNU通用公共许可证，仅限第2版](LICENSE)。
