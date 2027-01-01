# 小米路由器 4C（R4CM）OpenWrt 归一脚本与模板

完整说明和实测数据见 [docs/04](../../docs/04-openwrt-r4c-normalization.md)。

- `build_image.sh`：用 OpenWrt ImageBuilder 生成带预置网络/WiFi 的 `squashfs-sysupgrade` 镜像
- `templates/wireless`：WiFi 配置模板（OpenWrt 24.10 路径 `platform/10300000.wmac`）
- `templates/99-norm-base`：首次启动脚本模板，设置 LAN 地址、WAN 克隆 MAC、DHCP 主机名
- `nftables.norm.nft`：TTL 归一 + QUIC/组播/NTP/直连 DNS 丢弃规则
- `ua2f_setup.sh`：UA2F NFQUEUE 配置脚本

模板中的 `<...>` 均为占位符，请替换成自己的参数后再使用；不要把真实密码、MAC、IP 提交进仓库。
