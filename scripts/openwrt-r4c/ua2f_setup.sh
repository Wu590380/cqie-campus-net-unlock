#!/bin/sh
# 在已安装 UA2F 的 OpenWrt 路由器上执行（root）。
# UA2F 安装包（mipsel_24kc / OpenWrt 24.10）：
#   https://github.com/Zxilly/UA2F/releases  (实测使用 v5.2.0)
# 安装：opkg install /tmp/ua2f_4.10.2-r1_mipsel_24kc-24.10.0.ipk
# 说明：custom_ua 会按原始 UA 长度截断/补空格，不会改变包长度；
#       handle_tls=0 表示不处理加密的 HTTPS 流量。

uci set ua2f.enabled.enabled=1
uci set ua2f.main.mode='NFQUEUE'
uci set ua2f.main.nfqueue_workers='1'
uci set ua2f.main.custom_ua='Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36'
uci set ua2f.main.disable_connmark='1'
uci set ua2f.firewall.handle_fw=1
uci set ua2f.firewall.handle_tls=0
uci set ua2f.firewall.handle_intranet=1
uci set ua2f.firewall.handle_mmtls=0
uci commit ua2f

/etc/init.d/ua2f enable
/etc/init.d/ua2f start
