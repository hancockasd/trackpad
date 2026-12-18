# AGENTS.md — Magic Trackpad 双机切换（Magic Switch）

> **给 Agent / 未来的自己**：动手前先读完本文件。它记录的是 **2026-10-08 之后**的现状。
> 仓库里的 `README.md`、`*.sh`、`*.plist`、`skhdrc`、`trackpad.conf`、`install.sh` 描述的是**已经废弃的自研脚本方案**，只作历史参考，**不要照着执行、不要重新启用**。

## 1. 项目简介

一块 **Magic Trackpad** 在 **Mac mini**（工作主力机）和 **MacBook Air**（公司配发）之间来回切换：在一台机器上「释放」，另一台自动接管。

- 现在**完全由开源 app [Magic Switch](https://github.com/MegaManSec/magic-switch) 完成**，没有任何自研代码在运行。
- 触发方式：在 Magic Switch 界面里点对端 Mac，或直接点触控板那一行；切换由两台机器上的 app 握手自动完成。
- 历史：早期是自研的 `blueutil` 轮询脚本（`watch-trackpad.sh` + skhd 快捷键），2026-10-08 起被 Magic Switch 取代并**删除**。原因见「踩过的坑」第 3 条。

## 2. 现状（2026-10-08 实测，2026-10-09 / 10-10 补充）

| 项目 | Mac mini（本机） | MacBook Air |
| --- | --- | --- |
| 主机名 | `mini.example.local` / 显示名 `Mac mini` | `air.example.local` |
| 归属 | 个人机，**有 sudo** | **公司电脑**：**无 sudo**、防火墙开启 + 隐身模式开启 |
| 系统 | macOS 27.0.1 (26A434) | — |
| 网络 | Wi-Fi `en1`，DHCP，当前 `192.0.2.10` | Wi-Fi `en0`，DHCP，当前 `192.0.2.20`（会变；随机 MAC `02:00:00:00:00:02`） |
| 备注 | — | 公司 VPN（企业 VPN，`utun4`）**一连上就删掉本地子网路由** → 只剩路由器可达，见坑 11 |

**当前可用状态（2026-10-10）**：**Air 不连公司 VPN 时双向可用**（实测 10-10 09:02 还在正常双向连接）；**Air 一连上 VPN，两台必然互相灰色**，见坑 11。

**核心结论（2026-10-10 修正，先前写错了）**：两台 Mac 之间**只能靠 IPv4**。Magic Switch 源码写死优先 IPv4（`ServiceBrowser.swift:108-114`：*Prefer an IPv4 address … targets IPv4 always works*），只要对端在 Bonjour 里广播了 IPv4 地址，它就**永远不会**退回 IPv6；而且 `OutgoingConnection.swift:157` 用的是裸 `NWEndpoint.Host(host)`、不设 scope，link-local 地址传进去也用不了。所以「靠 IPv6 链路本地兜底」**不成立**。

**核心结论 2（2026-10-09 补充）**：Magic Switch 的「切换」不是让两台 Mac 各留一份配对，而是**把配对搬过去**——源机解绑（`unpair`），再到目标机重新配对（`pair`）。所以**任一时刻只有一台 Mac 的蓝牙列表里有触控板**；「刚把触控板交出去的那台看不到它」是**正常现象**，**两台都看不到才是故障**（见坑 10）。

## 3. 仓库结构

```
trackpad/
├── AGENTS.md                      ← 本文件（Agent 入口，先读它）
├── README.md                      ← 【历史】旧的自研脚本方案说明，已过时
├── connect-trackpad.sh            ← 【历史·已停用】旧的抢连脚本
├── watch-trackpad.sh              ← 【历史·已停用】旧的轮询守护（unpair 抖动元凶）
├── grab-trackpad.sh               ← 【历史·已停用】
├── release-trackpad.sh            ← 【历史·已停用】
├── install.sh                     ← 【历史·已停用】旧安装脚本
├── trackpad.conf / skhdrc         ← 【历史·已停用】旧配置
├── com.user.*.plist               ← 【历史·已停用】旧 LaunchAgent 模板
├── archive/2026-10-08-legacy/     ← 从系统里删掉的那些文件的副本
│                                     （watch-trackpad.sh、connect-trackpad.sh、两个 plist、skhdrc）
└── router-backup/                 ← 【仅本地，不纳入 Git】路由器改网段前的完整备份
    ├── cetron-before-202610081851-cfg.tar   ← 完整 /etc/config 备份（可上传恢复）
    ├── extracted/etc/config/                ← 解出来的各个 UCI 配置文件
    └── before-lancfg.json                   ← 改动前的 LAN 参数（原始 act=61 返回）
```

`router-backup/` 可能包含路由器管理密码与 Wi‑Fi 配置，已由 `.gitignore` 排除，只保留在本机；GitHub 仓库不包含该目录。

系统里（不在仓库里）：

- `/Applications/Magic Switch.app` —— 现在**唯一**还在运行的组件
- `~/Library/Application Support/MagicSwitch/Backups/Magic Switch 2.25.7.app` —— 旧版备份（回滚用）
- **已经不存在**：`~/bin/*trackpad*`、`~/.config/skhd/`、`com.user.watch-trackpad.plist`、`com.koekeishiya.skhd.plist`、`skhd` 二进制（已 `brew uninstall`）

## 4. 组件与参数（排查时要用）

**Magic Switch**

- 路径 `/Applications/Magic Switch.app`，bundle id `com.megamansec.magic-switch`，版本 **2.28.0**
- 签名：Developer ID 公证，TeamIdentifier `LA3A27SJGR`
- 监听 **TCP 41952**（IPv4 + IPv6），Bonjour 服务类型 `_magicswitch._tcp`
- 密钥存钥匙串：service `com.magicswitch.psk-v3`，account `shared`
- 相关设置（app 的 Other 页）：`Reconnect peripherals if they drop`、`Start Magic Switch automatically when you log in`、**`Release peripherals when this Mac sleeps`（默认开；pref 键 `releaseHeldPeripheralsOnSleep`，见坑 10）**
- **释放/切换用的是 IOBluetooth 私有接口**：对 `IOBluetoothDevice` 执行 `perform(Selector(("remove")))`，效果是**彻底解绑、删掉链路密钥**（bluetoothd 日志会写 `Unpairing device … - removing link key`），**不是**普通断开。源码里的 fallback 才是 `closeConnection()`（只断连、保留配对）。

**触控板**

- 名称 `Magic TrackPad`，蓝牙地址 **`AA:BB:CC:DD:EE:FF`**，固件 3.1.8

**路由器**

- `http://192.0.2.1`，Cetron **CT1801**，LuCI（OpenWrt 系定制固件，netgear 皮肤）
- 登录：用户名固定 `userroot`，**只填密码**（密码在设备背面标签上；不要写进仓库）
- LAN：`192.0.2.1/24`，DHCP 池 `192.0.2.100–250`，租期 1h，下发的 DNS 是 `192.0.2.1 + 198.51.100.53`
- 上游是光猫 `198.51.100.254`（双层 NAT，`traceroute` 第 2 跳）
- 常用页面：`/admin/NetworkCfg/LanCfg`（LAN 口配置）、`/admin/SystemTools/BackUp`（备份/恢复）、`/admin/NetworkCfg/MacBindIp`（MAC+IP 绑定）、`/admin/NetworkCfg/PortMap`（端口映射）
- 该固件的 AJAX **不是标准 LuCI**：读用 `getdhcpsw`，写用 `lanSet`，报文形如
  `{"act":62,"c16":"1","c11":"<LAN IP>","c12":"<mask>","c13":"<start>","c14":"<end>","c113":"","c114":""}`
  POST 到 `/cgi-bin/luci/;stok=<stok>/admin/NetworkCfg/LanCfg/lanSet/<urlencoded json>`
- 备份：GET `/admin/SystemTools/BackUp/backup/{"act":220}` 拿到文件名，再从 `/capdata/<文件名>` 下载

## 5. 踩过的坑（血泪，别重犯）

### 坑 1｜公司 VPN 和家里网段撞车 → 表现是「两台 Mac 互相灰色 / Other Mac Unreachable」

- **现象**：mini 和 Air 的 Magic Switch 里对方都是灰的，点 release 报 `Other Mac Unreachable`；但 Bonjour 互相还能看见对方。
- **真相**：Air（公司电脑）的默认路由是 VPN 隧道 `utun4`，而且 Air 的路由表里**没有家里网段的直连路由**，所以 Air 发往家里任何 IPv4 地址的包**全被送进公司 VPN**。
  - 诊断命令（在 Air 上）：`route -n get <mini 的 IP>` → 如果显示 `destination: default` / `interface: utun4`，就是中招了。
  - 旁证：改网段前在 Air 上 `ping 198.51.100.20` 返回 **ttl=46、260ms**——同网段的设备不可能是这个数字，说明包从隧道另一头回来。
- **怎么办**：
  1. ~~靠 IPv6 链路本地兜底~~ —— **这条是错的，见坑 11 与第 2 节的修正**。
  2. 家里网段从 `198.51.100.0/24` 换成了 `192.0.2.0/24`。**注意：事后证明换网段修不了 VPN 导致的不可达（见坑 11）**；它只对「家里网段和公司内网同段撞车」这一种情况有意义。
  3. 真正让两台恢复通信的，是 **VPN 没连** 的时候。
- **教训**：遇到「对端不可达」，**第一件事是 `route -n get <对端IP>` 看走哪个接口**，然后是防火墙，最后才怀疑 app 本身。

### 坑 2｜macOS 应用防火墙只过滤 IPv4，且「隐身模式」会让 ping 不通

- Air 实测：`Firewall is enabled` + `stealth mode is on` + `block all state set to disabled` + `Automatically allow downloaded signed software ENABLED`。
- 因此 **Air 上 ping 不通是正常的**（隐身模式就是用来不回应 ping 的），**不能**据此判断防火墙挡住了 Magic Switch。
- 正确判断方式：`socketfilterfw --getblockall`（是否「阻止所有传入连接」）+ `--getappblocked "/Applications/Magic Switch.app"`。
- 另外：**macOS 的应用防火墙基本不处理 IPv6**，这也是 IPv6 链路本地那条路一直能用的原因之一。

### 坑 3｜自研的轮询「抢连」脚本是有害的（已删除）

`watch-trackpad.sh` 的老逻辑：每 60 秒 `blueutil --connect`；配对记录缺失时每 30 分钟 `blueutil --pair`。

- 2026-10-08 当天实测：**345 次尝试，47 次成功 / 298 次失败（成功率 14%）**；bluetoothd 对触控板发出 **225 次 unpair**，直接把蓝牙配对记录搞丢（`blueutil --paired` 里消失），必须重新建立绑定才能用。
- Magic Switch 自带 `Reconnect peripherals if they drop` + `Auto-reconnect`，而且**不会抢对端正持有的外设**（代码原文：*"Magic Switch won't take a peripheral your other Mac is actively using."*）。
- **教训**：不要再写/启用「无脑轮询抢连」。切换交给 Magic Switch。相关文件已停用并删除，归档在 `archive/2026-10-08-legacy/`。

### 坑 4｜自签名（ad-hoc）的 app 不会被 macOS 防火墙自动放行

- 旧版 2.25.7 是 ad-hoc 签名（`TeamIdentifier=not set`），系统防火墙不会自动给它开例外。
- 现在用 **GitHub release 的 2.28.0**（Developer ID 公证，TeamID `LA3A27SJGR`）。
- **教训**：升级 Magic Switch 一律用官方 release 的公证版本，不要自编译、不要手改签名。

### 坑 5｜钥匙串弹窗不是钓鱼

- 症状：升级后反复弹「Magic Switch 想要使用你储存在钥匙串的 com.magicswitch.psk-v3 中的机密信息」。
- 原因：新二进制 cdhash 变了，而钥匙串条目的 ACL 还绑在旧 cdhash 上，所以每次读取都要重新授权。
- **做法**：输密码后点 **「始终允许」**（最左边那个）；点「允许」只会放行一次、下次继续问。
- 另一台机器升级后也会弹一次，同样处理。

### 坑 6｜zsh 的 `read -p` 不是「显示提示」

- `read -s -p "密码: " P` 是 **bash** 语法；zsh 里 `-p` 表示「从协进程读」，会立刻返回空字符串（结果写下一个 0 字节文件，白白折腾）。
- 跨 shell 的写法：`stty -echo; IFS= read -r P; stty echo; printf '%s' "$P" > /tmp/pw`

### 坑 7｜换网段后设备可能还挂着旧 IP

- 改完 LAN 网段后，已在线的设备会继续用旧租约（最长 1 小时）直到续租；必要时**关掉 Wi-Fi 再打开**强制重新 DHCP。
- 本次实测：路由器改完约 70 秒，mini 自动拿到 `192.0.2.10`，Air 拿到 `192.0.2.21`。

### 坑 8｜Air 上没有 sudo，别设计需要 root 的方案

- Air 上会报 `I572226 is not in the sudoers file`，所以 `route add`、`pfctl`、`socketfilterfw --set…`、LaunchDaemon 这类方案**全部不可行**。
- 只能用：用户级设置、app 内设置，以及不依赖 Air 特权的方案（如 IPv6 链路本地）。

### 坑 9｜别手贱把删掉的东西恢复回来

- `watch-trackpad` / skhd 已停用并删除，恢复它们会重新引入 unpair 抖动。
- 真要恢复：归档在 `archive/2026-10-08-legacy/`，步骤见第 7 节。

### 坑 10｜Magic Switch 的「切换/释放」= 解绑 + 重配；睡眠释放会让触控板「两台都不认」（2026-10-09）

- **现象**：某天开机后 Magic Switch 没自动连触控板，去蓝牙一看，**Mac mini 和 Air 的设备列表里都没有 `Magic Trackpad`**；插线才能恢复。看起来像「设备被移除了」。
- **真相**：不是被移除，是 **Magic Switch 自己把它解绑了**，而这次没人接住。
  - Magic Switch 的切换模型是**搬配对**：源机解绑 → 目标机重配。所以「刚交出去的那台看不到触控板」是**设计如此**；异常的是**两台都没有**。
  - 它用的是 IOBluetooth 私有接口 `IOBluetoothDevice.perform(Selector(("remove")))`，效果是**删链路密钥**（bluetoothd 日志：`Unpairing device AA:BB:CC:DD:EE:FF - removing link key`）。
  - 触发点有两个：① **睡眠时释放**（`Release peripherals when this Mac sleeps`，默认开，pref 键 `releaseHeldPeripheralsOnSleep`）——睡眠那一刻解绑它持有的外设；② **连接失败后的「刷新旧配对」**恢复路径也会解绑重配。
  - 判定「是谁解绑的」看 XPC 会话名：`com.megamansec.magic-switch-classic-<app 的 pid>-…` 就是 app 干的。
- **本次时间线（证据）**：
  - `2026-10-08 23:29:13` mini 进入睡眠 ↔ 同一秒 bluetoothd 记录 `Unpairing device AA:BB:CC:DD:EE:FF`，XPC 会话来自 `com.megamansec.magic-switch-classic-…`。
  - 当时 Air 也在睡，没人接管 → 触控板变成「不属于任何一台 Mac」。
  - `2026-10-09 19:53:03` mini 唤醒；`19:53:13` 起 app 每 ~5 秒做一次 `IOBluetoothDevicePair`，每次约 15 秒后失败（`connectionComplete: status:0x00000004`、`error=10`），连试数分钟仍失败。
  - Magic 设备一旦不属于任何 host 就**停止广播、不应答寻呼**；唯一的自愈窗口是**唤醒后一分钟内按一下触控板、或开关一次电源**。窗口过了就只能插线。
  - 旁证：同一天上午 `09:54–10:33` 也出现过每 ~2 分钟解绑一次（那是「连接失败→刷新旧配对」路径），说明解绑是它的**常规手段**，不是偶发。
- **怎么办**：
  1. **立即恢复**：用线把触控板插到**当前想用的那台** Mac，macOS 会自动重新配对。两台要各配一次（Magic Switch 要求两台都认识它）。
  2. **防复发**：两台都打开 Magic Switch → **Settings → Other** → **关掉 `Release peripherals when this Mac sleeps`**。关掉后睡眠不再解绑、唤醒秒回；代价是合盖/睡眠不再自动把外设甩给另一台，切换改用菜单点击或快捷键。
  3. 若坚持开着：**两台都睡过之后，唤醒第一件事就是开关一次触控板电源**，否则又会落到今天这个状态。
- **教训**：触控板「从两台蓝牙列表里都消失」是**配对被删**，不是网络问题——别去查 VPN / 防火墙 / 路由器。先按第 6 节确认 `blueutil --paired`，再去日志里找 `Unpairing device …`。

### 坑 11｜Air 一开公司 VPN，就只能跟路由器说话 → 两台必然互相灰色，换网段救不了（2026-10-10）

- **现象**：打开 mini，两台 Mac 的 Magic Switch 里对方都是灰的；触控板本身在 mini 上正常（95%、✓）。
- **真相**：Air 连着公司 VPN 时，它的路由表里**根本没有家里网段的直连路由**，只剩几条 /32：
  ```
  Destination        Gateway            Flags   Netif
  default            203.0.113.127       UScg    utun4     ← 默认路由进 VPN
  192.0.2.1/32    link#12            UCS     en0       ← 只留了路由器
  192.0.2.20/32  link#12            UCS     en0       ← 只留了自己
  （没有 192.0.2.0/24 → en0 那一条）
  ```
  于是 `ping 192.0.2.1` 通（4ms），但 `ping 192.0.2.10`（mini）100% 丢包，`route -n get 192.0.2.10` → `interface: utun4`。两个方向都断：Air→mini 的包进隧道；mini 的 SYN 能到 Air，但 Air 的 SYN-ACK 也按这条路由进隧道 → mini 日志里就是 `flow:connect_stalled`。
- **怎么判定**：在 Air 上 `route -n get <对端IP>`，看到 `interface: utun4` 就是它。**`scutil --nc list` 会骗你**——SAP 那几条 VPN 全显示 `(Disconnected)`，但 `utun4` 是活的而且抢了默认路由。
- **换网段没用（重要）**：10-08 家里还是 `198.51.100.0/24` 时，Air 的 `route -n get` 同样落到 `utun4`；10-10 换成 `192.0.2.0/24`，症状一模一样。**两个不同网段、同一症状** ⇒ 企业 VPN 客户端是「一连上就删掉本地子网路由」，跟家里网段是什么无关。**别再指望换网段解决。**
- **IPv6 也救不了**：`nc -z -6 fe80::…%en1 41952` 实测是通的（链路本地永远走本地链路），但 Magic Switch 写死优先 IPv4（见第 2 节），不会用它。
- **怎么办**：
  1. **在家要用双机切换，就别连公司 VPN**。这是目前唯一稳定可行、且不需要 Air 特权的办法。
  2. 已经连了 VPN：要切触控板就临时断开它。mini 端每 30 秒重试一次，**VPN 一断几十秒内两边自动变亮**，不用重启 app、不用重配。
  3. 可能的长久办法（都不保证）：企业 VPN 客户端里有没有「允许本地网络访问 / Allow local network access / 本地流量」开关；或者请 IT 把家里网段加进 split-tunnel 的直连列表。
  4. 上游可以改：给 Magic Switch 提 issue，请求「IPv4 连不上时回退到 IPv6」——现在的实现是纯 IPv4 优先、无回退。
- **教训**：这个坑的判据永远是 **Air 上的 `route -n get <对端IP>`**；「换网段」「查防火墙」「重装 app」都不是解药。

## 6. 日常检查清单（排查按这个顺序）

```bash
# 1) Magic Switch 在跑吗？谁在监听 41952？
ps aux | grep -i "Magic Switch" | grep -v grep
lsof -nP -iTCP:41952

# 2) 双机连通性（IPv4 可能不通，这在当前环境里是"正常"的）
ping -c 3 <对端IPv4>
nc -z -G 3 <对端IPv4> 41952
#    真正的判据是 IPv6 链路本地：
(dns-sd -G v6 air.example.local & sleep 5; kill %1)   # 拿 Air 的 fe80 地址
nc -z -G 3 -6 "fe80::xxxx%en1" 41952                 # 应该 succeeded

# 3) 触控板
blueutil --paired | grep -i aa-bb-cc
blueutil --is-connected AA:BB:CC:DD:EE:FF
#    触控板从蓝牙列表消失时，查是不是 Magic Switch 自己解绑的：
/usr/bin/log show --last 48h --predicate 'eventMessage CONTAINS[c] "unpair"' --style compact | grep -i "aa:bb:cc"

# 4) Magic Switch 自己的日志（用 pid 过滤最准）
/usr/bin/log show --predicate 'processIdentifier == <pid>' --last 5m --style compact
#    关注 flow:finish_connect（成功） / connect_stalled、timed out（失败）

# 5) 路由器
curl -sS -o /dev/null -w "%{http_code}\n" http://192.0.2.1/
```

## 7. 回滚

| 要回滚什么 | 怎么做 |
| --- | --- |
| 路由器网段 | 登录 `http://192.0.2.1` → 系统工具 → 备份与恢复 → 上传 `router-backup/cetron-before-202610081851-cfg.tar`（会把 LAN 改回 `198.51.100.1`） |
| Magic Switch 版本 | `~/Library/Application Support/MagicSwitch/Backups/Magic Switch 2.25.7.app`（不推荐，2.25.7 是 ad-hoc 签名） |
| 「睡眠时释放外设」开关 | Magic Switch → Settings → Other → 勾回 `Release peripherals when this Mac sleeps`（恢复默认的睡眠自动交接；见坑 10） |
| 旧脚本自动化 | `archive/2026-10-08-legacy/` 里有 `watch-trackpad.sh`、plist、`skhdrc`；恢复 skhd 需要先 `brew install skhd` |

## 8. 给 Agent 的硬性规则

1. **不要启用 `watch-trackpad` / skhd**，除非用户明确要求，并先说明会带来 unpair 抖动。
2. 遇到「对端不可达」：**第一步在 Air 上 `route -n get <对端IP>`**（看到 `utun4` 就是 VPN，见坑 11）；不要先动 Magic Switch 或防火墙。（IPv6 链路本地虽然是通的，但 app 只用 IPv4，别指望它兜底。）
3. **Air 上没有 sudo**，不要给用户需要 root 权限的命令。
4. **不要把家里网段设回 `198.51.100.0/24`**（那是公司内网段）；但也要清楚：**换网段解决不了 VPN 导致的不可达**（见坑 11），别再拿它当方案。
5. 改路由器之前**先做备份**，改完把新参数更新回本文件。
6. 判断 Air 的防火墙不要用 ping；用 `--getblockall` / `--getappblocked`。
7. 升级 Magic Switch 只用官方 release 的公证版本。
8. 与用户交流用中文；任何改动前先说清「改什么、会断多久、怎么回滚」。
9. **触控板从两台 Mac 的蓝牙列表里都消失 ≠ 网络问题**：那是配对被删。先 `blueutil --paired` 确认，再去日志找 `Unpairing device AA:BB:CC:DD:EE:FF` 与会话名 `com.megamansec.magic-switch-…`；救法是插线重配（或开关一次触控板电源）。见坑 10。
10. 不要一边开着 `Release peripherals when this Mac sleeps`、一边指望「两台都睡过之后」还能自动恢复——那不成立。
11. **两台互相灰色**先默认是 Air 的公司 VPN：判定用 Air 上的 `route -n get <对端IP>`（`scutil --nc list` 会显示 Disconnected，别信）。解法只有「VPN 别连」，**不要**去换网段。见坑 11。
