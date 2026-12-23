#!/bin/sh
set -eu

REPO_DIR="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
VER="$(tr -d '\r\n ' < "${REPO_DIR}/VERSION")"
[ -n "$VER" ] || VER="1.0.0"

TMP_DIR="/tmp/sb_apk_build_$$"
rm -rf "$TMP_DIR"
mkdir -p "$TMP_DIR/files" "$TMP_DIR/scripts"

cp -a "${REPO_DIR}/luci-app-singbox_${VER}_all/files/." "$TMP_DIR/files/"

# Ensure SRS rule-sets are present in staging (download & verify if missing on clean clone)
RULES_DIR="$TMP_DIR/files/etc/singbox/rules"
RULES_BASE="https://github.com/drostamani/sing-box-iran-rules/releases/latest/download"
NEED_SRS=0
for _rf in ads-merged-domains.srs ads-merged-ips.srs iran-all-domains.srs iran-all-ips.srs; do
	[ -s "${RULES_DIR}/${_rf}" ] || NEED_SRS=1
done
if [ "$NEED_SRS" -eq 1 ]; then
	echo "==> Missing local SRS rule-sets; fetching & verifying from sing-box-iran-rules..."
	mkdir -p "$RULES_DIR" "$TMP_DIR/srs_dl"
	curl -fsSL -o "$TMP_DIR/srs_dl/SHA256SUMS" "${RULES_BASE}/SHA256SUMS"
	for _rf in ads-merged-domains.srs ads-merged-ips.srs iran-all-domains.srs iran-all-ips.srs; do
		if [ ! -s "${RULES_DIR}/${_rf}" ]; then
			curl -fsSL -o "$TMP_DIR/srs_dl/${_rf}" "${RULES_BASE}/${_rf}"
			EXP="$(awk -v fn="$_rf" '$2==fn || $2=="*"fn {print tolower($1); exit}' "$TMP_DIR/srs_dl/SHA256SUMS")"
			[ -n "$EXP" ] || { echo "[ERROR] Checksum not found for ${_rf}" >&2; exit 1; }
			echo "${EXP}  $TMP_DIR/srs_dl/${_rf}" | sha256sum -c -
			mv -f "$TMP_DIR/srs_dl/${_rf}" "${RULES_DIR}/${_rf}"
		fi
	done
fi

find "$TMP_DIR/files" -type d -exec chmod 755 {} +
find "$TMP_DIR/files" -type f -exec chmod 644 {} +
chmod 755 \
	"$TMP_DIR/files/etc/init.d/singbox" \
	"$TMP_DIR/files/etc/hotplug.d/iface/30-singbox" \
	"$TMP_DIR/files/etc/uci-defaults/99_singbox" \
	"$TMP_DIR/files/usr/bin/singbox-ctl" \
	"$TMP_DIR/files/usr/share/singbox/firewall.include" \
	"$TMP_DIR/files/usr/share/rpcd/ucode/luci.sbclient"

# Rebuild luci-app-singbox.tar.gz with normalized permissions
STAGE_TAR="$TMP_DIR/tar_stage/luci-app-singbox_${VER}_all"
mkdir -p "$STAGE_TAR"
cp -a "${REPO_DIR}/luci-app-singbox_${VER}_all/install.sh" "${REPO_DIR}/luci-app-singbox_${VER}_all/VERSION" "$STAGE_TAR/"
cp -a "$TMP_DIR/files" "$STAGE_TAR/"
chmod 755 "$STAGE_TAR/install.sh"
tar --sort=name --owner=0 --group=0 --numeric-owner -czf "${REPO_DIR}/luci-app-singbox.tar.gz" -C "$TMP_DIR/tar_stage" "luci-app-singbox_${VER}_all" 2>/dev/null || \
	tar -czf "${REPO_DIR}/luci-app-singbox.tar.gz" -C "$TMP_DIR/tar_stage" "luci-app-singbox_${VER}_all"
echo "Generated TAR.GZ: ${REPO_DIR}/luci-app-singbox.tar.gz ($(wc -c < "${REPO_DIR}/luci-app-singbox.tar.gz") bytes)"

APK_BIN=""
for cand in "$(command -v apk 2>/dev/null || true)" "/root/fw_build_v133/ib_gale/staging_dir/host/bin/apk"; do
	if [ -n "$cand" ] && [ -x "$cand" ] && "$cand" --version >/dev/null 2>&1; then
		APK_BIN="$cand"
		break
	fi
done

if [ -z "$APK_BIN" ]; then
	echo "[WARN] apk-tools v3 (apk mkpkg) not found; skipping local .apk build." >&2
	rm -rf "$TMP_DIR"
	exit 0
fi

cat << 'EOF' > "$TMP_DIR/scripts/preinst"
#!/bin/sh
[ -n "$IPKG_INSTROOT" ] || {
	if [ -s /etc/config/singbox ] && uci -q show singbox >/dev/null 2>&1; then
		cp /etc/config/singbox /tmp/singbox.apk.uci.bak 2>/dev/null || true
	fi
}
exit 0
EOF

cat << 'EOF' > "$TMP_DIR/scripts/postinst"
#!/bin/sh
[ -n "$IPKG_INSTROOT" ] || {
	if [ -f /tmp/singbox.apk.uci.bak ]; then
		cp /tmp/singbox.apk.uci.bak /etc/config/singbox 2>/dev/null || true
		rm -f /tmp/singbox.apk.uci.bak 2>/dev/null || true
	fi
	chmod 755 /etc/init.d/singbox /usr/bin/singbox-ctl /usr/share/singbox/firewall.include /etc/uci-defaults/99_singbox /etc/hotplug.d/iface/30-singbox /usr/share/rpcd/ucode/luci.sbclient 2>/dev/null || true
	chmod 644 /etc/sysctl.d/99-singbox.conf 2>/dev/null || true
	rm -f /www/luci-static/resources/view/singbox/routing.js /www/luci-static/resources/view/singbox/dns.js /www/luci-static/resources/view/singbox/settings.js /www/luci-static/resources/singbox/subsform.js /usr/share/rpcd/acl.d/luci.sbclient.json /usr/share/ucode/singbox/hysteria.uc /usr/share/ucode/singbox/xray.uc /usr/share/ucode/singbox/awg.uc 2>/dev/null || true
	if [ -z "$(uci -q get singbox.main.disable_fakeip)" ]; then
		uci -q set singbox.main.disable_fakeip='1' && uci commit singbox || true
		rm -f /tmp/singbox_cache.db 2>/dev/null || true
	fi
	if [ -x /etc/uci-defaults/99_singbox ] && /etc/uci-defaults/99_singbox 2>/dev/null; then
		rm -f /etc/uci-defaults/99_singbox
	fi
	rm -rf /tmp/luci-indexcache* /tmp/luci-modulecache 2>/dev/null || true
	if command -v fw4 >/dev/null 2>&1; then
		FW4_CHK_RC=0
		FW4_CHK_OUT="$(fw4 check 2>&1)" || FW4_CHK_RC=$?
		[ -n "$FW4_CHK_OUT" ] && printf '%s\n' "$FW4_CHK_OUT"
		if [ "$FW4_CHK_RC" -ne 0 ] || printf '%s\n' "$FW4_CHK_OUT" | grep -qiE 'Section .*lan.*skipped|invalid value'; then
			echo "[WARN] fw4 check detected firewall errors or skipped LAN zone; skipping fw4 reload!" >&2
		else
			fw4 reload || /etc/init.d/firewall reload || true
		fi
	else
		/etc/init.d/firewall reload || true
	fi
	/etc/init.d/rpcd restart 2>/dev/null || true
	/etc/init.d/uhttpd restart 2>/dev/null || true
	[ "$(uci -q get singbox.main.enabled 2>/dev/null)" = "1" ] && /etc/init.d/singbox restart >/dev/null 2>&1 || true
}
exit 0
EOF

cat << 'EOF' > "$TMP_DIR/scripts/prerm"
#!/bin/sh
[ -n "$IPKG_INSTROOT" ] || {
	/etc/init.d/singbox stop >/dev/null 2>&1 || true
	/etc/init.d/singbox disable >/dev/null 2>&1 || true
	rm -f /usr/share/nftables.d/chain-pre/input/99-singbox-tproxy.nft 2>/dev/null || true
	rm -f /usr/share/nftables.d/chain-pre/forward/99-singbox-offload.nft 2>/dev/null || true
	uci -q delete firewall.singbox_inc 2>/dev/null || true
	uci -q delete firewall.singbox_fwd_lan 2>/dev/null || true
	uci -q delete firewall.singbox_fwd_lan_in 2>/dev/null || true
	uci -q delete firewall.singbox_fwd_wan 2>/dev/null || true
	uci -q delete firewall.singbox_fwd_wan_in 2>/dev/null || true
	uci -q delete firewall.singbox 2>/dev/null || true
	uci commit firewall 2>/dev/null || true
	if [ -f /etc/crontabs/root ]; then
		grep -v 'singbox-ctl sub-update' /etc/crontabs/root > /tmp/sb_cron_rm.tmp 2>/dev/null || true
		mv -f /tmp/sb_cron_rm.tmp /etc/crontabs/root 2>/dev/null || true
		/etc/init.d/cron reload >/dev/null 2>&1 || true
	fi
	rm -rf /tmp/singbox /tmp/singbox_cache.db /tmp/luci-indexcache* /tmp/luci-modulecache 2>/dev/null || true
	fw4 reload >/dev/null 2>&1 || /etc/init.d/firewall reload >/dev/null 2>&1 || true
}
exit 0
EOF
chmod 755 "$TMP_DIR/scripts/preinst" "$TMP_DIR/scripts/postinst" "$TMP_DIR/scripts/prerm"

APK_OUT="${REPO_DIR}/luci-app-singbox-${VER}-r1.apk"
"$APK_BIN" mkpkg \
	--info "name:luci-app-singbox" \
	--info "version:${VER}-r1" \
	--info "description:LuCI Support for Sing-box Universal Proxy Client" \
	--info "arch:noarch" \
	--info "license:MIT" \
	--info "depends:luci-base curl ca-certificates ucode ucode-mod-fs ucode-mod-uci rpcd-mod-ucode ip-full nftables kmod-nft-tproxy kmod-nft-socket kmod-tun" \
	--script "pre-install:${TMP_DIR}/scripts/preinst" \
	--script "post-install:${TMP_DIR}/scripts/postinst" \
	--script "pre-deinstall:${TMP_DIR}/scripts/prerm" \
	--files "$TMP_DIR/files" \
	--output "$APK_OUT"

echo "Generated APK: $APK_OUT ($(wc -c < "$APK_OUT") bytes)"
rm -rf "$TMP_DIR"
