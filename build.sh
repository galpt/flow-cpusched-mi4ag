#!/bin/sh
# Build OpenWrt 25.12.6 for the Xiaomi Mi Router 4A Gigabit Edition (v1) with
# the flow scheduler patch applied. Reproduces the image that was verified on
# real hardware. Works the same locally and in CI.
#
# Usage:
#   ./build.sh [path-to-openwrt-tree]
# With no argument it clones OpenWrt at the pinned tag into ./openwrt.

set -eu

# CRITICAL: a umask of 077 at clone/checkout time gives the rootfs files modes
# 0600/0700, which OpenWrt copies into the squashfs. The unprivileged `ubus`
# user then cannot exec /sbin/ubusd, procd stalls before starting any service,
# and the router boots to a dead network. Always build with a readable umask.
umask 022

OPENWRT_TAG="v25.12.6"
OPENWRT_URL="https://github.com/openwrt/openwrt.git"
PROFILE="xiaomi_mi-router-4a-gigabit"

HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
TREE=${1:-"$HERE/openwrt"}

if [ ! -d "$TREE/.git" ]; then
	echo ">> cloning OpenWrt $OPENWRT_TAG into $TREE"
	git clone --depth 1 --branch "$OPENWRT_TAG" "$OPENWRT_URL" "$TREE"
fi

cd "$TREE"

echo ">> updating and installing feeds"
./scripts/feeds update -a
./scripts/feeds install -a

echo ">> installing the flow patch"
cp "$HERE/patches/999-sched-fair-coexist-fair-group.patch" \
	target/linux/ramips/patches-6.12/999-sched-fair-coexist-fair-group.patch

echo ">> enabling CONFIG_SCHED_FLOW in the mt7621 kernel config"
grep -q '^CONFIG_SCHED_FLOW=y' target/linux/ramips/mt7621/config-6.12 || \
	echo 'CONFIG_SCHED_FLOW=y' >> target/linux/ramips/mt7621/config-6.12

echo ">> seeding .config"
cp "$HERE/config/mi4ag.seed.config" .config
make defconfig

echo ">> building"
make download
make -j"$(nproc)" V=s

OUT="bin/targets/ramips/mt7621"
echo ">> done; artifacts in $TREE/$OUT"
ls -l "$OUT"/*"$PROFILE"*squashfs-sysupgrade.bin
sha256sum "$OUT"/*"$PROFILE"*squashfs-sysupgrade.bin
