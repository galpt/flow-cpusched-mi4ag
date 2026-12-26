# flow-cpusched-mi4ag

| [English](README.md) | **Bahasa Indonesia** | [简体中文](README_zh_CN.md) |
|---|---|---|

**flow-cpusched-mi4ag** adalah firmware OpenWrt 25.12.6 untuk satu router, yaitu Xiaomi Mi Router 4A Gigabit Edition v1. Penjadwal CPU bawaan OpenWrt adalah *Earliest Eligible Virtual Deadline First* (EEVDF), dan kernel Linux 6.12.112 pada firmware ini telah di-*patch* agar penjadwal tersebut mengambil keputusan seperti mode bawaan [scx_flow](https://github.com/galpt/scx_flow_new/tree/archive/5.3.19) 5.3.19.

Setiap tugas diberi skor berdasarkan seberapa kritis latensinya. Tugas yang baru bangun akan memakai CPU yang menganggur atau mengambil alih CPU dari tugas yang jelas kurang kritis. Jika keduanya tidak tersedia, tugas itu menunggu menurut tenggat virtual yang diturunkan dari skornya. Cara ini mengutamakan pekerjaan yang singkat, interaktif, dan dipicu oleh peristiwa, yaitu jenis pekerjaan yang biasa dijalankan router.

Perubahan ini dikompilasi langsung ke dalam kernel, sehingga flow sudah aktif sejak router dinyalakan, tanpa program yang perlu dimuat dan tanpa layanan yang perlu dijalankan. Selain penjadwalnya, firmware ini tetap memakai kumpulan paket standar OpenWrt untuk perangkat tersebut.

> [!NOTE]
> Setiap perubahan diuji pada Xiaomi Mi Router 4A Gigabit Edition v1 yang sebenarnya sebelum masuk ke dalam rilis. Alur kerja build hanya mengompilasi firmware dari kode sumber yang sudah ada di repositori ini. Oleh karena itu, label *draft* pada sebuah rilis menandakan pemeriksaan akhir terhadap berkas biner tersebut, bukan keraguan terhadap perubahannya, yang sudah pernah berjalan pada perangkat keras. Dengan demikian, setiap rilis diharapkan dapat berfungsi pada perangkat nyata.

## Daftar isi

- [Perbandingan dengan penjadwal CPU bawaan OpenWrt](#perbandingan-dengan-penjadwal-cpu-bawaan-openwrt)
- [Perangkat keras](#perangkat-keras)
  - [Verifikasi](#verifikasi)
- [Pemasangan](#pemasangan)
  - [Dari OpenWrt](#dari-openwrt)
  - [Dari firmware bawaan pabrik](#dari-firmware-bawaan-pabrik)
  - [Pemulihan](#pemulihan)
- [Penggunaan](#penggunaan)
  - [Mengaktifkan dan menonaktifkan flow](#mengaktifkan-dan-menonaktifkan-flow)
  - [Statistik](#statistik)
- [Rancangan](#rancangan)
  - [Tertanam di dalam kelas fair](#tertanam-di-dalam-kelas-fair)
  - [Antrean](#antrean)
  - [Peralihan](#peralihan)
  - [Grup tugas](#grup-tugas)
  - [Perbedaan dari versi asli](#perbedaan-dari-versi-asli)
- [Membangun dari kode sumber](#membangun-dari-kode-sumber)
  - [Izin berkas](#izin-berkas)
  - [Rilis](#rilis)
- [Keterbatasan](#keterbatasan)
- [Lihat pula](#lihat-pula)
- [Lisensi](#lisensi)

## Perbandingan dengan penjadwal CPU bawaan OpenWrt

> [!NOTE]
> Dalam README ini, *CPU* berarti apa yang dihitung Linux sebagai CPU, yaitu satu utas perangkat keras, bukan keseluruhan cip. MT7621 pada router ini adalah satu cip dengan dua inti, dan setiap inti menjalankan dua CPU melalui [*simultaneous multithreading*](https://en.wikipedia.org/wiki/Simultaneous_multithreading) (SMT), sehingga jumlahnya menjadi empat.

Jumlah inti dan kecepatan clock sebuah router tidak dapat diubah. Ketika semua CPU sudah sibuk, cara untuk menjaga router tetap responsif adalah menentukan dengan lebih baik tugas mana yang dijalankan berikutnya. Flow merupakan alternatif bagi penjadwal bawaan, EEVDF, untuk situasi seperti itu.

Router dapat berubah dari menganggur menjadi sibuk dalam waktu kurang dari satu detik, dan *Smart Queue Management* (SQM) saja sudah cukup untuk menyebabkannya. Pembentuk lalu lintas (*shaper*) SQM seperti CAKE menangani setiap arah lalu lintas pada satu CPU dalam satu waktu, kecuali varian multiantrean seperti `cake_mq`. Dalam uji unduh melalui CAKE pada router ini, CPU yang paling sibuk terpakai 83% hingga 98%.

Dengan hanya dua inti fisik, ruang yang tersisa untuk pekerjaan lain menjadi terbatas, misalnya untuk server DNS, server DHCP, dan dasbor LuCI. Orang pertama yang mengakses internet ketika router sedang menganggur akan mendapat respons yang cepat, tetapi semua orang setelahnya harus berebut waktu CPU yang tersisa. Flow mengenali tugas yang singkat dan mendesak, lalu mendahulukannya dari komputasi yang panjang, bahkan ketika semua CPU sedang sibuk.

Tabel berikut menunjukkan berapa lama sebuah tugas singkat menunggu CPU pada router dengan `v25.12.6-r3`. Tugas tersebut bangun setiap milidetik, sementara 8 utas membuat keempat CPU terus sibuk.

| Penundaan saat bangun | Flow | Penjadwal bawaan |
|---|---|---|
| Median | 0,12 ms | 0,10 ms |
| Persentil ke-99 | 0,15–0,20 ms | 8,9–11,6 ms |

Persentil ke-99 adalah penundaan yang hanya dilampaui oleh 1% kejadian bangun yang paling lambat, dan penundaan seperti itu dapat menumpuk hingga terasa sebagai jeda. Pada titik tersebut, penundaan dengan flow lebih dari 40 kali lebih singkat.

Hal ini tidak mengorbankan kecepatan. *Throughput* unduhan melalui CAKE tidak menunjukkan perbedaan yang terukur di antara kedua penjadwal, dan pada router yang menganggur keduanya kurang lebih sama cepat. Flow juga dapat dinonaktifkan dan diaktifkan kapan saja tanpa memulai ulang router, sehingga keduanya dapat dicoba pada router yang sama, seperti dijelaskan dalam [Mengaktifkan dan menonaktifkan flow](#mengaktifkan-dan-menonaktifkan-flow).

## Perangkat keras

Firmware ini hanya mendukung satu papan, yaitu Xiaomi Mi Router 4A Gigabit Edition dengan revisi perangkat keras v1, yang dikenali OpenWrt sebagai `xiaomi_mi-router-4a-gigabit`. Papan ini menggunakan *system-on-chip* MediaTek MT7621 dengan RAM 128 MB dan memori flash NOR 16 MB.

Image ini tidak boleh dipasang pada perangkat lain, karena firmware yang dibuat untuk papan yang salah dapat membuat router tidak bisa menyala dengan normal. Hal ini juga berlaku untuk router yang dijual dengan nama yang hampir sama.

- Mi Router 4A 100M Edition dan Mi Router 4C menggunakan MT7628 pada papan yang berbeda.
- Gigabit Edition v2 dan revisi setelahnya memiliki memori flash yang berbeda.

Sysupgrade menolak image yang nama papannya tidak cocok, tetapi pemasangan melalui mode pemulihan bootloader tidak melakukan pemeriksaan tersebut, sehingga perangkat keras harus dipastikan terlebih dahulu sebelum pemasangan melalui mode pemulihan. Model router tercetak pada stiker di bagian bawahnya dan dijelaskan pada [halaman perangkat OpenWrt](https://openwrt.org/toh/xiaomi/xiaomi_mi_router_4a_gigabit_edition). Router yang tidak dapat dipastikan sebagai Gigabit Edition v1 sebaiknya tidak dipasangi firmware ini.

### Verifikasi

*Patch* dari `v25.12.6-r3` dibangun menjadi image lokal, yang juga berisi paket-paket yang digunakan pemiliknya. Image tersebut dipasang dengan sysupgrade pada Gigabit Edition v1 dan diperiksa pada router yang sedang berjalan.

- Router menyala sepenuhnya, dan SSH, dnsmasq, serta LuCI tersedia.
- Port WAN dan port LAN yang digunakan terhubung pada 1 Gbit/s melalui switch DSA mt7530. Port LAN kedua terakhir kali diperiksa pada rilis pertama.
- Log kernel tidak berisi BUG, oops, panic, ataupun stall.
- `kernel.sched_flow` bernilai 1 setelah router dimulai ulang sepenuhnya, dan mengubah nilainya berulang kali saat router terbebani tidak memunculkan masalah pada log kernel.
- Tabel statistik menampilkan aktivitas penjadwalan secara langsung.

## Pemasangan

Setiap rilis berisi image `*-squashfs-sysupgrade.bin` dan berkas `SHA256SUMS`. Image tersebut sebaiknya dicocokkan dengan berkas itu sebelum dipasang:

```sh
sha256sum -c SHA256SUMS 2>/dev/null | grep sysupgrade
```

### Dari OpenWrt

Pada router yang sudah menjalankan OpenWrt, image dipasang di LuCI melalui *System*, *Backup / Flash firmware*, *Flash image*, atau melalui baris perintah:

```sh
sysupgrade -v /tmp/openwrt-25.12.6-ramips-mt7621-xiaomi_mi-router-4a-gigabit-squashfs-sysupgrade.bin
```

Pengaturan tetap dipertahankan setelah pemasangan, kecuali jika opsi `-n` diberikan, yang memulai dari pengaturan awal.

### Dari firmware bawaan pabrik

Image sysupgrade tidak dapat dipasang langsung di atas firmware bawaan Xiaomi. OpenWrt harus dipasang satu kali terlebih dahulu, baik melalui eksploit pada firmware bawaan maupun melalui pemulihan TFTP pada bootloader, seperti yang dijelaskan pada halaman perangkat. Setelah itu, image dipasang dari OpenWrt seperti di atas.

### Pemulihan

Router yang gagal dipasangi firmware dapat dikembalikan ke firmware bawaan melalui mode pemulihan TFTP pada bootloader-nya:

1. Pada komputer yang terhubung dengan kabel ke port LAN, jalankan server gabungan DHCP dan TFTP, misalnya dnsmasq atau alat perbaikan milik Xiaomi, dan letakkan image firmware bawaan yang ditandatangani Xiaomi dengan nama `test.bin` di direktori utama TFTP.
2. Nyalakan router sambil menahan tombol reset hingga lampu indikator berkedip cepat. Bootloader kemudian memperoleh alamat melalui DHCP, meminta `test.bin` melalui TFTP, dan menuliskannya.

Bootloader hanya menerima image dalam format bertanda tangan Xiaomi, sehingga image OpenWrt tidak dapat ditulis dengan cara ini. Pengalamatan dan image firmware bawaan yang sesuai berbeda-beda pada setiap konfigurasi, dan sebaiknya diambil dari halaman perangkat beserta utas forum yang ditautkannya, bukan ditebak. Setelah firmware bawaan kembali, OpenWrt dipasang lagi seperti dijelaskan di atas.

## Penggunaan

Flow tidak memerlukan konfigurasi. Statusnya dapat dibaca kapan saja:

```sh
cat /proc/sys/kernel/sched_flow
```

Nilai 1 berarti flow yang mengambil keputusan, dan 0 berarti penjadwal bawaan yang mengambil keputusan.

### Mengaktifkan dan menonaktifkan flow

Sysctl `kernel.sched_flow` langsung berlaku tanpa perlu memulai ulang router. Setiap tugas berpindah antara antrean flow dan antrean penjadwal bawaan, dan tidak ada status penjadwalan yang diambil alih dari satu pihak ke pihak lainnya:

```sh
sysctl -w kernel.sched_flow=0   # penjadwal bawaan
sysctl -w kernel.sched_flow=1   # flow, aktif sejak router dinyalakan
```

Agar flow tetap nonaktif setelah router dimulai ulang, tambahkan satu baris ke `/etc/sysctl.conf` atau ke sebuah berkas di dalam `/etc/sysctl.d/`:

```
kernel.sched_flow=0
```

### Statistik

Berkas `/proc/sys/kernel/sched_flow_stats` menampilkan tabel berisi keputusan yang telah diambil flow sejak router dinyalakan, serupa dengan tabel `infinity_stats` dari proyek [infinity-scheduler](https://github.com/galpt/infinity-scheduler):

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

Penghitung hanya bertambah selama flow aktif.

#### Penempatan

Blok `PLACEMENT` menghitung tugas yang langsung dikirim ke sebuah CPU saat bangun, tugas yang diambil CPU dari antrean, dan CPU menganggur yang dibangunkan untuk tugas dalam antrean.

#### Jatah waktu

Blok `SLICES` menghitung seberapa sering sebuah tugas tetap memakai CPU dengan jatah waktu (*slice*) baru, dihentikan ketika masih dapat berjalan, atau diminta menyerahkan CPU-nya kepada tugas lain. Baris terakhir menghitung panggilan `sched_yield()` yang membuat tugas lain yang menunggu dapat berjalan. Hanya sedikit program pada router yang menggunakan panggilan tersebut, sehingga nilainya biasanya tetap nol atau mendekati nol.

#### Terlambat dimulai

Setiap tugas dalam antrean memiliki batas waktu kapan tugas itu seharusnya berjalan. Blok `STARTED LATE` menghitung tugas yang dimulai setelah batas waktu tersebut, terpisah antara tugas yang kritis terhadap latensi dan tugas lainnya.

#### Skor

Berbeda dengan blok lainnya, blok `SCORES` menampilkan keadaan sesaat, bukan hitungan yang terus bertambah. Blok ini menunjukkan skor kekritisan latensi rata-rata dan tertinggi dari beberapa periode terakhir, beserta skor minimum agar sebuah tugas dianggap kritis terhadap latensi.

## Rancangan

*Patch* ini bekerja di dalam kelas penjadwalan fair, `kernel/sched/fair.c`. Setiap titik masuk kelas tersebut memeriksa `kernel.sched_flow` terlebih dahulu. Ketika flow aktif, titik masuk itu bercabang ke `kernel/sched/flow.h`, dan ketika flow nonaktif, kode EEVDF di bawah percabangan berjalan tanpa perubahan. Rumus-rumusnya dipisahkan di `kernel/sched/flow_calc.h`, dan statistiknya di `kernel/sched/flow_stats.h`.

### Tertanam di dalam kelas fair

Penjadwal sched_ext ditulis dalam BPF, dan harus dimuat serta terus dijalankan. Hal itu tidak dapat dilakukan pada router ini, karena kernelnya tidak memiliki *trampoline* BPF yang dibutuhkan sched_ext pada MIPS. Oleh karena itu, logikanya menjadi bagian dari kelas fair, yang selalu tersedia.

### Antrean

Tugas yang boleh berpindah menunggu dalam satu antrean yang digunakan bersama oleh semua CPU, dan tugas yang terikat pada satu CPU menunggu dalam antrean milik CPU tersebut. Keduanya diurutkan menurut tenggat virtual pada satu jam virtual yang berlaku untuk seluruh sistem. Nilai *nice* menentukan seberapa cepat waktu CPU dibebankan kepada sebuah tugas dan menjadi bagian dari skornya, tetapi tidak mengubah panjang jatah waktunya.

### Peralihan

Penulisan ke `kernel.sched_flow` menghentikan semua CPU sejenak, mengeluarkan setiap tugas dari antrean salah satu pihak, mengatur ulang status penjadwalannya, dan memasukkannya ke antrean pihak yang lain.

### Grup tugas

Grup tugas diperlakukan setara tanpa hierarki selama flow aktif, seperti pada mode bawaan versi asli, sehingga pengaturan cgroup `cpu.weight` dan `cpu.max` tidak berpengaruh. Keduanya berfungsi seperti biasa selama flow nonaktif. Sistem OpenWrt pada umumnya tidak menggunakan keduanya.

### Perbedaan dari versi asli

- Pemeriksaan yang dilakukan versi asli pada setiap *tick* dijalankan oleh sebuah pewaktu setiap satu milidetik selama ada tugas yang menunggu, sehingga tidak bergantung pada laju *tick* kernel, yang pada router ini adalah 100 Hz.
- *Deadline server* milik kernel, yang mencegah tugas waktu nyata membuat semua tugas lain tidak mendapat giliran, tetap berlaku.
- Bagian untuk CPU hibrida, beberapa cache tingkat terakhir, penskalaan frekuensi, dan status menganggur ditiadakan, karena perangkat kerasnya tidak memiliki semua itu. Mode opsional helicoprion juga ditiadakan.

## Membangun dari kode sumber

Satu skrip menghasilkan image tersebut:

```sh
git clone https://github.com/galpt/flow-cpusched-mi4ag.git
cd flow-cpusched-mi4ag
./build.sh
```

Skrip ini menjalankan empat langkah:

1. Mengkloning OpenWrt pada tag `v25.12.6` dan memasang feed-nya.
2. Menyalin `patches/999-sched-fair-coexist-fair-group.patch` ke dalam kumpulan *patch* ramips 6.12.
3. Mengaktifkan `CONFIG_SCHED_FLOW` pada konfigurasi kernel dan mengisi profil perangkat dari `config/mi4ag.seed.config`.
4. Membangun image, yang ditempatkan di `openwrt/bin/targets/ramips/mt7621/`.

Kontribusi sangat diterima, baik untuk memperbaiki masalah maupun untuk menambah dukungan bagi perangkat lain. Laporan mengenai perangkat keras sebaiknya menyebutkan model persis yang digunakan dalam pengujian.

### Izin berkas

Skrip ini menetapkan `umask 022`, yang sebaiknya tidak diubah. Dengan umask yang lebih ketat, berkas-berkas sistem berkas root dibuat dengan mode 0600 dan 0700, yang disalin OpenWrt apa adanya ke dalam image squashfs. Akibatnya, pengguna ubus yang tidak memiliki hak istimewa tidak dapat menjalankan `/sbin/ubusd`, procd berhenti sebelum memulai layanan apa pun, dan router menyala dengan jaringan yang mati tanpa melaporkan kesalahan.

### Rilis

Alur kerja `.github/workflows/build.yml` menjalankan skrip yang sama untuk setiap tag yang cocok dengan `v*`.

#### Rilis draf

Alur kerja tersebut melampirkan image, `SHA256SUMS`-nya, `BUILD_INFO.txt` yang mencatat commit OpenWrt dan *patch*-nya, manifes build, `.config` lengkap, dan arsip kode sumber ke sebuah rilis draf. Draf itu diterbitkan setelah sebuah build dari kode sumber dengan tag yang sama dipasang dan dipastikan berfungsi pada perangkat keras.

#### Reproduksibilitas

Image OpenWrt tidak dapat direproduksi hingga identik bit demi bit, sehingga berkas biner yang dilampirkan tidak identik dengan hasil build lain dari kode sumber yang sama. Berkas tersebut diperiksa dengan `SHA256SUMS` dan asal-usul yang tercatat di `BUILD_INFO.txt`, bukan dengan memasang ulang berkas biner rilis.

## Keterbatasan

- Hanya mode bawaan scx_flow yang diterapkan, dan pengaturan cgroup `cpu.weight` dan `cpu.max` tidak berpengaruh selama flow aktif.
- Tugas dengan prioritas lebih tinggi mendapat keunggulan yang lebih kecil atas tugas lain dibandingkan dengan pada penjadwal bawaan.
- *Patch* ini ditulis untuk kernel 6.12.112 yang disertakan dalam OpenWrt 25.12.6. Versi kernel lain mungkin memerlukan penyesuaian *patch*.

## Lihat pula

- [Xiaomi Mi Router 4A Gigabit Edition](https://openwrt.org/toh/xiaomi/xiaomi_mi_router_4a_gigabit_edition) dalam *Table of Hardware* OpenWrt
- [Penjadwal EEVDF](https://docs.kernel.org/scheduler/sched-eevdf.html) dalam dokumentasi kernel Linux
- [Kelas penjadwal yang dapat diperluas](https://docs.kernel.org/scheduler/sched-ext.html) (sched_ext) dalam dokumentasi kernel Linux

## Lisensi

flow-cpusched-mi4ag merupakan *patch* untuk kernel Linux, dan karena itu tersedia di bawah lisensi yang sama, yaitu [GNU General Public License, hanya versi 2](LICENSE).
