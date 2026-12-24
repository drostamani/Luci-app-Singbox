#!/bin/sh
# Universal High-Speed Installer for luci-app-singbox on OpenWrt (fw4 / nftables)
# Supports: apk (25.12+) & opkg (fw4) | Offline local archive & GitHub online install
# Architectures: x86_64, aarch64/arm64, armv7, armv6, mips, mipsel, mips64, riscv64, i386
set -e

APP_VER="1.0.2"
SB_VER="1.14.8"
SCRIPT_DIR="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
CORE_TAR="/tmp/sing-box-core.tar.gz"
CORE_EXTRACT="/tmp/sb_core_extract"
TMP_DIR=""
WRAP_DIR=""
CLEAN_INSTALL=0
LOCAL_TAR_OPT=""

for arg in "$@"; do
	case "$arg" in
		--clean) CLEAN_INSTALL=1 ;;
		--local) LOCAL_TAR_OPT="auto" ;;
		--help|-h)
			echo "Usage: sh $0 [--clean] [--local]"
			echo "  --clean   Remove previous Sing-box configs/profiles/state before reinstalling"
			echo "  --local   Allow using an unverified local /tmp/luci-app-singbox.tar.gz archive"
			exit 0
			;;
		*)
			echo "[ERROR] Unknown option: $arg" >&2
			exit 1
			;;
	esac
done

cleanup_on_exit() {
	rm -rf "$CORE_TAR" "$CORE_EXTRACT" "$TMP_DIR" "$WRAP_DIR" \
		/tmp/singbox_install_* /tmp/sb_v4bin_* /tmp/sb_pkg* /tmp/sb_rel_meta_*.json \
		/tmp/luci-app-singbox_* /tmp/luci-app-singbox*.apk \
		/tmp/luci-app-singbox.tar.gz.part /tmp/singbox.uci.bak 2>/dev/null || true
}
trap cleanup_on_exit EXIT INT TERM

echo "=========================================================="
echo "   LuCI-app-Singbox v${APP_VER} Universal Installer"
echo "   High-Throughput TPROXY/TUN + Kernel Tuning + Sing-box ${SB_VER}"
echo "=========================================================="

# 0. Non-destructive pre-flight compatibility & storage checks
if ! command -v fw4 >/dev/null 2>&1 && ! command -v nft >/dev/null 2>&1; then
	echo "[ERROR] fw4/nftables not found. OpenWrt with firewall4 (fw4/nftables) is required." >&2
	exit 1
fi
PKG_MGR=""
if command -v apk >/dev/null 2>&1; then
	PKG_MGR="apk"
elif command -v opkg >/dev/null 2>&1; then
	PKG_MGR="opkg"
else
	echo "[ERROR] Neither apk (OpenWrt 25.12+) nor opkg (OpenWrt fw4) package manager found." >&2
	exit 1
fi

pkg_is_installed() {
	if [ "$PKG_MGR" = "apk" ]; then
		apk info -e "$1" >/dev/null 2>&1
	else
		opkg status "$1" 2>/dev/null | grep -q '^Status:.* installed$'
	fi
}

pkg_update() {
	if [ "$PKG_MGR" = "apk" ]; then
		apk update
	else
		opkg update
	fi
}

pkg_install() {
	if [ "$PKG_MGR" = "apk" ]; then
		apk add "$@"
	else
		opkg install "$@"
	fi
}

pkg_remove() {
	if [ "$PKG_MGR" = "apk" ]; then
		apk del "$@"
	else
		opkg remove "$@"
	fi
}

semver_to_num() {
	echo "$1" | sed 's/^v//; s/-.*$//' | awk -F. '{if ($1 ~ /^[0-9]+$/ && $2 ~ /^[0-9]+$/) printf "%d%02d%02d", $1, $2, ($3 ~ /^[0-9]+$/ ? $3 : 0)}'
}

RAW_ARCH="$(uname -m)"
FREE_KB="$(df -Pk /overlay 2>/dev/null | awk 'NR==2{print $4}')"
[ -z "$FREE_KB" ] && FREE_KB="$(df -Pk / 2>/dev/null | awk 'NR==2{print $4}')"
FREE_MB=$(( ${FREE_KB:-0} / 1024 ))
OVL_FS="$(awk '$2=="/overlay"{print $3; exit}' /proc/mounts 2>/dev/null || true)"
[ -z "$OVL_FS" ] && OVL_FS="$(df -PTk /overlay 2>/dev/null | awk 'NR==2{print $2}' || true)"
RAM_MB="$(awk '/MemTotal/{printf "%d", $2/1024}' /proc/meminfo 2>/dev/null || echo 0)"
echo "==> Hardware: Arch=${RAW_ARCH}, RAM=${RAM_MB}MB, FreeStorage=${FREE_MB}MB (${OVL_FS:-unknown})"

HAS_CORE=0
USE_TINY_FALLBACK=0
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
	if [ "$FREE_MB" -gt 0 ] && [ "$FREE_MB" -lt 15 ]; then
		echo "[ERROR] Insufficient storage (${FREE_MB}MB free on ${OVL_FS:-overlay}). At least 15MB is required even for sing-box-tiny + LuCI app. Aborting." >&2
		exit 1
	elif [ "$FREE_MB" -gt 0 ] && [ "$FREE_MB" -lt "$MIN_ERR_MB" ]; then
		USE_TINY_FALLBACK=1
		echo "[WARN] Low storage (${FREE_MB}MB free on ${OVL_FS:-overlay}; full sing-box needs ~${MIN_ERR_MB}MB). Falling back to feed 'sing-box-tiny' (no Clash API telemetry)."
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

# 1. Install kernel modules & runtime dependencies (apk - OpenWrt 25.12+)
with_ipv4_fetch() {
	WRAP_DIR="/tmp/sb_v4bin_$$"
	local rc=0
	mkdir -p "$WRAP_DIR"
	if [ -x /bin/uclient-fetch ]; then
		cat << 'EOF' > "${WRAP_DIR}/wget"
#!/bin/sh
exec /bin/uclient-fetch -4 "$@"
EOF
		chmod 755 "${WRAP_DIR}/wget"
		PATH="${WRAP_DIR}:$PATH" "$@" || rc=$?
	else
		"$@" || rc=$?
	fi
	rm -rf "$WRAP_DIR"
	WRAP_DIR=""
	return "$rc"
}

echo "==> Detected ${PKG_MGR} package manager (fw4/nftables)"
CRIT_PKGS="curl ca-certificates ip-full nftables kmod-nft-tproxy kmod-nft-socket kmod-tun ucode ucode-mod-fs ucode-mod-uci rpcd-mod-ucode"
OPT_PKGS="kmod-tcp-bbr kmod-sched tc-tiny conntrack"
ALL_INSTALLED=1
for pkg in $CRIT_PKGS $OPT_PKGS; do
	if ! pkg_is_installed "$pkg"; then
		ALL_INSTALLED=0
		break
	fi
done
if [ "$ALL_INSTALLED" -eq 0 ]; then
	if ! (pkg_update && pkg_install $CRIT_PKGS); then
		echo "[WARN] ${PKG_MGR} install failed (possible broken IPv6 uplink); retrying with IPv4-only fetch..."
		with_ipv4_fetch sh -c "${PKG_MGR} update && ${PKG_MGR} $( [ "$PKG_MGR" = "apk" ] && echo add || echo install ) $CRIT_PKGS" || true
	fi
	if ! (pkg_install $OPT_PKGS 2>/dev/null); then
		with_ipv4_fetch sh -c "${PKG_MGR} $( [ "$PKG_MGR" = "apk" ] && echo add || echo install ) $OPT_PKGS" 2>/dev/null || true
	fi
else
	echo "==> Required runtime packages & kernel modules already installed."
fi
MISSING_CRIT=""
for pkg in curl ip-full nftables kmod-nft-tproxy kmod-nft-socket kmod-tun ucode ucode-mod-fs ucode-mod-uci rpcd-mod-ucode; do
	if ! pkg_is_installed "$pkg"; then
		MISSING_CRIT="${MISSING_CRIT} ${pkg}"
	fi
done
if [ -n "$MISSING_CRIT" ]; then
	echo "[ERROR] Critical packages failed to install:${MISSING_CRIT}" >&2
	echo "[ERROR] Aborting to prevent broken TPROXY/TUN/DNS networking. Verify internet/DNS/feeds and retry." >&2
	exit 1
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

# 3. Resolve latest Sing-box version (single GitHub API call) and check existing installation
REL_META="/tmp/sb_rel_meta_$$.json"
(curl -fsSL --max-time 20 -H 'User-Agent: singbox-installer' -o "$REL_META" "https://api.github.com/repos/SagerNet/sing-box/releases/latest" || \
 curl -fsSL -4 --max-time 20 -H 'User-Agent: singbox-installer' -o "$REL_META" "https://api.github.com/repos/SagerNet/sing-box/releases/latest") 2>/dev/null || rm -f "$REL_META"
LATEST_SB_VER=""
if [ -s "$REL_META" ]; then
	LATEST_SB_VER="$(jsonfilter -i "$REL_META" -e '@.tag_name' 2>/dev/null | sed 's/^v//')"
fi
[ -n "$LATEST_SB_VER" ] && SB_VER="$LATEST_SB_VER"
SB_NUM="$(semver_to_num "$SB_VER")"

NEED_CORE=0
if [ ! -s /usr/bin/sing-box ] || [ ! -x /usr/bin/sing-box ]; then
	NEED_CORE=1
else
	CUR_VER="$(/usr/bin/sing-box version 2>/dev/null | awk 'NR==1{print $3}')"
	CUR_NUM="$(semver_to_num "$CUR_VER")"
	if [ -z "$CUR_VER" ] || [ -z "$CUR_NUM" ] || [ "$CUR_NUM" -lt "${SB_NUM:-11408}" ]; then
		echo "==> Existing Sing-box (${CUR_VER:-corrupt/unknown}) needs update to v${SB_VER}..."
		NEED_CORE=1
	else
		echo "==> Found healthy Sing-box v${CUR_VER} at /usr/bin/sing-box"
	fi
fi

# 3b. Stage & verify new Sing-box binary BEFORE stopping running service
STAGED_CORE_BIN=""
if [ "$NEED_CORE" -eq 1 ] && [ "$USE_TINY_FALLBACK" -eq 1 ]; then
	echo "==> Skipping full GitHub binary download due to low free storage (${FREE_MB}MB); will install feed sing-box-tiny."
elif [ "$NEED_CORE" -eq 1 ]; then
	if [ -z "$SB_ARCH" ]; then
		echo "[WARN] Unsupported CPU arch '$RAW_ARCH' for automatic core download. Will try feed install."
	else
		echo "==> Downloading Sing-box v${SB_VER} (${SB_ARCH})..."
		CORE_TAR="/tmp/sing-box-core.tar.gz"
		ASSET_NAME="sing-box-${SB_VER}-${SB_ARCH}.tar.gz"
		CORE_URL="https://github.com/SagerNet/sing-box/releases/download/v${SB_VER}/${ASSET_NAME}"
		rm -f "$CORE_TAR"
		EXPECTED_SHA256=""
		if [ -s "$REL_META" ]; then
			EXPECTED_SHA256="$(jsonfilter -i "$REL_META" -e "@.assets[@.name=\"${ASSET_NAME}\"].digest" 2>/dev/null | sed 's/^sha256://' | tr 'A-F' 'a-f')"
		fi
		if [ -z "$EXPECTED_SHA256" ]; then
			# Fallback: check release checksums/sha256 asset if present
			CS_URL="https://github.com/SagerNet/sing-box/releases/download/v${SB_VER}/checksums.txt"
			CS_TXT="$( (curl -fsSL --max-time 15 "$CS_URL" || curl -fsSL -4 --max-time 15 "$CS_URL") 2>/dev/null || true )"
			[ -n "$CS_TXT" ] && EXPECTED_SHA256="$(printf '%s\n' "$CS_TXT" | awk -v fn="$ASSET_NAME" '$2==fn || $2=="*"fn {print tolower($1); exit}')"
		fi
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
				echo "[ERROR] Sing-box SHA256 verification failed (expected=${EXPECTED_SHA256:-none}, actual=${ACTUAL_SHA256:-none}). Aborting without touching existing installation." >&2
				exit 1
			fi
			rm -rf "$CORE_EXTRACT" && mkdir -p "$CORE_EXTRACT"
			tar -xzf "$CORE_TAR" -C "$CORE_EXTRACT"
			BIN_PATH="$(find "$CORE_EXTRACT" -name sing-box -type f | head -n 1)"
			if [ -n "$BIN_PATH" ] && chmod +x "$BIN_PATH" && "$BIN_PATH" version >/dev/null 2>&1; then
				STAGED_CORE_BIN="$BIN_PATH"
				echo "==> Verified Sing-box v${SB_VER} binary (SHA256 OK)"
			else
				echo "[ERROR] Extracted sing-box binary is invalid or incompatible with this CPU. Aborting without touching existing installation." >&2
				exit 1
			fi
		else
			echo "[WARN] GitHub download failed; will try OpenWrt feed sing-box..."
		fi
	fi
fi
rm -f "$REL_META"

# 4. Stage & verify luci-app-singbox archive BEFORE stopping running service
TMP_DIR="/tmp/singbox_install_$$"
mkdir -p "$TMP_DIR"

LOCAL_TAR=""
if [ -f "${SCRIPT_DIR}/luci-app-singbox.tar.gz" ]; then
	LOCAL_TAR="${SCRIPT_DIR}/luci-app-singbox.tar.gz"
elif [ "$LOCAL_TAR_OPT" = "auto" ]; then
	for cand in "/tmp/luci-app-singbox.tar.gz" "./luci-app-singbox.tar.gz"; do
		if [ -f "$cand" ]; then
			LOCAL_TAR="$cand"
			break
		fi
	done
fi

if [ -n "$LOCAL_TAR" ]; then
	echo "==> Installing from local archive: $LOCAL_TAR"
	cp "$LOCAL_TAR" "$TMP_DIR/luci-app-singbox.tar.gz"
	LOCAL_CS="$(dirname "$LOCAL_TAR")/SHA256SUMS"
	if [ -f "$LOCAL_CS" ]; then
		(cd "$TMP_DIR" && grep ' luci-app-singbox\.tar\.gz$' "$LOCAL_CS" | sha256sum -c -) || {
			echo "[ERROR] Local archive SHA256 check failed!" >&2
			exit 1
		}
		echo "==> Local archive SHA256 verified."
	else
		echo "[WARN] No SHA256SUMS beside local archive; proceeding with explicit local source."
	fi
else
	REL_BASE="https://github.com/drostamani/Luci-app-Singbox/releases/download/v${APP_VER}"
	echo "==> Fetching luci-app-singbox v${APP_VER} and SHA256SUMS from GitHub Release..."
	(curl -fsSL --max-time 60 -o "$TMP_DIR/luci-app-singbox.tar.gz" "${REL_BASE}/luci-app-singbox.tar.gz" || \
	 curl -fsSL -4 --max-time 60 -o "$TMP_DIR/luci-app-singbox.tar.gz" "${REL_BASE}/luci-app-singbox.tar.gz" || \
	 wget -O "$TMP_DIR/luci-app-singbox.tar.gz" "${REL_BASE}/luci-app-singbox.tar.gz")
	(curl -fsSL --max-time 30 -o "$TMP_DIR/SHA256SUMS" "${REL_BASE}/SHA256SUMS" || \
	 curl -fsSL -4 --max-time 30 -o "$TMP_DIR/SHA256SUMS" "${REL_BASE}/SHA256SUMS" || \
	 wget -O "$TMP_DIR/SHA256SUMS" "${REL_BASE}/SHA256SUMS")
	if [ ! -s "$TMP_DIR/SHA256SUMS" ]; then
		echo "[ERROR] Could not fetch SHA256SUMS for release v${APP_VER}; refusing unverified archive execution." >&2
		exit 1
	fi
	EXPECTED_TAR_SHA="$(awk '$2=="luci-app-singbox.tar.gz" || $2=="*luci-app-singbox.tar.gz" {print tolower($1); exit}' "$TMP_DIR/SHA256SUMS")"
	ACTUAL_TAR_SHA="$(sha256sum "$TMP_DIR/luci-app-singbox.tar.gz" 2>/dev/null | awk '{print tolower($1)}')"
	if [ -z "$EXPECTED_TAR_SHA" ] || [ -z "$ACTUAL_TAR_SHA" ] || [ "$ACTUAL_TAR_SHA" != "$EXPECTED_TAR_SHA" ]; then
		echo "[ERROR] luci-app-singbox.tar.gz SHA256 verification failed (expected=${EXPECTED_TAR_SHA:-none}, actual=${ACTUAL_TAR_SHA:-none}). Aborting." >&2
		exit 1
	fi
	echo "==> Verified luci-app-singbox.tar.gz SHA256."
fi

cd "$TMP_DIR"
tar -tzf luci-app-singbox.tar.gz >/dev/null 2>&1 || {
	echo "[ERROR] Downloaded archive is not a valid gzip tarball. Aborting." >&2
	exit 1
}
tar -xzf luci-app-singbox.tar.gz
APP_DIR="$(find "$TMP_DIR" -maxdepth 1 -type d -name 'luci-app-singbox_*_all' | head -n 1)"
if [ -z "$APP_DIR" ] || [ ! -f "$APP_DIR/install.sh" ]; then
	echo "[ERROR] Extracted archive missing luci-app-singbox_*_all/install.sh. Aborting." >&2
	exit 1
fi

run_with_timeout() {
	_tmo="$1"
	shift
	"$@" </dev/null >/dev/null 2>&1 &
	_cpid=$!
	_elapsed=0
	while kill -0 "$_cpid" 2>/dev/null; do
		if [ "$_elapsed" -ge "$_tmo" ]; then
			kill -TERM "$_cpid" 2>/dev/null || true
			sleep 1
			kill -KILL "$_cpid" 2>/dev/null || true
			wait "$_cpid" 2>/dev/null || true
			return 124
		fi
		sleep 1
		_elapsed=$((_elapsed + 1))
	done
	wait "$_cpid" 2>/dev/null || true
	return 0
}

# 5. All downloads & verifications passed — NOW perform cleanup & atomic install
echo "==> Stopping existing service..."
if [ -x /etc/init.d/singbox ]; then
	run_with_timeout 15 /etc/init.d/singbox stop || echo "[WARN] Service stop timed out; forcing cleanup..."
fi
killall sing-box >/dev/null 2>&1 || true
sleep 1
killall -9 sing-box >/dev/null 2>&1 || true

echo "==> Cleaning stale cache and legacy files..."
rm -rf /tmp/luci-indexcache* /tmp/luci-modulecache /tmp/singbox.uci.bak /var/run/singbox_ready.pid /var/run/singbox_start_ts 2>/dev/null || true
rm -f /www/luci-static/resources/view/singbox/routing.js \
	/www/luci-static/resources/view/singbox/dns.js \
	/www/luci-static/resources/view/singbox/settings.js \
	/www/luci-static/resources/singbox/subsform.js \
	/usr/share/rpcd/acl.d/luci.sbclient.json \
	/usr/share/ucode/singbox/hysteria.uc \
	/usr/share/ucode/singbox/xray.uc \
	/usr/share/ucode/singbox/awg.uc \
	/usr/bin/sing-box.new 2>/dev/null || true

if [ "$CLEAN_INSTALL" -eq 1 ] && pkg_is_installed luci-app-singbox; then
	echo "==> --clean: removing previous luci-app-singbox package entry..."
	run_with_timeout 20 pkg_remove luci-app-singbox || true
fi

if [ "$CLEAN_INSTALL" -eq 1 ]; then
	echo "==> --clean: removing previous /etc/config/singbox and /etc/singbox state..."
	rm -rf /etc/config/singbox /etc/singbox /tmp/singbox /tmp/singbox_cache.db 2>/dev/null || true
elif [ -e /etc/config/singbox ] && { [ ! -s /etc/config/singbox ] || ! uci -q show singbox >/dev/null 2>&1; }; then
	echo "[WARN] Corrupt or empty /etc/config/singbox detected; removing for clean recreation..."
	rm -f /etc/config/singbox
fi

if [ -n "$STAGED_CORE_BIN" ]; then
	cp "$STAGED_CORE_BIN" /usr/bin/sing-box.new
	chmod 755 /usr/bin/sing-box.new
	mv -f /usr/bin/sing-box.new /usr/bin/sing-box
	echo "==> Installed Sing-box v${SB_VER} to /usr/bin/sing-box (atomic swap)"
	rm -rf "$CORE_TAR" "$CORE_EXTRACT"
elif [ "$NEED_CORE" -eq 1 ]; then
	if [ "$USE_TINY_FALLBACK" -eq 1 ]; then
		echo "==> Installing feed sing-box-tiny (low-storage fallback)..."
		pkg_install sing-box-tiny 2>/dev/null || pkg_install sing-box 2>/dev/null || true
	else
		pkg_install sing-box 2>/dev/null || pkg_install sing-box-tiny 2>/dev/null || true
	fi
	if command -v sing-box >/dev/null 2>&1; then
		FEED_VER="$(sing-box version 2>/dev/null | awk 'NR==1{print $3}')"
		FEED_NUM="$(semver_to_num "$FEED_VER")"
		if [ -z "$FEED_NUM" ] || [ "$FEED_NUM" -lt 11400 ]; then
			echo "[ERROR] Feed sing-box version (${FEED_VER:-unknown}) is older than 1.14.0 required by luci-app-singbox." >&2
			exit 1
		fi
		echo "==> Installed feed Sing-box v${FEED_VER}"
	else
		echo "[ERROR] Neither sing-box nor sing-box-tiny could be installed from ${PKG_MGR} feeds." >&2
		exit 1
	fi
fi

cd "$APP_DIR"
sh install.sh

cd /
rm -rf "$TMP_DIR"

echo "=========================================================="
echo "   LuCI Sing-box App v${APP_VER} installed successfully!"
echo "   Open LuCI -> Services -> Sing-box (Hard refresh Ctrl+Shift+R)"
echo "=========================================================="
