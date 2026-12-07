#!/bin/bash
# kuncy7's mac80211/ath11k kmods for one D50, with patches/mac80211 on top.
# Not for the released images: see this branch's README. Pins, feeds, config and
# tree patches come from this repository at the given commit, so the kernel and
# its vermagic are the same as that release's image.
# Usage: ci/build-kmods.sh <public-commit> <work-dir> <out-dir>
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
REPO=$(dirname "$HERE")
PUB_SHA=$1 WORK=$2 OUT=$3
PUB=$WORK/public
REL_ADD=100   # our release = kuncy7's + 100, so kuncy7's feed never replaces it
KMODS="kmod-ath kmod-ath11k kmod-ath11k-ahb kmod-ath11k-pci kmod-cfg80211 kmod-mac80211"

git clone -q https://github.com/Wildside-UK/openwrt-d50-mbim-nss.git "$PUB"
git -C "$PUB" checkout -q "$PUB_SHA"
TREE_REV=$(sed -nE 's/^TREE_REV=([0-9a-f]{40}).*/\1/p' "$PUB/ci/build.sh")
FEED=$(head -1 "$PUB/ci/distfeeds.list")
TAG=$(echo "$FEED" | grep -oE 'ipq50xx-[0-9]{4}\.[0-9]{2}\.[0-9]{2}')
echo "== public $PUB_SHA = $TAG, kuncy7 tree $TREE_REV"

T=$WORK/openwrt
git clone -q --filter=blob:none https://github.com/kuncy7/openwrt-nss-edma.git "$T"
cd "$T"; git checkout -q "$TREE_REV"
cp "$PUB/ci/feeds.conf" feeds.conf
./scripts/feeds update -a >/dev/null
./scripts/feeds install -a >/dev/null
# A restored cache is moved in, not copied: the runner has little spare disk and
# moving is seconds rather than minutes. A wrong tree's staging_dir would give the
# kmods the wrong vermagic, and the check against kuncy7's own feed kmod below
# fails loudly on that, so a stale cache cannot ship a bad module.
if [ -n "${KMODS_CACHE:-}" ]; then
	for d in dl staging_dir; do
		[ -d "$KMODS_CACHE/$d" ] || continue
		echo "== cache: restoring $d"; rm -rf "$T/$d"; mv "$KMODS_CACHE/$d" "$T/$d"
	done
fi

for p in "$PUB"/patches/openwrt/*.patch "$PUB"/patches/umbim/*.patch; do
	[ -e "$p" ] || continue
	echo "   public $(basename "$p")"; git apply "$p"
done

echo "== private mac80211 patches"
PD=package/kernel/mac80211/patches/nss-extra/ath11k
[ -d "$PD" ] || { echo "no $PD in this tree"; exit 1; }
for p in "$REPO"/patches/mac80211/*.patch; do echo "   $(basename "$p")"; cp "$p" "$PD/"; done
MK=package/kernel/mac80211/Makefile
REL=$(sed -nE 's/^PKG_RELEASE:=([0-9]+)$/\1/p' $MK); [ -n "$REL" ] || { echo "PKG_RELEASE not a plain number"; exit 1; }
sed -i -E "s/^PKG_RELEASE:=$REL$/PKG_RELEASE:=$((REL + REL_ADD))/" $MK
echo "   PKG_RELEASE $REL -> $((REL + REL_ADD))"

echo "== config (public diffconfig)"
cp "$PUB/ci/diffconfig" .config
make defconfig >/dev/null
for p in $KMODS; do grep -qE "^CONFIG_PACKAGE_$p=[ym]" .config || { echo "missing $p"; exit 1; }; done

echo "== build: tools, toolchain, kernel, mac80211"
J=$(($(nproc) + 1))
make -j$J download >/dev/null
for t in tools/install toolchain/install target/linux/compile package/kernel/mac80211/compile; do
	echo "   $t"
	make -j$J $t || { make -j1 V=s $t 2>&1 | tail -200; exit 1; }
done
echo "== collect"
mkdir -p "$OUT"
for k in $KMODS; do
	f=$(find bin -name "$k-[0-9]*-r$((REL + REL_ADD)).apk" | head -1)
	[ -n "$f" ] || { echo "no $k apk"; exit 1; }
	cp "$f" "$OUT/"
done

echo "== vermagic against kuncy7's own $TAG kmod-ath11k"
APK=staging_dir/host/bin/apk
V=$WORK/vm; mkdir -p $V/ours $V/feed
FV=$(ls "$OUT"/kmod-ath11k-[0-9]*.apk | sed -E "s#.*/kmod-ath11k-##; s#-r[0-9]+\.apk##")-r$REL
curl -sfL -o $V/feed.apk "${FEED%/packages.adb}/kmod-ath11k-$FV.apk" || { echo "cannot fetch feed kmod-ath11k-$FV.apk"; exit 1; }
$APK extract --allow-untrusted --destination $V/feed $V/feed.apk
$APK extract --allow-untrusted --destination $V/ours "$OUT"/kmod-ath11k-[0-9]*.apk
vm() { strings "$(find "$1" -name ath11k.ko | head -1)" | sed -n 's/^vermagic=//p'; }
A=$(vm $V/feed) B=$(vm $V/ours)
echo "   feed: $A"; echo "   ours: $B"
[ -n "$A" ] && [ "$A" = "$B" ] || { echo "vermagic differs"; exit 1; }
cmp -s <(find $V/feed -name '*.ko' -printf '%P\n' | sort) <(find $V/ours -name '*.ko' -printf '%P\n' | sort) || { echo "module list differs"; exit 1; }
# Build dirs are auto-removed after compile, so check the shipped module.
GB='added %d-%d MHz for %c%c'
strings "$(find $V/ours -name ath11k.ko | head -1)" | grep -qF "$GB" || { echo "GB patch not in our ath11k.ko"; exit 1; }
strings "$(find $V/feed -name ath11k.ko | head -1)" | grep -qF "$GB" && { echo "feed ath11k.ko already has it?"; exit 1; }
echo "   GB table present in our ath11k.ko, absent from the feed's"

{ echo "TAG=$TAG"; echo "PUBLIC=$PUB_SHA"; echo "TREE_REV=$TREE_REV"; echo "RELEASE=$((REL + REL_ADD))"; echo "VERMAGIC=$B"; } > "$OUT/BUILD"
(cd "$OUT" && sha256sum *.apk > sha256sums)
# Last, so the vermagic check above still has staging_dir/host/bin/apk.
if [ -n "${KMODS_CACHE:-}" ]; then
	mkdir -p "$KMODS_CACHE"
	for d in dl staging_dir; do
		rm -rf "$KMODS_CACHE/$d"
		[ -d "$T/$d" ] && mv "$T/$d" "$KMODS_CACHE/$d"
	done
	echo "== cache: dl and staging_dir put by for the next run"
	du -sh "$KMODS_CACHE"/* 2>/dev/null || true
fi

ls -la "$OUT"; cat "$OUT/BUILD"
