# 04 · 小米路由器 4C 刷 OpenWrt + 流量指纹归一（2027-01 实测）

> 实测环境：重庆工程学院校园网（Dr.COM ePortal，见 [01](01-portal-protocol.md)、[02](02-why-nat-works.md)），小米路由器 4C（R4CM，MT7628AN，64MB RAM，16MB SPI NOR）。
>
> 本文是**进阶方案**：基础「原厂路由器 NAT」见 [README](../README.md)；原厂方案在 2027-01 的多设备实测中触发了校方防代理封禁，因此在同一台 4C 上刷入 OpenWrt 24.10.8 并做了能做的流量归一。
>
> 所有账号、密码、MAC 地址、校园网分配 IP 均已替换为 `<...>` 占位符；不要把真实值提交进仓库。

---

## 1. 为什么原厂 NAT 不够：防代理封禁实测

2027-01-01 下午，原厂固件（2.14.87）下 5 台设备经同一 WAN 共享上网时，认证系统弹出：

> 您之前存在代理上网行为(路由器等），已被禁止上网5分钟！释放时间为 2027-01-01 14:54:11

实测到的现象（脱敏记录见 [evidence/2027-01-dpi-ban.md](../evidence/2027-01-dpi-ban.md)）：

- 绑定**路由器 LAN 侧源地址**访问任意外网（80/443）全部超时，连校园网网关和 DNS 也不通；
- 不绑定源地址（默认路由走手机 USB 共享）仍可正常上网——说明封禁作用在路由器 WAN 出口上；
- 到达提示中的释放时间后，在路由器上再过数分钟仍然超时（推测为设备仍在持续发流量导致续封，或需重新认证；校方侧日志不可见，未证实）。

这说明校方除了认证网关的「并发会话数」限制外，还有基于流量的**防代理/多终端检测**。具体是哪家厂商、什么算法，无法从客户端确认；仅靠 NAT 让 WAN 只剩一个 MAC/IP，不足以长期隐藏多台终端。

> 如果你的环境没有这套检测，**不必刷机**——按 README 的基础方案即可。刷机有变砖风险，且改 TTL/UA 属于规避网络管理措施，后果自担。

---

## 2. 硬件与备份

### 2.1 设备参数（实测）

| 项目 | 值 |
|---|---|
| 型号 | Xiaomi Mi Router 4C（R4CM） |
| SoC | MediaTek MT7628AN（1 核，约 575MHz） |
| 内存 / 闪存 | 64MB DDR2 / 16MB SPI NOR |
| 无线 | 2.4GHz 802.11n（2×2），无 5GHz |
| 有线 | 1× 100M WAN + 2× 100M LAN |
| 原厂固件 | MiWiFi 2.14.87（Attitude Adjustment 12.09.1 底子） |
| 实测 Flash 芯片 | W25Q128BV（`dmesg` 显示 `ef 4018`） |

> 刷机前**必须先看自己机器的 Flash 型号**：
> ```sh
> dmesg | grep -iE 'spi|flash|en25|gd25|w25'
> ```
> 社区报告中 **EN25QX128A 与 OpenWrt 有已知不兼容、会变砖**；不是 W25Q 系列就停下来查 OpenWrt 设备页。

### 2.2 原厂 MTD 分区表（2.14.87 实测）

```text
dev:    size   erasesize  name
mtd0: 01000000 00010000 "ALL"          # 16MB 全量
mtd1: 00020000 00010000 "Bootloader"
mtd2: 00010000 00010000 "Config"
mtd3: 00010000 00010000 "Factory"      # Wi-Fi 校准/EEPROM，务必单独备份
mtd4: 00010000 00010000 "crash"
mtd5: 00010000 00010000 "cfg_bak"
mtd6: 00100000 00010000 "overlay"
mtd7: 00c60000 00010000 "OS1"          # OpenWrt 写入目标
mtd8: 00af0000 00010000 "rootfs"      # 原厂只读根文件系统（mtd7 内的嵌套分区）
mtd9: 00200000 00010000 "disk"
```

（以 `cat /proc/mtd` 实际输出为准。）

### 2.3 拿到 root 并做全量备份

1. 在连接路由器 LAN/WiFi 的电脑上拿 root。我们这次在 2.14.87 上的实际路径（社区工具 OpenWRTInvasion / XMiR-Patcher 是同一思路，但你若直接用工具，以工具实际成功为准）：
   - `POST /api/misystem/c_upload` 能把上传的 tar 解包到 `/tmp`。tar 内附 `cfg_backup.des` 和 `cfg_backup.mbu` 时接口返回成功；缺这两个文件会报 1629「解压失败」，但文件可能已经落盘；
   - 上传 `/tmp/speedtest_urls.xml`（其中 `<item url="...">` 会被拼进 shell 命令；测速程序随机抽 10 或 15 条 URL，所以放多条相同注入项保证命中）和脚本 `ss.sh`，再请求 `GET /api/xqnetdetect/netspeed` 触发；
   - 注入 `sh /tmp/ss.sh &`；`ss.sh` 用 busybox `nc -l -p <PORT>` 配合 `sh -i` 管道，得到绑在路由器 IP 上的 root shell；
   - 不同原厂固件版本可能已修补（如社区记录中 2.14.502 全部公开漏洞被补，需要先降级到旧固件），本文未展开。
2. 用临时 shell（我们的实际做法是 busybox `nc` 监听 + `sh -i` 管道）执行：

```sh
dd if=/dev/mtd0 of=/tmp/mtd0_all.bin bs=65536   # 16MB 全量
dd if=/dev/mtd3 of=/tmp/mtd3_factory.bin bs=65536
md5sum /tmp/mtd0_all.bin /tmp/mtd3_factory.bin
```

3. 通过路由器向电脑发文件（`nc -l -p <PORT> < /tmp/mtd0_all.bin`，电脑连路由器 IP:PORT 收），在电脑上核对文件大小与 MD5。
4. 备份文件（16MB 全量、64KB Factory、`nvram show` 文本）**离线保存**；不要上传到 GitHub 或公开网盘。

---

## 3. 刷 OpenWrt（ImageBuilder 预配置）

### 3.1 为什么要用 ImageBuilder

官方 4C sysupgrade 镜像默认 LAN 是 `192.168.1.1`、WiFi 关闭；刷完后若电脑不在同网段又没配好 WiFi，会进不去后台。我们用 ImageBuilder 把 LAN 地址、WiFi、WAN MAC 克隆、root 密码预先写入第一次启动配置，刷完直接能连。

### 3.2 准备模板

本仓库 `scripts/openwrt-r4c/` 提供：

```text
build_image.sh                   # 下载 ImageBuilder + 构建命令
templates/wireless               # 2.4G WiFi 配置模板（radio0 path: platform/10300000.wmac）
templates/99-norm-base           # 第一次启动 uci-defaults（LAN IP / WAN MAC / WiFi 启用 / root 密码）
nftables.norm.nft                # 出口 TTL 归一 + QUIC/组播/NTP/直连DNS 丢弃
ua2f_setup.sh                    # UA2F 配置
```

把两个模板复制到 `files/` 对应路径，替换 `<...>` 占位符后构建：

```sh
cd scripts/openwrt-r4c
mkdir -p files/etc/config files/etc/uci-defaults
cp templates/wireless files/etc/config/wireless
cp templates/99-norm-base files/etc/uci-defaults/99-norm-base
# 编辑 files/etc/config/wireless 的 <WIFI_SSID>/<WIFI_KEY>
# 编辑 files/etc/uci-defaults/99-norm-base 的 <LAN_IP>/<CLONED_WAN_MAC>/<WAN_DHCP_HOSTNAME>/<ROOT_PASSWORD>
chmod +x files/etc/uci-defaults/99-norm-base
FILES_DIR="$(pwd)/files" bash build_image.sh
```

构建注意：

- 必须在**大小写敏感的 Linux 文件系统**上做（WSL 的 ext4 目录可以；`/mnt/e` 这种 drvfs 会报 `case-sensitive-fs ... failed`）。
- 如果 WSL 继承了 Windows 的 PATH（含 `Files/Common`），`find -execdir` 会报不安全；执行前设成纯 Linux PATH：`export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin`。
- 产物约 5.7MB，含 LuCI/uhttpd/dropbear/wpad/kmod-mt7603；校验 `sha256sums` 后上传路由器 `/tmp/openwrt.bin`（可通过任意方式上传/分块；目标机 28MB `/tmp` 足够）。

### 3.3 刷写

```sh
sha256sum /tmp/openwrt.bin        # 若 busybox 无 sha256sum，至少 md5sum 比对
mtd -r write /tmp/openwrt.bin OS1
```

约 1–2 分钟后路由器自动重启。重启后：

- 管理地址：`http://<LAN_IP>`（本次实测用 `192.168.0.1`）
- WiFi：`<WIFI_SSID>`，WPA2-PSK（`psk2`），2.4G 信道 6
- SSH：`root` / `<ROOT_PASSWORD>`

注意 `uci-defaults` 是在 OpenWrt 首次启动的 `/etc/init.d/boot` 中、`config_generate` 之后运行的；因此 `network.lan` 等已生成，可以直接 `uci set`。

> 我们实测先只写 `option htmode 'HT40'`（不带 `noscan`）时，`iw dev` 仍显示 20MHz；加上 `option noscan '1'` 后才真正变成 `width: 40 MHz`，PC 协商速率随之到 300/300 Mbps。模板已用 `HT40 + noscan=1`（2.4G 拥挤时 40MHz 也可能互相干扰，可按需退回 HT20）。

---

## 4. WAN 身份与 MAC 克隆（一个实测坑）

OpenWrt 默认把 WAN 接口 `eth0.2` 的 MAC 固定在设备段。只写 `network.wan.macaddr` **不会生效**（实测 `eth0.2` 仍显示原机的 `<原机WAN_MAC>`）。

正确做法是先看 `eth0.2` 的 device 索引，写入设备段：

```sh
uci show network | grep -B1 -A3 "name='eth0.2'"
# 典型输出：network.@device[1].name='eth0.2'
uci set network.@device[1].macaddr='<CLONED_WAN_MAC>'
uci set network.wan.hostname='<WAN_DHCP_HOSTNAME>'
uci commit network
/etc/init.d/network reload
```

验证：

```sh
ip link show eth0.2        # 应显示克隆后的 MAC
ip addr show eth0.2        # 应获得 10.x.x.x/16 校园网地址
ip route                   # 默认网关 10.x.x.254 等
```

实测重启后在 PC 上用 WLAN 侧地址访问外网（HTTP/HTTPS）均正常；DNS 由 WAN DHCP 下发（校园 DNS）。

---

## 5. 流量归一规则

### 5.1 nftables：TTL=128 + QUIC reject / 组播/NTP/直连 DNS 丢弃

完整文件见 [scripts/openwrt-r4c/nftables.norm.nft](../scripts/openwrt-r4c/nftables.norm.nft)。核心：

```nft
table ip norm {
    chain postrouting {
        type filter hook postrouting priority mangle; policy accept;
        oifname "eth0.2" ip ttl set 128
    }
}

table inet normfilter {
    chain forward_wan {
        type filter hook forward priority -10; policy accept;
        oifname "eth0.2" ip daddr 224.0.0.0/4 drop
        oifname "eth0.2" udp dport 443 reject
        oifname "eth0.2" udp dport 123 drop
        iifname "br-lan" oifname "eth0.2" udp dport 53 drop
        iifname "br-lan" oifname "eth0.2" tcp dport 53 drop
    }
}

table inet ua2f_http {
    chain postrouting {
        type filter hook postrouting priority mangle - 5; policy accept;
        tcp dport { 80, 8080 } ct direction original counter queue flags bypass to 10010
    }
}
```

- TTL 规则在 `postrouting`、不带 `iifname`，因此**转发流量和路由器自身 OUTPUT 都会被改成 128**；对 IPv4 有效。
- 该值假定的画像是「被克隆 MAC 的那台终端是 Windows（直连 TTL 128）」。如果认证主体实际是 Android/Linux（初始 64）或别的值，请把 128 改成对应值。
- QUIC 用 `reject`（立即回 ICMP port-unreachable）而不是 `drop`，让浏览器/APP 的 HTTP/3 立刻回落 TCP；静默 drop 会让客户端等超时才回落，手机首屏/视频会明显卡。丢组播/NTP/直连 DNS 是为了减少额外协议特征与旁路（如果手机配了硬编码 DNS，`drop` 也会造成解析超时，必要时改为 DNAT 到路由器 53 或放行）。
- 把加载命令放进 `/etc/rc.local`（`exit 0` 之前）实现开机自动加载：
  ```sh
  nft -f /etc/nftables.norm.nft
  ```

### 5.2 UA2F：明文 HTTP 的 User-Agent 归一

安装 [UA2F](https://github.com/Zxilly/UA2F) 的 `mipsel_24kc`（OpenWrt 24.10）ipk 后执行 [scripts/openwrt-r4c/ua2f_setup.sh](../scripts/openwrt-r4c/ua2f_setup.sh)：

- 模式 `NFQUEUE`、队列 10010、`handle_fw=0`（关闭 UA2F 自带的“除 22/443 外全部 TCP 入队”规则）
- 由 `/etc/nftables.norm.nft` 的 `inet ua2f_http` 表只把 **TCP 80/8080** 送进 queue 10010。实测默认 `handle_fw=1` 会把手机上的 DoT(853)/游戏等非 HTTP TCP 也塞进用户态解析，日志出现 `llhttp parse error` 并拖慢；改后正常。
- `handle_tls=0`：**不改 HTTPS（443 旁路）**
- `custom_ua` 设为统一桌面 Chrome UA（见脚本）
- 依赖：`kmod-nft-queue` 等，`opkg install` 会自动从官方 feed 拉取；OPKG 源可换清华镜像加速
- 不要在这台 4C 上装 UA3F：Go 版 benchmark RSS 约 46MB，对 64MB 内存的 4C 风险太大；UA2F（C 版）进程 VSZ 实测约 3MB。

UA2F 限制：**不改变报文长度**——`custom_ua` 按原 UA 长度截断或补空格。实测用 `curl`（原 UA 很短）访问 `http://ua-check.stagoh.com/`，服务器端看到的是 `Mozilla/5.0`（截断结果）；完整 100+ 字符的浏览器 UA 则会保留更长的统一前缀。

### 5.3 手机很卡排查（2027-01-01 追加）

实测原配置下 PC 经路由器只有 ~52Mbps、手机也很卡。逐项定位后做了三处修复：

1. **关闭 LAN IPv6/ULA**：`network.lan.ip6assign`、`network.wan6`、`network.globals.ula_prefix` 删除；`dhcp.lan.dhcpv6/ra` 设 `disabled`；停掉 `odhcpd` 并删掉 br-lan 上残留的 `fd55:...`。校园网 WAN 只有 link-local IPv6、没有 IPv6 出口，此前手机拿到 ULA 后会先试 IPv6 超时才回落 IPv4（2.5s 级延迟），体感就是“很卡”。改后 PC WLAN 不再有 IPv6 地址。
2. **强制 40MHz**：见第 3 节末尾。改后 PC 300/300 Mbps，安卓手机 135/108 Mbps 链路。随后多流复测：PC 经路由器单流约 45–55 Mbps、**4 流合计约 64.6 Mbps**（同一时刻走手机 USB 默认路由 4 流约 69 Mbps）。这说明校园出口至少 ~65 Mbps，**不能把某次单流 55 Mbps 当作出口上限**（还可能受 TCP 单流、2.4G 发送机会、测速源和时段影响）。
3. **UA2F 只处理 80/8080、QUIC 改 reject**：见 5.1/5.2。非 HTTP TCP 不再进 NFQUEUE，避免 `llhttp parse error` 日志和额外延迟；客户端 HTTP/3 立即回退 TCP。
4. **WiFi 参数微调**：再加 `legacy_rates=0`（禁 11b 低速率）、`uapsd=0`、`disassoc_low_ack=0`，减少 2.4G 空口浪费与误踢；PC 的 tx retries 从数万降到个位数。手机 1×1 802.11n 2.4G（MCS7/40MHz 150Mbps）实际 30Mbps 左右，更可能是 2.4G 单流与空口竞争的限制；要稳定跑满校园账号约 65–70 Mbps，需要换 5GHz AP。

> 修改 `wifi reload` 后，手机/电脑需要重新连接一次 WiFi 才会拿到新的 40MHz 与 IPv4-only（PC 实测重新执行 `netsh wlan connect` 后才连上 300Mbps）。

---

## 6. 实测验证（2027-01-01）

| 检查 | 方法 | 结果 |
|---|---|---|
| WAN 克隆 MAC | `ip link show eth0.2` | 显示 `<CLONED_WAN_MAC>`（不再是原机 MAC） |
| WAN DHCP | `ip addr show eth0.2` | 拿到 `10.x.x.x/16`，网关 `10.x.x.254` |
| 外网连通 | 路由器 `ping 223.5.5.5`；LAN 侧 `curl --interface <WLAN地址>` | ping 0% 丢包；`http://www.baidu.com` 200、`https://www.baidu.com` 200 |
| DNS | `nslookup www.baidu.com <校园DNS>` | 解析正常 |
| TTL 归一 | 路由器 `tcpdump -ni eth0.2 -vv` 同时在 LAN 侧 `curl` | 出口源 LAN 的包均为 `ttl 128`（回程为公网侧 TTL） |
| UA 归一 | `curl http://ua-check.stagoh.com/` 经路由器 | 服务器端 UA 显示为 `Mozilla/5.0…` |
| 规则/服务 | `nft list tables`；`ps`；`logread` | 有 `inet fw4`、`ip norm`、`inet normfilter`、`inet ua2f`；`ua2f` 进程在跑，日志 queue 10010 已处理报文 |
| 资源 | `free -k` | 总内存约 58MB，UA2F 启动后 available 约 15MB；无 swap |

> 这只是**当天**的验证；长期（数小时~数天）多设备是否还会触发校方检测，本仓库尚无结论。

---

## 7. 还没归一的部分（残留风险）

以下特征本方案**没有处理**，如果校方检测器比对它们，仍可能命中：

- TCP 时间戳选项（TSval/TSecr）、IPID 序列、TCP 窗口缩放/MSS、TCP 选项顺序 → 不同手机/电脑仍不同；
- TLS ClientHello 指纹（JA3/JA4/扩展顺序）与 HTTPS 内层 HTTP 头（UA2F 不处理 443）；
- HTTP/2 帧指纹、QUIC（已被 DROP 但可能被当成其它特征）；
- DNS 查询模式（路由器 dnsmasq 转发）与并发连接/流量时间形态；
- 多设备同时发起连接的规模本身。

如果再次被封，下一步是内核级归一（本仓库尚未实测，仅作方向）：

1. 给 OpenWrt 24.10.8（内核 6.6.144）编译 `tcpts-strip`（剥 TCP 时间戳）和 `rkp-ipid`（IPID 归一）内核模块（需要对应内核的 OpenWrt SDK，官方自带的 xt_TCPOPTSTRIP 未编译进 24.10）；
2. 或者在 x86 软路由上跑能重写 TCP 指纹/UA3F 的方案（4C 资源不够）。

---

## 8. 回滚

- 刷机前备份 `mtd0_all.bin`（16MB 全量）、`mtd3_factory.bin`（64KB）以及 `nvram show` 文本；**备份未纳入仓库**，请自行离线保存。
- 回到原厂的一般路径：用编程器把 `mtd0_all.bin` 写回 Flash，或使用小米路由器修复工具/官方恢复流程。回滚到 2.14.87 的步骤本仓库**未实测**。
- 如果只是恢复网络配置，可在 OpenWrt 中改回 `network.lan.ipaddr`、删 `/etc/nftables.norm.nft` 及 `/etc/rc.local` 中的一行、`/etc/init.d/ua2f stop`。

---

## 9. 参考

- [OpenWrt: Xiaomi Mi Router 4C](https://openwrt.org/toh/xiaomi/xiaomi_mi_router_4c)
- [OpenWRTInvasion](https://github.com/acecilia/OpenWRTInvasion)、[XMiR-Patcher](https://github.com/longzheng268/Xiaomi-Router-patcher)
- [Zxilly/UA2F](https://github.com/Zxilly/UA2F)、[SunBK201/UA3F](https://github.com/SunBK201/UA3F)
- [记一次从拆机到 RCE 全过程](http://cn-sec.com/archives/5241078.html)（4C `c_upload` + `netspeed` 分析）— 本文只描述原理，不保证各固件版本通用
