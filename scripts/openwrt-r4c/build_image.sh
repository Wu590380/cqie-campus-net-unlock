#!/bin/sh
# 在 Linux（必须是大小写敏感的文件系统，例如 ext4/WSL 原生目录）上运行
# 生成小米路由器 4C（R4CM）OpenWrt 镜像，并把预配置打进 FILES。
#
# 用法示例：
#   mkdir -p files/etc/config files/etc/uci-defaults
#   cp templates/wireless files/etc/config/wireless
#   cp templates/99-norm-base files/etc/uci-defaults/99-norm-base
#   # 替换两个文件中的 <占位符>
#   chmod +x files/etc/uci-defaults/99-norm-base
#   FILES_DIR="$(pwd)/files" bash build_image.sh
set -e

IB_DIR="${IB_DIR:-$HOME/ib}"
PROFILE="${PROFILE:-xiaomi_mi-router-4c}"
PACKAGES="${PACKAGES:-luci uhttpd}"
FILES_DIR="${FILES_DIR:-$PWD/files}"
IB_URL="${IB_URL:-https://mirrors.tuna.tsinghua.edu.cn/openwrt/releases/24.10.8/targets/ramips/mt76x8/openwrt-imagebuilder-24.10.8-ramips-mt76x8.Linux-x86_64.tar.zst}"

if [ ! -f "$IB_DIR/Makefile" ]; then
  mkdir -p "$IB_DIR"
  curl -L -o "$IB_DIR.tar.zst" "$IB_URL"
  tar --zstd -xf "$IB_DIR.tar.zst" -C "$IB_DIR" --strip-components=1
fi

cd "$IB_DIR"
sed -i 's#https://downloads.openwrt.org#https://mirrors.tuna.tsinghua.edu.cn/openwrt#g' repositories.conf
make image PROFILE="$PROFILE" PACKAGES="$PACKAGES" FILES="$FILES_DIR" V=s
ls -l bin/targets/ramips/mt76x8/*4c*sysupgrade*
