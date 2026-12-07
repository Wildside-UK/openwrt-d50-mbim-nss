#!/bin/bash
# Prints "key=<tree-rev>-<hash>" for a public commit, for the tools/toolchain cache.
# Those two depend on the kuncy7 tree revision, the config, the feeds and the public
# patches, and never on patches/mac80211, which is rebuilt every run. Iterating on the
# GB patch therefore keeps the cache and skips about half the build.
# Usage: ci/cache-key.sh <public-commit>
set -euo pipefail
SHA=$1
D=$(mktemp -d); trap 'rm -rf "$D"' EXIT
git clone -q --filter=blob:none https://github.com/Wildside-UK/openwrt-d50-mbim-nss.git "$D"
git -C "$D" checkout -q "$SHA"
TREE_REV=$(sed -nE 's/^TREE_REV=([0-9a-f]{40}).*/\1/p' "$D/ci/build.sh")
[ -n "$TREE_REV" ] || { echo "no TREE_REV in ci/build.sh at $SHA" >&2; exit 1; }
# Each glob is guarded: patches/umbim is empty at some commits, and an unmatched
# glob would make cat fail and take the script with it under set -e.
inputs() {
	cat "$D/ci/diffconfig" "$D/ci/feeds.conf" "$D/ci/distfeeds.list"
	for p in "$D"/patches/openwrt/*.patch "$D"/patches/umbim/*.patch; do
		[ -e "$p" ] || continue
		cat "$p"
	done
	return 0
}
H=$(inputs | sha256sum | cut -c1-12)
echo "key=${TREE_REV:0:12}-$H"
