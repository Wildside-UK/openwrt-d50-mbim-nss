# home-kmods

Wi-Fi kernel modules built for one router, not for the released images.

This branch rebuilds kuncy7's `mac80211`/`ath11k` for a commit of this
repository with `patches/mac80211/` added, `PKG_RELEASE` + 100 so the kmod feed
never replaces them, and a check against kuncy7's own `kmod-ath11k` for the same
release: same vermagic, same module list, the patch present in ours and absent
from his.

- `999-999-d50-964`: GB gets 5725-5850 MHz (channels 149-165) at 23 dBm,
  NO-OUTDOOR, which the ath11k firmware's regulatory database leaves out. From
  [ADCDS/openwrt-xiaomi-ax3000t-rd03v2](https://github.com/ADCDS/openwrt-xiaomi-ax3000t-rd03v2)
  v2.1.4, patch 964, unchanged.
- `999-999-d50-965`: raises that ceiling to 29 dBm. Local to this branch, never
  upstream and never in a released image: above 23 dBm is the operator's
  decision for one installation, not a default.

Ofcom IR 2030 permits 5725-5850 MHz indoors at 200 mW EIRP and wireless-regdb
has carried the same rule for GB since 2021, so channels 149-165 under
`country=GB` at 23 dBm are within the UK allocation. The firmware's table is
simply missing the band: it maps GB to the EU ETSI domain, which stops at
5710 MHz. The patch fills that gap, for the matching country only, and never
over a band the firmware already covers.

The released images do not carry it. It is an out-of-tree change to how the
driver handles the regulatory rules the firmware sends, posted to ath11k and
linux-wireless on 7 December 2026 and not reviewed by anyone yet. Until it is,
it stays on one router.

The kernel's vermagic and configuration hash come from the release being built,
so every release needs its own build. A kernel module from one release will not
load on another.

## Building

Put a commit of this repository (or a branch name) in `PUBLIC_REF` and push.
The workflow runs on every push to this branch; a workflow on a branch other
than the default one cannot be started by hand.

Artifact `home-kmods-<tag>-<sha>`: the six kmod apks, `BUILD` (release tag,
public commit, kuncy7 tree revision, `PKG_RELEASE`, vermagic) and `sha256sums`.
Roughly three hours on a GitHub runner.

## The tools and toolchain cache

A full run is about three hours, and roughly half of that is `tools/install` and
`toolchain/install`, which depend on the kuncy7 tree revision, the config, the
feeds and the public patches - never on `patches/mac80211`. `ci/cache-key.sh`
builds the key from the first four, so changing the GB patch and rebuilding
reuses them and only the kernel and mac80211 are compiled again.

A new kuncy7 release changes the tree revision, so its first build is a miss and
pays the full three hours. That is the one case where there is nothing to reuse.

A stale or wrong cache cannot ship a bad module: `ci/build-kmods.sh` checks the
vermagic of our `ath11k.ko` against kuncy7's own kmod for that release and fails
if they differ.
