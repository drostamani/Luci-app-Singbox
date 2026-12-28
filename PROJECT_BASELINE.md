# Luci-app-Singbox `v1.0.6` Golden Baseline

> **Single Source of Truth:** Released **`v1.0.6`** (previous `v1.0.5` at `85cfa19`, `v1.0.4` at `012f50a`, `v1.0.3` at `9616c96`, `v1.0.2` at `937cd31`, `v1.0.1` at `5d4e413`, and `v1.0.0` at `a59206622edb83ff7e7cd9af9d078e7abe039061` remain immutable). Do not rewrite stable baseline logic without explicit request.

## 1. Release Identity (`v1.0.6`)
- **Repo / Branch:** `https://github.com/drostamani/Luci-app-Singbox.git` | `main`
- **Release Tag:** `v1.0.6` (annotated, pushed); previous `v1.0.5` (`85cfa19`), `v1.0.4` (`012f50a`), `v1.0.3` (`9616c96`), `v1.0.2` (`937cd31`), `v1.0.1` (`5d4e413`), `v1.0.0` (`478e177` -> `a592066`, pushed & immutable); local `v1-stable-baseline` (router-verified `192.168.100.40`, local-only)
- **Version:** `1.0.6` synced in `VERSION`, `luci-app-singbox_1.0.6_all/VERSION`, `files/usr/share/singbox/VERSION`, `Makefile`, `install.sh`, `core.uc`, `update.js`, `build_apk.sh`
- **Platform / Core:** OpenWrt `fw4`/`nftables` (`apk` on `25.12+` & `opkg` on `fw4`-based releases; `ucode`, `procd`). Sing-box latest auto-resolved (`1.14.8` fallback SHA256 map; feed min `1.14.0`; automatic `sing-box-tiny` fallback on low storage `15MB..MIN_ERR_MB`).

## 2. Package Layout & Router Rootfs (34 Tracked Files)
- **Root:** `install.sh`, `build_apk.sh`, `Makefile`, `VERSION`, `README.md`, `.gitignore`, `.github/workflows/build-packages.yml`
- **`luci-app-singbox_1.0.6_all/`:** `install.sh`, `VERSION`, `files/`:
  - `/etc/config/singbox` (`conffile`; defaults: `enabled=0`, `mode=tproxy`, `tproxy_port=1536`, `mixed_port=2080`, `mixed_lan_access=1`, `clash_api_port=9090`, `current_node=auto`, `bypass_iran=1`, `block_ads=1`, `log_enabled=1`, `log_level=warn`, `remote_dns=https://1.1.1.1/dns-query`, `direct_dns=local`, `dns_strategy=prefer_ipv4`, `dns_hijack=1`, `ipv6_proxy=0`, `disable_fakeip=1`, `auto_update=0`, `auto_update_interval=12`)
  - `/etc/init.d/singbox` (`START=99`, `STOP=10`, `USE_PROCD=1`, `ready_hook`), `/etc/hotplug.d/iface/30-singbox`, `/etc/sysctl.d/99-singbox.conf`, `/etc/uci-defaults/99_singbox`
  - `/usr/bin/singbox-ctl` (`ucode` CLI), `/usr/share/singbox/{firewall.include,VERSION}`
  - `/usr/share/luci/menu.d/luci-app-singbox.json`, `/usr/share/rpcd/acl.d/luci-app-singbox.json`, `/usr/share/rpcd/ucode/luci.sbclient`
  - `/usr/share/ucode/singbox/{core.uc,gen.uc,parser.uc,rpc.uc,util.uc}`
  - `/www/luci-static/resources/singbox/{common.js,singbox.css}`
  - `/www/luci-static/resources/view/singbox/{overview.js,nodes.js,profiles.js,acl.js,tools.js,update.js,logs.js}`
- **Untracked / Runtime:** `/etc/singbox/rules/{ads-merged-domains,ads-merged-ips,iran-all-domains,iran-all-ips}.srs` (`drostamani/sing-box-iran-rules`), `*.apk`, `*.ipk`, `*.tar.gz`.

## 3. Stabilized `v1.0.0` Architecture & Fixes
### A. Firewall, Network & Kernel (`firewall.include`, `99_singbox`, `99-singbox.conf`, `30-singbox`)
- **`fw4`:** Zone `singbox` (`tun0`, `masq=1`, `mtu_fix=1`), LAN `mtu_fix=1`, forwardings `lan<->singbox` and `singbox->wan`. Legacy `firewall.singbox_fwd_wan` (`wan->singbox`) deleted; no `wan->wan` mutations.
- **`table inet singbox`:** `prerouting` scoped to `iifname { "lo", $lan_ifs_nft }` (all `lan`/`guest` zones), `lo` requires `OUT_FWMARK=8229` (`0x2025`), TPROXY `FWMARK=8228` (`0x2024`), table `100`, `DIRECT_UID_PREF=500` (`nobody` -> `main`), `dnsmasq` UID & UDP `{67,68,123,546,547}` return, RFC1918/ULA (`fc00::/7`) bypass. `ipv6_proxy=1` enables Dual-Stack IPv6 TPROXY; otherwise non-local LAN IPv6 is rejected in `forward`.
- **Hooks & Hotplug:** `99-singbox-tproxy.nft` only in `tproxy` mode (`lo` + LAN/guest ifs); `99-singbox-offload.nft` restricted to `ct state established,related` (`0x2024/0x2025`, `tun0`). 5-tier RAM sysctl (`<=64/128/256/512/>512 MB`) with conditional `bbr`/`fq`. `30-singbox` covers `wan`/`wan6`/`wwan`/`modem*`/`lte*` + `wan` zone nets (`mkdir` lock, 15s debounce, `/tmp/singbox/last_dns` check). Looping `ip rule del` / `ip -6 rule del` clears table `100`/`2022`; `fw4 check` guards reloads.

### B. Service, Core & Profiles (`init.d/singbox`, `core.uc`, `gen.uc`, `parser.uc`, `util.uc`, `rpc.uc`)
- **ProCD Init:** Runs `singbox-ctl gen` + `sing-box check -c /tmp/singbox/config.json`, `nofile="1048576 1048576"`, `fq` qdisc, 7-tier `GOMEMLIMIT`/`GOGC` (`28MiB/50` to `512MiB/100`), auto-VM `QUIC_GO_DISABLE_GSO=true` (`quic_disable_gso` `auto|1|0`), `respawn 3600 5 0`.
- **Readiness Hook:** Waits for `:6450` + TPROXY TCP/UDP (or `tun0`); skips `output-start` and `dnsmasq` hijack on timeout to avoid blackholes. Dnsmasq drop-in sets `no-resolv`, `server=127.0.0.1#6450`, `clear-on-reload`, `no-negcache`.
- **RPCD & ACL:** 38 `luci.sbclient` methods (`12` read / `26` write; includes `upgrade_panel`, `get_proxy_settings`, `save_proxy_settings`, `get_lan_devices`, `save_device_policy`, `delete_device_policy`; probes `get_egress_info`, `test_latency`, `test_nat`, `test_dns`, `run_speed_test`, `check_core_update` in `write.ubus`; `read.uci: ["singbox"]`, no `write.uci`). Legacy `luci.sbclient.json` removed.
- **Core Integrity:** Atomic `util.write_file()`, `util.file_sig()`, `is_safe_id/port/host/host_port()` + `sh_escape()`, cached `detect_core_capabilities()` (`with_clash_api`/`clash_api_enabled`, `core_variant`: `full`/`tiny`) gated into `gen.uc`/`parser.uc`, unified `get_clash_runtime_meta()` (secret + selector from `/tmp/singbox/config.json`), `get_service_status()` (single-expr `jsonfilter` for OpenWrt 25.12 + ucode `json()` parse, `stats_source`, `/proc/<pid>/status` `VmRSS` fallback, `active_node` fallback), dual `check_core_update()` (`semver_gt()`, core + `drostamani/Luci-app-Singbox` panel release), default `mode='tproxy'`, `apply_config_and_restart()` rollback on failed check/start, `delete_profile` cleanup of `<id>.raw`/stale `profile_raw.json`.
- **`upgrade_core` & `upgrade_panel`:** Shared `/tmp/sb_upgrade_state.json` + `/tmp/sb_upgrade.pid` lock (`kind`: `core`/`panel`) prevents concurrent upgrade conflicts. `upgrade_core` does GitHub SHA256 verify (`digest`, `checksums.txt`, `.sha256`), `NEW_BIN check -c /tmp/singbox/config.json`, overlay free check (`NEW_SZ_KB + 4096`), stop + atomic `mv -f /usr/bin/sing-box.new /usr/bin/sing-box`, restore `/tmp/sing-box.bak` if startup fails. `upgrade_panel` downloads `luci-app-singbox.tar.gz` + `SHA256SUMS` (proxy/direct fallback), verifies SHA256 + `tar -tzf`, checks free space, stops service with timeout, runs `SB_INAPP_UPGRADE=1 sh install.sh` (preserving `/etc/config/singbox`), writes `done` BEFORE detached `sleep 2` `rpcd`/`uhttpd` restart so the LuCI UI receives completion cleanly.
- **Parsers & Schema:** Handles Sing-box JSON (`adapt_full_profile`), Clash YAML, Base64, `vless`/`vmess`/`trojan`/`hysteria2`/`tuic`/`ss`. Strips `tls.fragment*` on QUIC (`hysteria2`/`tuic`), parses & normalizes Hysteria2 `up_mbps`/`down_mbps` across `hy2://`/`hysteria2://` (`upmbps`/`up_mbps`/`up`, `downmbps`/`down_mbps`/`down` + `bps`/`kbps`/`mbps`/`gbps`/`tbps`), Clash YAML (`up`/`down`), `adapt_full_profile`, and `gen.uc` (dropping `<= 0`), drops `server_ports`/`hop_interval` on single-port Hy2, converts `fakeip` -> Real-IP (`disable_fakeip=1`), preserves `tun.mtu` (`>=1280`, default `9000`), smart `tun.stack` (`system` `<=128MB`, `mixed` `>128MB`), `default_mark: 8228`, local `.srs` preference (`/tmp/singbox_rules` -> `/etc/singbox/rules`).
- **Rule Order Note (`v1.0.0`):** `gen.uc` puts `ip_is_private` + `224.0.0.0/4, 240.0.0.0/4` before `ip_version: 6` reject; `adapt_full_profile()` emits `ip_version: 6` reject right after `hijack-dns` before `filtered_rules`.

### C. LuCI UI (`common.js`, `singbox.css`, `view/singbox/*.js`)
- 7 tabs matching `menu.d`: `Overview` (hero power + stop confirm, SVG sparklines, `Tiny Core` / `No Clash API` / `Waiting API...` telemetry states), `Nodes` (`dataset.search`, `Auto`/`Direct`), `Profiles` (sub-tabs, raw editor, batch update), `Access Control` (`acl.js`: Passwall2-style per-device LAN/Wi-Fi/CIDR/MAC mode `Default`/`Smart`/`Global`/`Direct`/`Block`, node selector, protocol/port filter), `Tools` (speed test, egress v4/v6, Split-DNS, STUN NAT), `System` (`update.js`: core/DNS, Local Proxy SOCKS5/HTTP settings, core variant status, dual update), `Activity` (`logs.js`: conn filter/3s auto-refresh, log pause/copy).
- Dynamic light/dark theme detection, light-mode proto badge tokens, `:focus-visible`, roving `tabindex` sub-tabs, dock `z-index: 800` + `env(safe-area-inset-bottom)`.

### D. Installer, Build & CI (`install.sh`, `build_apk.sh`, `build-packages.yml`)
- **`install.sh`:** `--clean`, `--local`; non-destructive pre-flight (`fw4`/`nft`, `apk`/`opkg` auto-detect, `uclient-fetch -4` fallback, storage/RAM with `sing-box-tiny` fallback on tight flash `15MB..MIN_ERR_MB`, deps, single GitHub API meta, SHA256 verify for `sing-box` & remote `tar.gz`) before stopping/cleaning old install. Uses `run_with_timeout 15` around `/etc/init.d/singbox stop`, drops network-blocking `apk fix` on tarball reinstall, and uses safer `kill "$old_pid"` in `init.d/singbox`. Remote check & CI/build (`a592066`) parse optional `*` binary-mode prefix via `awk` (optional local `SHA256SUMS` uses `grep ' luci-app-singbox\.tar\.gz$'`).
- **`build_apk.sh` / CI:** Deterministic `tar.gz`, OpenWrt 25.12 SDK (`sha256sums`), SHA256-verified `.srs` from `drostamani/sing-box-iran-rules`, `validate.js` + `sh -n`, `/etc/config/singbox` preserved (`preinst`/`postinst`), publishes `*.apk`, `luci-app-singbox.tar.gz`, `SHA256SUMS` on `v*` tags.

## 4. Red Lines (Anti-Regressions)
- Never re-add `.ipk` packaging, `hysteria.uc`/`xray.uc`/`awg.uc`, `routing.js`/`dns.js`/`settings.js`/`subsform.js`, or `luci.sbclient.json`.
- Keep `prerouting` scoped to `lo` + LAN/guest zones, `99-singbox-offload.nft` on `ct state established,related`, no `wan->singbox`, and `fw4 check` before reload.
- Never enable `output`/dnsmasq hijack before TCP+UDP readiness; never skip `sing-box check`, SHA256 checks, space check, or rollback snapshots.
- Keep QUIC `tls.fragment*` stripped, VM `QUIC_GO_DISABLE_GSO=true`, single-port Hy2 free of `server_ports`/`hop_interval`, and `up_mbps`/`down_mbps <= 0` deleted.
- Keep all `luci.sbclient` methods in `acl.d` (probes in `write.ubus`), enforce pure `LF`, keep build/binary/temp files untracked.
- Never alter/force-push `v1.0.0`, rewrite Git history, or `git push` without explicit approval.

## 5. Verification
- `node .agents/skills/luci-singbox-test/scripts/validate.js`
- `sh -n install.sh build_apk.sh luci-app-singbox_1.0.6_all/install.sh luci-app-singbox_1.0.6_all/files/etc/init.d/singbox luci-app-singbox_1.0.6_all/files/etc/hotplug.d/iface/30-singbox luci-app-singbox_1.0.6_all/files/etc/uci-defaults/99_singbox luci-app-singbox_1.0.6_all/files/usr/share/singbox/firewall.include`
