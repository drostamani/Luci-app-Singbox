include $(TOPDIR)/rules.mk

PKG_NAME:=luci-app-singbox
PKG_VERSION:=1.0.0
PKG_RELEASE:=1

PKG_LICENSE:=MIT
PKG_MAINTAINER:=drostamani <366599478+drostamani@users.noreply.github.com>

include $(INCLUDE_DIR)/package.mk

define Package/luci-app-singbox
	SECTION:=luci
	CATEGORY:=LuCI
	SUBMENU:=3. Applications
	TITLE:=LuCI Support for Sing-box Universal Proxy Client
	PKGARCH:=all
	DEPENDS:=+luci-base +curl +ca-certificates +ucode +ucode-mod-fs +ucode-mod-uci +rpcd-mod-ucode +ip-full +nftables +kmod-nft-tproxy +kmod-nft-socket +kmod-tun
endef

define Package/luci-app-singbox/description
	Universal high-throughput Sing-box proxy client for OpenWrt (TPROXY/TUN, multi-profile, Clash API, fw4/nftables).
endef

define Package/luci-app-singbox/conffiles
/etc/config/singbox
endef

define Build/Compile
endef

define Package/luci-app-singbox/install
	$(INSTALL_DIR) $(1)
	$(CP) ./luci-app-singbox_1.0.0_all/files/. $(1)/
	chmod 755 $(1)/etc/init.d/singbox \
		$(1)/usr/bin/singbox-ctl \
		$(1)/usr/share/singbox/firewall.include \
		$(1)/etc/uci-defaults/99_singbox \
		$(1)/etc/hotplug.d/iface/30-singbox \
		$(1)/usr/share/rpcd/ucode/luci.sbclient
endef

define Package/luci-app-singbox/postinst
#!/bin/sh
[ -n "$${IPKG_INSTROOT}" ] || {
	chmod 755 /etc/init.d/singbox /usr/bin/singbox-ctl /usr/share/singbox/firewall.include /etc/uci-defaults/99_singbox /etc/hotplug.d/iface/30-singbox /usr/share/rpcd/ucode/luci.sbclient 2>/dev/null || true
	chmod 644 /etc/sysctl.d/99-singbox.conf 2>/dev/null || true
	rm -f /www/luci-static/resources/view/singbox/routing.js /www/luci-static/resources/view/singbox/dns.js /www/luci-static/resources/view/singbox/settings.js /www/luci-static/resources/singbox/subsform.js /usr/share/rpcd/acl.d/luci.sbclient.json /usr/share/ucode/singbox/hysteria.uc /usr/share/ucode/singbox/xray.uc /usr/share/ucode/singbox/awg.uc 2>/dev/null || true
	if [ -z "$$(uci -q get singbox.main.disable_fakeip)" ]; then
		uci -q set singbox.main.disable_fakeip='1' && uci commit singbox || true
		/etc/init.d/singbox stop >/dev/null 2>&1 || true
		rm -f /tmp/singbox_cache.db 2>/dev/null || true
	fi
	if [ -x /etc/uci-defaults/99_singbox ] && /etc/uci-defaults/99_singbox 2>/dev/null; then
		rm -f /etc/uci-defaults/99_singbox
	fi
	rm -rf /tmp/luci-indexcache* /tmp/luci-modulecache 2>/dev/null || true
	if command -v fw4 >/dev/null 2>&1; then
		FW4_CHK_RC=0
		FW4_CHK_OUT="$$(fw4 check 2>&1)" || FW4_CHK_RC=$$?
		[ -n "$${FW4_CHK_OUT}" ] && printf '%s\n' "$${FW4_CHK_OUT}"
		if [ "$${FW4_CHK_RC}" -ne 0 ] || printf '%s\n' "$${FW4_CHK_OUT}" | grep -qiE 'Section .*lan.*skipped|invalid value'; then
			echo "[WARN] fw4 check detected firewall errors or skipped LAN zone; skipping fw4 reload!" >&2
		else
			fw4 reload || /etc/init.d/firewall reload || true
		fi
	else
		/etc/init.d/firewall reload || true
	fi
	/etc/init.d/rpcd restart 2>/dev/null || true
	/etc/init.d/uhttpd restart 2>/dev/null || true
	[ "$$(uci -q get singbox.main.enabled 2>/dev/null)" = "1" ] && /etc/init.d/singbox restart >/dev/null 2>&1 || true
}
exit 0
endef

define Package/luci-app-singbox/prerm
#!/bin/sh
[ -n "$${IPKG_INSTROOT}" ] || {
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
endef

$(eval $(call BuildPackage,luci-app-singbox))
