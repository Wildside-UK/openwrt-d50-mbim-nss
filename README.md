# home-kmods

Wi-Fi kernel modules built for one router, not for the released images.

This branch rebuilds kuncy7's `mac80211`/`ath11k` for a commit of this
repository with `patches/mac80211/` added, `PKG_RELEASE` + 100 so the kmod feed
never replaces them, and a check against kuncy7's own `kmod-ath11k` for the same
release: same vermagic, same module list, the patch present in ours and absent
from his.

- `999-999-d50-964`: GB gets 5725-5850 MHz (channels 149-165), which the ath11k
  firmware's regulatory database leaves out. From
  [ADCDS/openwrt-xiaomi-ax3000t-rd03v2](https://github.com/ADCDS/openwrt-xiaomi-ax3000t-rd03v2)
  v2.1.4, patch 964. Posted to ath11k and linux-wireless on 7 December 2026.

Ofcom IR 2030 permits 5725-5850 MHz indoors at 200 mW EIRP and wireless-regdb
has carried the same rule for GB since 2021, so channels 149-165 under
`country=GB` at 23 dBm are within the UK allocation. The firmware's table is
simply missing the band: it maps GB to the EU ETSI domain, which stops at
5710 MHz. The patch fills that gap, for the matching country only, and never
over a band the firmware already covers.

The released images do not carry it and will not, for one reason: this copy
raises the GB entry's ceiling to 29 dBm so the higher setting stays selectable
on this hardware. Compliance then rests on whatever `txpower` is configured,
wherever the image ends up. That is a fair call for one router set to 23 dBm
indoors and a poor thing to hand to strangers.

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
