#!/bin/sh
# Internal installation script for luci-app-singbox
set -e

DIR="$(cd "$(dirname "$0")" && pwd)"
echo "==> Installing luci-app-singbox files..."
IS_FRESH_INSTALL=1
restore_uci_on_err() {
	if [ -f /tmp/singbox.uci.bak ]; then
		cp /tmp/singbox.uci.bak /etc/config/singbox 2>/dev/null || true
		rm -f /tmp/singbox.uci.bak 2>/dev/null || true
	fi
}
trap restore_uci_on_err EXIT INT TERM
if [ -s /etc/config/singbox ] && uci -q show singbox >/dev/null 2>&1; then
	cp /etc/config/singbox /tmp/singbox.uci.bak
	IS_FRESH_INSTALL=0
elif [ -e /etc/config/singbox ]; then
	echo "[WARN] Removing corrupt or empty /etc/config/singbox..."
	rm -f /etc/config/singbox
fi
cp -r "$DIR/files/"* /
rm -f /www/luci-static/resources/view/singbox/routing.js /www/luci-static/resources/view/singbox/dns.js /www/luci-static/resources/view/singbox/settings.js /www/luci-static/resources/singbox/subsform.js /usr/share/rpcd/acl.d/luci.sbclient.json /usr/share/ucode/singbox/hysteria.uc /usr/share/ucode/singbox/xray.uc /usr/share/ucode/singbox/awg.uc 2>/dev/null || true
if [ -f /tmp/singbox.uci.bak ]; then
	cp /tmp/singbox.uci.bak /etc/config/singbox
	rm -f /tmp/singbox.uci.bak
elif [ "$IS_FRESH_INSTALL" -eq 1 ]; then
	MEM_KB="$(awk '/MemTotal/{print $2}' /proc/meminfo 2>/dev/null || echo 0)"
	if [ "${MEM_KB:-0}" -gt 0 ] && [ "${MEM_KB:-0}" -le 524288 ]; then
		uci -q set singbox.main.log_enabled='0' && uci commit singbox || true
	fi
fi
trap - EXIT INT TERM

chmod 755 /etc/init.d/singbox /usr/bin/singbox-ctl /usr/share/singbox/firewall.include /etc/uci-defaults/99_singbox /etc/hotplug.d/iface/30-singbox /usr/share/rpcd/ucode/luci.sbclient
chmod 644 /etc/sysctl.d/99-singbox.conf 2>/dev/null || true
rm -f /cache.db 2>/dev/null || true

echo "==> Running post-install provision..."
if /etc/uci-defaults/99_singbox; then
	rm -f /etc/uci-defaults/99_singbox
fi || true

echo "==> Applying kernel UDP/TCP tuning (BBR + FQ)..."
modprobe tcp_bbr 2>/dev/null || true
modprobe sch_fq 2>/dev/null || true
sysctl -p /etc/sysctl.d/99-singbox.conf >/dev/null 2>&1 || true

echo "==> Flushing LuCI cache & reloading services..."
rm -rf /tmp/luci-indexcache* /tmp/luci-modulecache 2>/dev/null || true
if command -v fw4 >/dev/null 2>&1; then
	FW4_CHK_RC=0
	FW4_CHK_OUT="$(fw4 check 2>&1)" || FW4_CHK_RC=$?
	[ -n "$FW4_CHK_OUT" ] && printf '%s\n' "$FW4_CHK_OUT"
	if [ "$FW4_CHK_RC" -ne 0 ] || printf '%s\n' "$FW4_CHK_OUT" | grep -qiE 'Section .*lan.*skipped|invalid value'; then
		echo "[WARN] fw4 check detected firewall errors or skipped LAN zone; skipping fw4 reload! Inspect /etc/config/firewall." >&2
	else
		fw4 reload || /etc/init.d/firewall reload || true
	fi
else
	/etc/init.d/firewall reload || true
fi
if [ "${SB_INAPP_UPGRADE:-0}" != "1" ]; then
	/etc/init.d/rpcd restart || /etc/init.d/rpcd reload || true
	/etc/init.d/uhttpd restart || true
else
	echo "==> In-app upgrade: deferring rpcd/uhttpd reload until completion status is reported."
fi
if [ -z "$(uci -q get singbox.main.disable_fakeip)" ]; then
	uci -q set singbox.main.disable_fakeip='1' && uci commit singbox || true
	/etc/init.d/singbox stop >/dev/null 2>&1 || true
	rm -f /tmp/singbox_cache.db 2>/dev/null || true
fi
[ "$(uci -q get singbox.main.enabled)" = "1" ] && /etc/init.d/singbox restart >/dev/null 2>&1 || true

echo "==> luci-app-singbox installed successfully!"
