#!/usr/bin/env node
'use strict';

const fs = require('fs');
const path = require('path');
const { execSync } = require('child_process');

const repo = __dirname;
const ver = fs.readFileSync(path.join(repo, 'VERSION'), 'utf8').trim() || '1.1.0';
const distDir = path.join(repo, 'luci-app-singbox_1.1.0_all');
const filesDir = path.join(distDir, 'files');

function calcDirSize(dir) {
	let total = 0;
	for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
		const full = path.join(dir, entry.name);
		if (entry.isDirectory()) total += calcDirSize(full);
		else total += fs.statSync(full).size;
	}
	return total;
}

const installedSize = calcDirSize(filesDir);
const tmpDir = path.join(repo, '.pkg_build_tmp');
if (fs.existsSync(tmpDir)) fs.rmSync(tmpDir, { recursive: true, force: true });
fs.mkdirSync(tmpDir, { recursive: true });

const controlDir = path.join(tmpDir, 'control');
fs.mkdirSync(controlDir);

const controlContent = `Package: luci-app-singbox
Version: ${ver}-1
Depends: curl, ca-bundle, ucode, ucode-mod-fs, ucode-mod-uci, rpcd-mod-ucode, ip-full, nftables, kmod-nft-tproxy, kmod-nft-socket, kmod-tun
Section: luci
Architecture: all
Maintainer: drostamani <366599478+drostamani@users.noreply.github.com>
Installed-Size: ${installedSize}
Description: LuCI Support for Sing-box Universal Proxy Client
`;

fs.writeFileSync(path.join(controlDir, 'control'), controlContent.replace(/\r\n/g, '\n'), 'utf8');

const postinstContent = `#!/bin/sh
[ -n "$IPKG_INSTROOT" ] || {
	chmod 755 /etc/init.d/singbox /usr/bin/singbox-ctl /usr/share/singbox/firewall.include /etc/uci-defaults/99_singbox /etc/hotplug.d/iface/30-singbox /usr/share/rpcd/ucode/luci.sbclient 2>/dev/null || true
	chmod 644 /etc/sysctl.d/99-singbox.conf 2>/dev/null || true
	rm -f /www/luci-static/resources/view/singbox/routing.js /www/luci-static/resources/view/singbox/dns.js /www/luci-static/resources/view/singbox/settings.js /www/luci-static/resources/singbox/subsform.js /usr/share/rpcd/acl.d/luci.sbclient.json /usr/share/ucode/singbox/hysteria.uc /usr/share/ucode/singbox/xray.uc /usr/share/ucode/singbox/awg.uc 2>/dev/null || true
	if [ -z "$(uci -q get singbox.main.disable_fakeip)" ]; then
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
}
exit 0
`;
fs.writeFileSync(path.join(controlDir, 'postinst'), postinstContent.replace(/\r\n/g, '\n'), { mode: 0o755 });

const prermContent = `#!/bin/sh
[ -n "$IPKG_INSTROOT" ] || {
	/etc/init.d/singbox stop >/dev/null 2>&1 || true
	/etc/init.d/singbox disable >/dev/null 2>&1 || true
	rm -f /usr/share/nftables.d/chain-pre/input/99-singbox-tproxy.nft 2>/dev/null || true
	rm -f /usr/share/nftables.d/chain-pre/forward/99-singbox-offload.nft 2>/dev/null || true
	uci -q delete firewall.singbox_inc 2>/dev/null || true
	uci commit firewall 2>/dev/null || true
	if [ -f /etc/crontabs/root ]; then
		grep -v 'singbox-ctl sub-update' /etc/crontabs/root > /tmp/sb_cron.tmp 2>/dev/null || true
		mv /tmp/sb_cron.tmp /etc/crontabs/root 2>/dev/null || true
	fi
	rm -rf /tmp/singbox /tmp/singbox_cache.db /tmp/luci-indexcache* /tmp/luci-modulecache 2>/dev/null || true
	fw4 reload >/dev/null 2>&1 || /etc/init.d/firewall reload >/dev/null 2>&1 || true
}
exit 0
`;
fs.writeFileSync(path.join(controlDir, 'prerm'), prermContent.replace(/\r\n/g, '\n'), { mode: 0o755 });
fs.writeFileSync(path.join(controlDir, 'conffiles'), '/etc/config/singbox\n', 'utf8');
fs.writeFileSync(path.join(tmpDir, 'debian-binary'), '2.0\n', 'utf8');

execSync('tar -czf "' + path.join(tmpDir, 'control.tar.gz') + '" -C "' + controlDir + '" .');
execSync('tar -czf "' + path.join(tmpDir, 'data.tar.gz') + '" -C "' + filesDir + '" .');

const ipkPath = path.join(repo, `luci-app-singbox_${ver}-1_all.ipk`);
execSync('tar -czf "' + ipkPath + '" -C "' + tmpDir + '" ./debian-binary ./control.tar.gz ./data.tar.gz');
console.log('Generated IPK:', ipkPath, fs.statSync(ipkPath).size, 'bytes');

const tarPath = path.join(repo, 'luci-app-singbox.tar.gz');
execSync('tar -czf "' + tarPath + '" -C "' + repo + '" luci-app-singbox_1.1.0_all');
console.log('Generated TAR.GZ:', tarPath, fs.statSync(tarPath).size, 'bytes');

// Optional native APK v3 packaging when apk-tools v3 (apk mkpkg) is installed
try {
	execSync('apk mkpkg --help', { stdio: 'ignore' });
	const apkPath = path.join(repo, `luci-app-singbox-${ver}-r1.apk`);
	const postPath = path.join(controlDir, 'postinst');
	const preDelPath = path.join(controlDir, 'prerm');
	const apkDeps = 'curl ca-certificates ucode ucode-mod-fs ucode-mod-uci rpcd-mod-ucode ip-full nftables kmod-nft-tproxy kmod-nft-socket kmod-tun';
	execSync(`apk mkpkg --info "name:luci-app-singbox" --info "version:${ver}-r1" --info "description:LuCI Support for Sing-box Universal Proxy Client" --info "arch:noarch" --info "license:MIT" --info "depends:${apkDeps}" --script "post-install:${postPath}" --script "pre-deinstall:${preDelPath}" --files "${filesDir}" --output "${apkPath}"`);
	console.log('Generated APK:', apkPath, fs.statSync(apkPath).size, 'bytes');
} catch (e) {
	console.log('Skipping local .apk build (apk mkpkg v3 not found locally; use OpenWrt 25.12 SDK / CI workflow).');
}

fs.rmSync(tmpDir, { recursive: true, force: true });
