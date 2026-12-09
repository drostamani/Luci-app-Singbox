include $(TOPDIR)/rules.mk

PKG_NAME:=luci-app-singbox
PKG_VERSION:=1.0.0
PKG_RELEASE:=1

PKG_LICENSE:=MIT
PKG_MAINTAINER:=drostamani <366599478+drostamani@users.noreply.github.com>

LUCI_TITLE:=LuCI Support for Sing-box Universal Proxy Client
LUCI_DEPENDS:=+sing-box +curl +ca-bundle +ucode +ucode-mod-fs +ucode-mod-uci +kmod-nft-tproxy +kmod-tun
LUCI_PKGARCH:=all

include $(TOPDIR)/feeds/luci/luci.mk

# call BuildPackage - OpenWrt buildroot signature
