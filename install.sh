#!/bin/sh
# Universal High-Speed Installer for luci-app-singbox on OpenWrt (21.02 - 25.12+)
# Supports: apk (25.12+) & opkg (21.02-24.10) | Offline local archive & GitHub online install
# Architectures: x86_64, aarch64/arm64, armv7, armv6, mips, mipsel, mips64, riscv64, i386
set -e

APP_VER="1.1.0"
SB_VER="1.14.8"
SCRIPT_DIR="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"

echo "=========================================================="
echo "   LuCI-app-Singbox v${APP_VER} Universal Installer"
echo "   High-Throughput TPROXY/TUN + Kernel Tuning + Sing-box ${SB_VER}"
echo "=========================================================="

# 0. Pre-flight system telemetry & compatibility checks
if ! command -v fw4 >/dev/null 2>&1 && ! command -v nft >/dev/null 2>&1; then
	echo "[ERROR] fw4/nftables not found. OpenWrt 22.03+ (firewall4) is required; OpenWrt 21.02 and older (fw3/iptables) are not supported." >&2
	exit 1
fi
RAW_ARCH="$(uname -m)"
FREE_KB="$(df -Pk /overlay 2>/dev/null | awk 'NR==2{print $4}')"
[ -z "$FREE_KB" ] && FREE_KB="$(df -Pk / 2>/dev/null | awk 'NR==2{print $4}')"
FREE_MB=$(( ${FREE_KB:-0} / 1024 ))
OVL_FS="$(awk '$2=="/overlay"{print $3; exit}' /proc/mounts 2>/dev/null || true)"
[ -z "$OVL_FS" ] && OVL_FS="$(df -PTk /overlay 2>/dev/null | awk 'NR==2{print $2}' || true)"
RAM_MB="$(awk '/MemTotal/{printf "%d", $2/1024}' /proc/meminfo 2>/dev/null || echo 0)"
echo "==> Hardware: Arch=${RAW_ARCH}, RAM=${RAM_MB}MB, FreeStorage=${FREE_MB}MB (${OVL_FS:-unknown})"

HAS_CORE=0
if [ -f /usr/bin/sing-box ] || command -v sing-box >/dev/null 2>&1; then
	HAS_CORE=1
fi
if [ "$HAS_CORE" -eq 0 ]; then
	case "$OVL_FS" in
		ubifs|jffs2)
			MIN_ERR_MB=45
			MIN_WARN_MB=60
			;;
		*)
			MIN_ERR_MB=85
			MIN_WARN_MB=105
			;;
	esac
	if [ "$FREE_MB" -gt 0 ] && [ "$FREE_MB" -lt "$MIN_ERR_MB" ]; then
		echo "[ERROR] Insufficient storage (${FREE_MB}MB free on ${OVL_FS:-overlay}). Uninstalled Sing-box core + SRS rules + dependencies require at least ${MIN_ERR_MB}MB free here (or ~90-100MB uncompressed). Aborting." >&2
		exit 1
	elif [ "$FREE_MB" -gt 0 ] && [ "$FREE_MB" -lt "$MIN_WARN_MB" ]; then
		echo "[WARN] Tight storage (${FREE_MB}MB free on ${OVL_FS:-overlay}). ~${MIN_WARN_MB}MB is recommended when installing Sing-box core + SRS rules."
	fi
else
	if [ "$FREE_MB" -gt 0 ] && [ "$FREE_MB" -lt 15 ]; then
		echo "[ERROR] Insufficient storage (${FREE_MB}MB free). At least 15MB is required for LuCI app upgrade. Aborting." >&2
		exit 1
	elif [ "$FREE_MB" -gt 0 ] && [ "$FREE_MB" -lt 30 ]; then
		echo "[WARN] Low storage (${FREE_MB}MB free). At least 30MB is recommended."
	fi
fi

# 1. Install kernel modules & runtime dependencies (opkg or apk)
with_ipv4_fetch() {
	local wrap_dir="/tmp/sb_v4bin_$$"
	local rc=0
	mkdir -p "$wrap_dir"
	if [ -x /bin/uclient-fetch ]; then
		cat << 'EOF' > "${wrap_dir}/wget"
#!/bin/sh
exec /bin/uclient-fetch -4 "$@"
EOF
		chmod 755 "${wrap_dir}/wget"
		PATH="${wrap_dir}:$PATH" "$@" || rc=$?
	else
		"$@" || rc=$?
	fi
	rm -rf "$wrap_dir"
	return "$rc"
}

if command -v apk >/dev/null 2>&1; then
	echo "==> Detected apk package manager (OpenWrt 25.12+)"
	CRIT_APK="curl ca-certificates ip-full nftables kmod-nft-tproxy kmod-nft-socket kmod-tun ucode ucode-mod-fs ucode-mod-uci rpcd-mod-ucode"
	OPT_APK="kmod-tcp-bbr kmod-sched tc-tiny conntrack"
	if ! apk info -e $CRIT_APK $OPT_APK >/dev/null 2>&1; then
		if ! (apk update && apk add $CRIT_APK); then
			echo "[WARN] apk install failed (possible broken IPv6 uplink); retrying with IPv4-only fetch..."
			with_ipv4_fetch sh -c "apk update && apk add $CRIT_APK" || true
		fi
		if ! (apk add $OPT_APK 2>/dev/null); then
			with_ipv4_fetch apk add $OPT_APK 2>/dev/null || true
		fi
	else
		echo "==> Required runtime packages & kernel modules already installed."
	fi
	MISSING_CRIT=""
	for pkg in curl ip-full nftables kmod-nft-tproxy kmod-nft-socket kmod-tun ucode ucode-mod-fs ucode-mod-uci rpcd-mod-ucode; do
		if ! apk info -e "$pkg" >/dev/null 2>&1; then
			MISSING_CRIT="${MISSING_CRIT} ${pkg}"
		fi
	done
	if [ -n "$MISSING_CRIT" ]; then
		echo "[ERROR] Critical packages failed to install:${MISSING_CRIT}" >&2
		echo "[ERROR] Aborting to prevent broken TPROXY/TUN/DNS networking. Verify internet/DNS/feeds and retry." >&2
		exit 1
	fi
elif command -v opkg >/dev/null 2>&1; then
	echo "==> Detected opkg package manager (OpenWrt 21.02 - 24.10)"
	CRIT_OPKG="curl ca-bundle ip-full nftables kmod-nft-tproxy kmod-nft-socket kmod-tun ucode ucode-mod-fs ucode-mod-uci rpcd-mod-ucode"
	OPT_OPKG="kmod-tcp-bbr kmod-sched tc conntrack"
	MISSING_OPKG=0
	for pkg in $CRIT_OPKG; do
		opkg status "$pkg" 2>/dev/null | grep -q "Status:.*installed" || { MISSING_OPKG=1; break; }
	done
	if [ "$MISSING_OPKG" -eq 1 ]; then
		if ! (opkg update && opkg install $CRIT_OPKG); then
			echo "[WARN] opkg install failed (possible broken IPv6 uplink); retrying with IPv4-only fetch..."
			with_ipv4_fetch sh -c "opkg update && opkg install $CRIT_OPKG" || true
		fi
		if ! (opkg install $OPT_OPKG 2>/dev/null); then
			with_ipv4_fetch opkg install $OPT_OPKG 2>/dev/null || true
		fi
	else
		opkg install $OPT_OPKG 2>/dev/null || with_ipv4_fetch opkg install $OPT_OPKG 2>/dev/null || true
		echo "==> Required runtime packages & kernel modules already installed."
	fi
	MISSING_CRIT=""
	for pkg in curl ip-full nftables kmod-nft-tproxy kmod-nft-socket kmod-tun ucode ucode-mod-fs ucode-mod-uci rpcd-mod-ucode; do
		opkg status "$pkg" 2>/dev/null | grep -q "Status:.*installed" || MISSING_CRIT="${MISSING_CRIT} ${pkg}"
	done
	if [ -n "$MISSING_CRIT" ]; then
		echo "[ERROR] Critical packages failed to install:${MISSING_CRIT}" >&2
		echo "[ERROR] Aborting to prevent broken TPROXY/TUN/DNS networking. Verify internet/DNS/feeds and retry." >&2
		exit 1
	fi
else
	echo "[WARN] Neither apk nor opkg found; continuing with existing system packages."
fi

# 2. Determine Sing-box binary architecture (-musl preferred for OpenWrt)
SB_ARCH=""
case "$RAW_ARCH" in
	x86_64|amd64) SB_ARCH="linux-amd64-musl" ;;
	i386|i686) SB_ARCH="linux-386-musl" ;;
	aarch64|arm64) SB_ARCH="linux-arm64-musl" ;;
	armv7*|armhf) SB_ARCH="linux-armv7-musl" ;;
	armv6*) SB_ARCH="linux-armv6" ;;
	armv5*) SB_ARCH="linux-armv5" ;;
	mips64el|mips64le) SB_ARCH="linux-mips64le-softfloat" ;;
	mips64*) SB_ARCH="linux-mips64-softfloat" ;;
	mipsel|mipsle) SB_ARCH="linux-mipsle-softfloat-musl" ;;
	mips)
		# OpenWrt busybox/kernel sometimes reports 'mips' for little-endian boards; detect ELF endianness
		if printf 'I' | od -to2 2>/dev/null | head -n1 | grep -q '000111'; then
			SB_ARCH="linux-mipsle-softfloat-musl"
		else
			SB_ARCH="linux-mips-softfloat"
		fi
		;;
	riscv64) SB_ARCH="linux-riscv64-musl" ;;
	*) SB_ARCH="" ;;
esac

# 3. Resolve latest Sing-box version and check existing installation
LATEST_SB_VER="$( (curl -fsSL --max-time 15 -H 'User-Agent: singbox-installer' "https://api.github.com/repos/SagerNet/sing-box/releases/latest" || curl -fsSL -4 --max-time 15 -H 'User-Agent: singbox-installer' "https://api.github.com/repos/SagerNet/sing-box/releases/latest") 2>/dev/null | jsonfilter -e '@.tag_name' 2>/dev/null | sed 's/^v//' )"
[ -n "$LATEST_SB_VER" ] && SB_VER="$LATEST_SB_VER"
SB_NUM="$(echo "$SB_VER" | awk -F. '{printf "%d%02d%02d", $1, $2, $3}')"

NEED_CORE=0
if ! command -v sing-box >/dev/null 2>&1 && [ ! -f /usr/bin/sing-box ]; then
	NEED_CORE=1
else
	CUR_VER="$(/usr/bin/sing-box version 2>/dev/null | awk 'NR==1{print $3}')"
	CUR_NUM="$(echo "$CUR_VER" | awk -F. '{printf "%d%02d%02d", $1, $2, $3}')"
	if [ -z "$CUR_NUM" ] || [ "$CUR_NUM" -lt "${SB_NUM:-11408}" ]; then
		echo "==> Existing Sing-box (${CUR_VER:-unknown}) is older than v${SB_VER}; upgrading..."
		NEED_CORE=1
	else
		echo "==> Found up-to-date Sing-box v${CUR_VER} at /usr/bin/sing-box"
	fi
fi

if [ "$NEED_CORE" -eq 1 ]; then
	if [ -z "$SB_ARCH" ]; then
		echo "[WARN] Unsupported CPU arch '$RAW_ARCH' for automatic core download. Try feed install."
		(apk add sing-box || opkg install sing-box) 2>/dev/null || true
	else
		echo "==> Downloading Sing-box v${SB_VER} (${SB_ARCH})..."
		CORE_TAR="/tmp/sing-box-core.tar.gz"
		ASSET_NAME="sing-box-${SB_VER}-${SB_ARCH}.tar.gz"
		CORE_URL="https://github.com/SagerNet/sing-box/releases/download/v${SB_VER}/${ASSET_NAME}"
		REL_API="https://api.github.com/repos/SagerNet/sing-box/releases/tags/v${SB_VER}"
		rm -f "$CORE_TAR"
		EXPECTED_SHA256="$( (curl -fsSL --max-time 20 -H 'User-Agent: singbox-installer' "$REL_API" || curl -fsSL -4 --max-time 20 -H 'User-Agent: singbox-installer' "$REL_API") 2>/dev/null | jsonfilter -e "@.assets[@.name=\"${ASSET_NAME}\"].digest" 2>/dev/null | sed 's/^sha256://' | tr 'A-F' 'a-f' )"
		if [ -z "$EXPECTED_SHA256" ] && [ "$SB_VER" = "1.14.8" ]; then
			case "$SB_ARCH" in
				linux-amd64-musl) EXPECTED_SHA256="b7d7d02a8a91e0173988acf345454e982feedb9d97a17e92eca787f17207dbee" ;;
				linux-arm64-musl) EXPECTED_SHA256="c46e33b267e1614f616880dd2d6c602a1f5d6f88654a3ef25ae4ee69ad9ec19e" ;;
				linux-armv7-musl) EXPECTED_SHA256="89431d80c57e69b20a7b010c79432850b39da4b09a44f0056250996706ce5041" ;;
				linux-mipsle-softfloat-musl) EXPECTED_SHA256="9acbcb1b2d5078860be249104c6b0534ec3cb7e8bd0302c992ea26f84ea2363e" ;;
				linux-mips-softfloat) EXPECTED_SHA256="48180e6da3ae1943dc9eacd45d9c6a76e62f89f5d4c8f307be7d8731b8483484" ;;
			esac
		fi
		(curl -fsSL --max-time 120 -o "$CORE_TAR" "$CORE_URL" || curl -fsSL -4 --max-time 120 -o "$CORE_TAR" "$CORE_URL" || wget -O "$CORE_TAR" "$CORE_URL") || true
		if [ -s "$CORE_TAR" ]; then
			ACTUAL_SHA256="$(sha256sum "$CORE_TAR" 2>/dev/null | awk '{print tolower($1)}')"
			if [ -z "$EXPECTED_SHA256" ] || [ -z "$ACTUAL_SHA256" ] || [ "$ACTUAL_SHA256" != "$EXPECTED_SHA256" ]; then
				echo "[ERROR] Sing-box SHA256 verification failed (expected=${EXPECTED_SHA256:-none}, actual=${ACTUAL_SHA256:-none}). Aborting core replacement." >&2
				rm -f "$CORE_TAR"
				exit 1
			fi
			rm -rf /tmp/sb_core_extract && mkdir -p /tmp/sb_core_extract
			tar -xzf "$CORE_TAR" -C /tmp/sb_core_extract
			BIN_PATH="$(find /tmp/sb_core_extract -name sing-box -type f | head -n 1)"
			if [ -n "$BIN_PATH" ]; then
				cp "$BIN_PATH" /usr/bin/sing-box
				chmod +x /usr/bin/sing-box
				echo "==> Installed Sing-box v${SB_VER} to /usr/bin/sing-box (SHA256 verified)"
			fi
			rm -rf "$CORE_TAR" /tmp/sb_core_extract
		else
			echo "[WARN] GitHub download failed; falling back to OpenWrt feed sing-box..."
			(apk add sing-box || opkg install sing-box) 2>/dev/null || true
		fi
	fi
fi

# 4. Install luci-app-singbox from local archive first, or fetch from GitHub
TMP_DIR="/tmp/singbox_install_$$"
mkdir -p "$TMP_DIR"

LOCAL_TAR=""
for cand in "${SCRIPT_DIR}/luci-app-singbox.tar.gz" "/tmp/luci-app-singbox.tar.gz" "./luci-app-singbox.tar.gz"; do
	if [ -f "$cand" ]; then
		LOCAL_TAR="$cand"
		break
	fi
done

if [ -n "$LOCAL_TAR" ]; then
	echo "==> Installing from local archive: $LOCAL_TAR"
	cp "$LOCAL_TAR" "$TMP_DIR/luci-app-singbox.tar.gz"
else
	TAR_URL="https://raw.githubusercontent.com/drostamani/Luci-app-Singbox/main/luci-app-singbox.tar.gz"
	echo "==> Fetching luci-app-singbox package from GitHub..."
	curl -fsSL --max-time 60 -o "$TMP_DIR/luci-app-singbox.tar.gz" "$TAR_URL" || curl -fsSL -4 --max-time 60 -o "$TMP_DIR/luci-app-singbox.tar.gz" "$TAR_URL" || wget -O "$TMP_DIR/luci-app-singbox.tar.gz" "$TAR_URL"
fi

cd "$TMP_DIR"
tar -xzf luci-app-singbox.tar.gz
cd luci-app-singbox_1.1.0_all
sh install.sh

cd /
rm -rf "$TMP_DIR"

echo "=========================================================="
echo "   LuCI Sing-box App v${APP_VER} installed successfully!"
echo "   Open LuCI -> Services -> Sing-box (Hard refresh Ctrl+Shift+R)"
echo "=========================================================="
