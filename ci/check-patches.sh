#!/bin/bash
# Do our patches still apply? Run after `make download`, before the long build.
#
# Two kinds of drift, and only one of them was already caught:
#
#   1. A patch of ours no longer applies to kuncy7's TREE. `git apply` in
#      build.sh fails on that immediately, so it is already cheap.
#
#   2. A patch of ours DROPS A PATCH FILE into package/<...>/patches/, and that
#      nested patch no longer applies to the package's own upstream source.
#      Nothing notices until OpenWrt prepares that package, which on
#      2026-12-15 was 85 minutes into the build (issue #22): upstream uclient
#      had adopted our header-buffer fix, so our copy of it was rejected.
#
# This checks (2) by extracting each affected package's downloaded tarball and
# dry-running the nested patch against it.
#
# It will not fail the build on its own uncertainty: if it cannot work out
# which tarball belongs to a package it says so and carries on, because a
# false stop here costs a release.
#
# Usage: ci/check-patches.sh <openwrt-dir>
set -uo pipefail
WORK=${1:?usage: check-patches.sh <openwrt-dir>}
cd "$WORK"

# Our tree patches are applied with `git apply`, not committed, so everything
# they added is untracked.
mapfile -t nested < <(git status --porcelain --untracked-files=all 2>/dev/null \
  | sed -n 's/^?? //p; s/^A  //p' \
  | grep -E '^package/.*/patches/.*\.patch$' | sort)

if [ ${#nested[@]} -eq 0 ]; then
  echo "== nested patch check: we add none, nothing to check"
  exit 0
fi

echo "== nested patch check: ${#nested[@]} patch(es) we add to package sources"
fail=0
for np in "${nested[@]}"; do
  pkgdir=${np%/patches/*}
  name=$(sed -n 's/^PKG_NAME:=//p' "$pkgdir/Makefile" | head -1)
  [ -n "$name" ] || name=$(basename "$pkgdir")

  # The tarball `make download` just fetched. More than one version can sit in
  # dl/ across reruns, so take the newest.
  tarball=$(ls -1t dl/"$name"-*.tar.* 2>/dev/null | head -1)
  if [ -z "$tarball" ]; then
    echo "   ?  $np - no dl/$name-*.tar.* to test against, skipped"
    continue
  fi

  tmp=$(mktemp -d)
  case $tarball in
    *.zst) zstdcat "$tarball" 2>/dev/null | tar -C "$tmp" -xf - ;;
    *)     tar -C "$tmp" -xf "$tarball" ;;
  esac
  src=$(find "$tmp" -mindepth 1 -maxdepth 1 -type d | head -1)
  if [ -z "$src" ]; then
    echo "   ?  $np - $tarball did not extract to a single directory, skipped"
    rm -rf "$tmp"; continue
  fi

  if out=$(patch -p1 --dry-run --force -d "$src" -i "$WORK/$np" 2>&1); then
    echo "   ok $np  (against $(basename "$tarball"))"
  else
    fail=1
    echo "   FAILS $np  (against $(basename "$tarball"))"
    echo "$out" | sed 's/^/        /'
    echo "        This patch no longer applies to $name's own source."
    echo "        Most likely upstream has adopted it: check $name's git log"
    echo "        for the change, and if it is there, delete the patch."
  fi
  rm -rf "$tmp"
done

if [ "$fail" = 1 ]; then
  echo
  echo "PATCH CHECK FAILED: stopping before the build rather than 85 minutes into it."
  exit 1
fi
echo "== nested patch check: all apply"
