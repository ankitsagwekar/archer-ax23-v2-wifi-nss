# Stable OpenWrt source profiles

`scripts/build.sh --stable latest <new-build-directory>` selects the highest
upstream `vYY.MM.PATCH` tag. Pass a tag instead of `latest` to rebuild a specific
release. Stable builds require a source profile under `config/stable/<tag>/`.

To add support for a release, port the AX23 v2 device and wired, Wi-Fi and PPPoE
NSS changes to that tag's kernel and packages. Add these files:

- `sources.conf` with the four full commit IDs from the port. Use
  [the default pins](../sources.conf) as the format. Set `openwrt_pin` to the
  commit the upstream tag points to, including for annotated tags. For a
  separate kernel donor, set `kernel_pin` to its full commit ID and provide a
  `stage-kernel.sh` that takes the release tree and the staged donor tree as
  arguments. The port and NSS staging scripts at the other pins must accept
  the tree they are applied to.
- `feeds.conf` with matching feed commits. Use the
  [default feeds](../feeds.conf) as the format.
- Optional `ax23-wifi-nss.diffconfig` and `patches/` overrides when the
  project defaults need changes. A patch override directory must provide the
  same named patches as the project directory.

Test the resulting image on an AX23 v2. Check ART board-file generation,
slot 0 boot with slot 1 retained, and wired, Wi-Fi and PPPoE offload. The
build only verifies the build configuration and sysupgrade metadata.

### v25.12.7

This profile uses OpenWrt v25.12.7 userspace and release feed pins. It stages
the AX23 v2 port and NSS on the Linux 6.18 donor specified by `kernel_pin`,
then copies the matching kernel patches, target files and wireless stack into
the release checkout using the profile's `stage-kernel.sh`.

The public Low-profile image built with Linux 6.18.55. Image inspection
confirmed the AX23 v2 FIT configuration, the 8 MiB NSS reservation, wired
NSS and ECM, ath11k NSS, the PPPoE manager, and the ART preinit hook. The
image passed `sysupgrade -T` and booted in slot 0 on a physical AX23 v2.
Slot 1 booted successfully as fallback. Both access points came up, including
5 GHz on channel 100 after DFS channel availability checking.

- A 16.5 MB wired IPv4 download over PPPoE coincided with 13,955 additional
  NSS IPv4 lookup hits and 17,267,737 additional PPPoE NSS receive bytes.
- Installed-firmware validation over SSH measured 91,544 KiB before the
  radio probe and 62,500 KiB after it. Both PHYs initialized and the Q6
  remote processor was running. The separate read-only RAM boot remains untested.
- During the 32 MiB phone download from a wired PC, the 5 GHz QCN6122 NSS
  counters increased by 41,077 transmitted packets and 4,527 delivered
  receive packets. The counters also include other traffic in the test window.
  A separate 2.4 GHz client traffic test remains pending.
- Wi-Fi NSS remained enabled after a normal reboot to slot 0. Wired NSS and
  the PPPoE manager were active, and all non-NSS configuration files matched
  their pre-test checksums.

#### IPv6 prefix delegation over PPPoE

On the tested PPPoE connection, OpenWrt sent a DHCPv6 IA_PD request. The
server replied with status 6 (`NoPrefixAvail`) for both the automatic request
and an explicit /64 hint. The router could reach public IPv6 endpoints from
its WAN address. OpenWrt's temporary prefix-extension test gave a wired LAN
client a public address and default route, but IPv6 ping and HTTPS from
that client failed. IPv4 HTTPS passed after the original settings were
restored. This image keeps the standard DHCPv6 behavior. Routed LAN IPv6
requires a prefix delegated or otherwise routed to the router by the ISP.

For later releases, track updates to Linux 6.18 and the NSS wireless stack
separately from updates to OpenWrt userspace. Build and test the kernel,
ath11k, wired NSS and PPPoE against each release. Use kernel modules built
alongside the firmware because this profile has its own kernel ABI. Moving
the board into upstream OpenWrt would reduce the work needed when changing
kernel versions. NSS still needs its own compatibility checks.
