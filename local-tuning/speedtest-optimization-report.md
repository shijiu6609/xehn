# xehn (XEHN) 项目优化分析与测速报告

> **脱敏说明**：本文为入库的脱敏版本。已打码项：测试机所在城市与运营商、家庭宽带直连出口 IP、本人 WARP 出口 IP、Teams 组织名、本地安装路径。
> 保留项：第三方 VPN Gate 志愿者节点 IP、Cloudflare 公共边缘端点、公共 DNS 地址、本地回环端口——均为公开信息，不指向特定使用者，且构成文中 A3/A4 证据链的一部分。
> 未打码的完整原件仅保存在本机，不进入仓库。

> 测试时间：2026-12-18 22:10（UTC+9）｜测试机：中国大陆宽带网络（直连出口 [直连出口 IP 已打码]，CN）
> 原则：**未改动任何 GUI 按钮、未修改 xehn.exe / mihomo.exe 二进制**；只调整可持久化的配置（settings.json）与运行方式（CLI 子命令）。
> 原始配置已备份至 `backup-原始/`（settings.json、state.json、config.yaml）。

---

## 一、链路结构（实测还原）

该工具是「xehn.exe（壳）+ mihomo（核心）」的本地代理客户端，支持三种出口形态：

1. **纯 WARP 单跳**：本机 → Cloudflare WARP 边缘（AWG/WG/MASQUE）→ 互联网，出口 IP 为 Cloudflare 段。
2. **双跳（V2 出口）**：本机 → WARP 隧道 → 志愿者 VPN Gate OpenVPN 节点 → 互联网，出口 IP 为志愿者住宅/机房 IP。
3. **Psiphon 出口（V1）**：WARP 承载 + 本地 Psiphon 侧car 出口（本次未启用）。

优化前实际处于 **第 2 种：AWG → VPN Gate（JP 住宅节点 14.14.148.93）双跳**。

---

## 二、找出的不合理之处

### A. 致命级（直接决定速度/延迟）

| # | 问题 | 证据 / 现象 | 影响 |
|---|---|---|---|
| A1 | **默认走双跳：WARP 再套 VPN Gate 志愿者节点** | config.yaml 中 `OpenVPN Exit` 带 `dialer-proxy: "AWG WARP"`；settings `openvpn=true` | 吞吐被链中最弱的志愿者节点锁死；多一层握手与转发，延迟叠加。实测该跳内部延迟 1183 ms（AWG 层 396 ms），上传仅 ~2.5 Mbps |
| A2 | **OpenVPN 出口走 TCP（proto tcp）** | state.json / config.yaml：`proto: tcp`，端口 1822 | TCP-over-TCP 重传叠加，抖动与延迟被放大；同列表内存在 UDP 节点未被选用 |
| A3 | **节点选择偏向标称值而非实时质量** | 选中节点标称 speed 93 Mbps、ping 2 ms，但 speeds.json 实测仅 480 kbps；列表按 score（在线时长/会话数）排序 | 容易选到「标称快、实测慢」的共享住宅节点 |
| A4 | **钉选了一个已认证失败的节点** | settings `openvpn_node=jp-115.179.206.241-443`，vpngate-failed.json 记录该节点 AUTH_FAILED；日志 21:50:46 再次认证被拒 | 重连时优先重试坏节点，触发反复换节点/重建会话 |

### B. 重要级（稳定性 / 解析）

| # | 问题 | 证据 | 影响 |
|---|---|---|---|
| B1 | **探测超时过短（timeout_sec=2）** | settings `timeout_sec=2`；日志多次 `context deadline exceeded`、探测 1/3→3/3 后换出口 | 跨境链路下 2 s 易误判超时，造成不必要的节点抖动 |
| B2 | **DNS 国内外解析器混排** | config.yaml nameserver 同时含 223.5.5.5 / 119.29.29.29 / 1.1.1.1 / 1.0.0.1；代理域名与直连域名未分层 | 境外域名可能先被国内 DNS 解析，存在污染/绕远风险（注：本版本 exe 未把 `dns_custom` 注入 mihomo 配置，属壳侧未接通的字段） |
| B3 | **规则丢弃全部境外 QUIC（UDP 443）** | 规则第 1 条：非 CN 的 UDP/443 直接 REJECT | 强制走 TCP，HTTP/3 不可用；在大陆网络下这通常是**必要的保守策略**（QUIC 易被掐断），予以保留 |
| B4 | **状态文件内嵌完整 OpenVPN 证书/私钥** | state.json 11 KB，整段 VPN Gate profile（含 RSA 私钥）序列化进状态 | 状态读写冗余、敏感面扩大；属设计冗余，不影响当前连通 |

### C. 次要级（文档 / 共存 / 健壮性）

| # | 问题 | 说明 |
|---|---|---|
| C1 | 文档与实际文件不一致 | README 写 `cache.json`，实际为 `core/cache.db`；README 目录说明与现有 core 内容略有出入 |
| C2 | 本机另装了官方 Cloudflare WARP 客户端（进程 Cloudflare WARP / warp-svc），当前 Disconnected | 未接管流量、暂无冲突；但若其自动连接，可能与 xehn 的隧道抢路由，建议不用时退出或保持断开 |
| C3 | 注册依赖第三方 relay（edge-client-api.vercel.app） | 日志显示直连 Cloudflare API 不通时走 relay；relay 不可达时注册/校验会受阻（control-state `reached=false`），属外部单点 |
| C4 | 日志多次 `core exited before it became ready` | 部分端点预热失败即被淘汰；扫描样本小、就绪率偏低 |

---

## 三、实测对比（同一台机器、同一网络）

### 3.1 基线：优化前（AWG → VPN Gate 双跳，JP 住宅节点 14.14.148.93）

| 指标 | 数值 |
|---|---|
| 出口 IP / 归属 | 14.14.148.93，JP NRT（VPN Gate 住宅） |
| 内部延迟 | AWG 层 396 ms；OpenVPN 出口层 1183 ms |
| 首字节 TTFB | Google 4.47 s / Cloudflare 1.94 s / YouTube 4.94 s |
| 下载吞吐 | **1.43 MB/s（≈11.4 Mbps）** |
| 上传吞吐 | **0.31 MB/s（≈2.5 Mbps）** |

### 3.2 协议 A/B（纯 WARP 单跳，排除双跳变量）

| 协议 | 边缘 | mihomo 延迟 | TTFB | 下载 | 上传 | 结论 |
|---|---|---|---|---|---|---|
| **AWG**（AmneziaWG） | SIN | 280 ms | 0.39–0.56 s | **~10.7 MB/s（≈86 Mbps）** | **~4.05 MB/s（≈32 Mbps）** | ✅ 抗 DPI 最强、吞吐与稳定性最优，选用 |
| WG（原生 WireGuard） | SIN | 349 ms | 0.47–0.50 s，Google 15 s 超时 | 7.27 MB/s | 3.81 MB/s | ❌ 易被中途拆除，吞吐更低 |
| MASQUE H3（QUIC） | SJC | 2 ms（仅端点 ICMP） | 0.91–2.88 s | 0.47 MB/s | 0.10 MB/s | ❌ 走美西绕路，吞吐极差 |

### 3.3 优化后：纯 AWG 单跳（最终形态）

| 指标 | 优化前（双跳） | 优化后（纯 AWG） | 提升 |
|---|---|---|---|
| 出口 | 14.14.148.93（JP 志愿者） | [WARP 出口 IP 已打码]（Cloudflare SIN） | — |
| 首字节 TTFB（Google/YouTube） | 4.47 / 4.94 s | 0.13 / 0.41 s | **约 8–10 倍** |
| 下载吞吐 | 1.43 MB/s | **10.73 MB/s（≈86 Mbps）** | **约 7.5 倍** |
| 上传吞吐 | 0.31 MB/s | **4.05 MB/s（≈32 Mbps）** | **约 13 倍** |

**真实站点可达性（纯 AWG，HTTP 状态码）**：Google 200、YouTube 200、Wikipedia 200、X 200、Instagram 200、Reddit 200、Steam 200、Microsoft 200；**Netflix 403、ChatGPT 403**（见下方取舍说明）。

> 吞吐受 WARP 免费层实时负载影响，多次复测下载区间约 5.5–13.6 MB/s、上传约 3.4–4.7 MB/s，属正常波动。

---

## 四、已落地的调整（settings.json，未碰 exe 与按钮）

```json
{
  "proto": "awg",            // 协议固定 AWG（A/B 实测最优）
  "openvpn": false,          // 关闭 VPN Gate 双跳——最关键的一项
  "openvpn_node": "",        // 清除已认证失败的旧节点钉选
  "openvpn_region": "JP",    // 仅在重新启用双跳时生效：优先日本出口
  "timeout_sec": 4,          // 探测超时 2s → 4s，减少误判抖动
  "rescan": true,            // 连接前重新扫描择优端点
  "auto_repair": true,
  "ip_family": "v4"
}
```

未改动：端口 7890 / 9090、分流规则框架、TUN/代理模式、GUI 文案与按钮、核心二进制。

---

## 五、取舍说明（重要）

- **纯 WARP 单跳 = 速度/延迟最优**，但出口是 Cloudflare 机房 IP 段：部分流媒体/风控站点（本次 Netflix、ChatGPT）会对机房 IP 返回 403。
- **双跳（VPN Gate 出口）**只在「需要住宅/本地 ISP 出口 IP、绕过机房 IP 封锁」时才值得开；代价就是上面看到的高延迟与低吞吐。
- 若确需双跳，按以下规则选出口节点（取自当前 `vpngate-nodes-v2.json` 实测标称，优先 UDP、低会话数、住宅/机房近邻）：
  - `133.165.233.197:1546`（JP，UDP，标称 952 Mbps，ping 6 ms，93 会话）
  - `221.45.94.102:1544`（JP，TCP，标称 2.15 Gbps，0 会话）
  - `114.205.118.191:1546`（KR，TCP，标称 639 Mbps，6 会话）
  - 开启前在面板「缓存端点」里点选锁定，避免再落到已失败节点；UDP 优先于 TCP。

---

## 六、后续建议（可选，需壳侧支持才能持久化）

1. **DNS 分层**：代理域名走境外解析（1.1.1.1/8.8.8.8），直连国内域名走 223.5.5.5；当前版本 `dns_custom` 未注入 mihomo 配置，需壳程序接通该字段。
2. **MTU 调优**：AWG/WG 出站默认 MTU 1420，跨境链路可试 1280–1320 减少分片；当前 `mtu` 字段同样未进入 mihomo 出站配置，需壳侧支持。
3. **节点实时测速入库**：VPN Gate 选择应参考 speeds.json 实测带宽/丢包，而非只看标称 score。
4. **核心更新**：可在面板底栏「核心」一键更新 mihomo，或手动替换 `core/mihomo.exe`。
5. **避免双客户端共存**：不用官方 WARP 客户端时退出，防止路由/代理冲突。

---

## 七、当前运行状态（复测时）

- 会话：AWG，端点 8.39.125.29:2408，边缘 SIN，端点延迟 83 ms（已钉选，避免重扫漂移）
- 出口：[WARP 出口 IP 已打码]（Cloudflare），warp=on
- 本地代理：127.0.0.1:7890（HTTP+SOCKS），REST：127.0.0.1:9090
- 系统代理已指向 7890；mihomo 进程正常监听

---

## 八、Cloudflare WARP 驻留处理

### 现象
本机另装了官方 **Cloudflare One Client（Teams 托管版，组织 [组织名已打码]）**，托盘菜单没有“退出/退出”选项；后台服务 `CloudflareWARP` 为 Automatic 随开机自启，托盘进程由 HKLM Run 项拉起。它当前虽处于 Disconnected、未接管流量，但会常驻内存并可能在网络变化时自动重连，与 xehn 隧道存在路由/代理冲突风险。

### 已处理（当前权限内）
- 已通过 `warp-cli disconnect` 断开隧道；
- 已结束托盘进程 `Cloudflare WARP.exe`；
- 后台服务 `warp-svc.exe` 与 HKLM 自启项**需要管理员权限**才能停掉/删除（当前进程非提权，直接操作被系统拒绝）。

### 待管理员执行（一次性）
已在项目目录生成脚本：**`停用Cloudflare-WARP（右键管理员运行）.bat`**
- 右键该脚本 →「以管理员身份运行」，在 UAC 弹窗点“是”；
- 脚本会：断开 WARP → 停止服务 → 服务改为手动（不再随开机自启，可逆）→ 删除托盘自启项 → 结束托盘进程。
- 若要彻底卸载：管理员命令行执行 `MsiExec.exe /X{BC095815-030E-4AFD-8AA2-6B8A8FAE0B9A}`。

> 说明：该客户端是 Teams 托管注册，若公司/网络策略要求保留，不要卸载；跑上面的脚本仅停用自启即可。

## 九、开机启动设置

- 已确认 xehn 开机启动项存在：`HKCU\…\Run\WARPClient = "[本地安装路径]\xehn.exe"`，对应 `settings.auto_start=true`、`auto_connect=true`；
- 开机后会自动拉起 xehn 并按保存配置（AWG / 纯 WARP）连接；
- 启动项由 xehn 自身写入，卸载/移动目录后需重新在面板设置自启。

## 十、项目评分（1–10，10 最高）

### 开箱评分：**6.5 / 10**

| 维度 | 满分 | 得分 | 评语 |
|---|---|---|---|
| 架构与合规 | 1.5 | 1.5 | 核心与壳分离、独立进程调用、GPL 许可/第三方清单齐全，可单独替换 mihomo |
| 协议覆盖 | 1.0 | 1.0 | AWG / WG / MASQUE H3 / H2 / WARP-in-WARP，覆盖面完整 |
| 扫描择优 | 1.5 | 0.8 | 两阶段扫描可用，但排序偏标称 score，未把实时带宽/丢包纳入权重 |
| 默认配置 | 2.0 | 0.5 | 默认双跳 + OpenVPN over TCP + 钉选已失败节点，开箱即慢，是最大扣分项 |
| 自愈与稳定 | 1.5 | 1.0 | watchdog、health guard、自动修复齐备；但探测超时偏短、偶有端点预热失败 |
| 工程卫生 | 1.5 | 0.7 | 状态文件内嵌整段私钥、文档与实际文件漂移、注册依赖第三方 relay、`dns_custom`/`mtu` 字段未接通 mihomo |
| 易用性 | 1.0 | 0.8 | GUI + CLI 齐全；控制码可被远程停用属隐性风险 |

### 本次调优后实际使用体验：**约 8 / 10**
已规避开箱主要扣分项：关闭双跳、固定 AWG、超时放宽、钉选最优端点、清理坏节点缓存。剩余差距主要在壳侧代码，外部配置无法消除。

### 仍需壳程序改进（外部改不了）
1. 把 `dns_custom`、`mtu` 真正接入 mihomo 出站配置；
2. VPN Gate 选节点纳入 speeds.json 实测带宽/丢包，而非标称 score；
3. 状态文件不再内嵌 OpenVPN 私钥全文；
4. 扫描择优加入实时测速与丢包权重；
5. 修正 README 与实际缓存文件名/目录的漂移；
6. 核心可升级到 mihomo v1.19.35（当前 v1.19.33，补丁级差距，面板「核心」一键更新即可）。

---

## 十一、2026-12-19 凌晨复测：配置回退与再次修复

### 11.1 发现的问题
昨晚落地的单跳优化在凌晨被回退：
- `settings.json`（12-19 03:35 写入）中 `openvpn` 由 `false` 变回 `true`，`timeout_sec` 由 4 变回 2；
- 日志 03:28–03:35 连续 6 次 OpenVPN 双跳节点失败（AUTH_FAILED / 22s 握手超时），最终连上 `kr-183.97.98.110-995`（TCP）；
- 该节点标称 41 Mbps，`vpngate-speeds.json` 实测仅 **0.65 Mbps**，属"标称快、实测慢"陷阱（即报告 A3）。

**回退原因**：GUI 在连接双跳时把内存状态写回 `settings.json`，覆盖了昨晚改好的值。**这是一个需要长期注意的坑：只要在 GUI 里点选 OpenVPN 双跳节点，`openvpn=false` 就会被重新写成 `true`。**

### 11.2 实测对比（本地代理 7890，speed.cloudflare.com）
| 指标 | 回退后（双跳 KR/TCP） | 修复后（纯 AWG 单跳） | 变化 |
|---|---|---|---|
| 下载 | 0.54 MB/s（4.3 Mbps） | 5.40 MB/s（43.2 Mbps） | **约 10 倍** |
| 上传 | 0.34 MB/s（2.7 Mbps） | 1.00 MB/s（8 Mbps） | 约 3 倍 |
| TTFB Google | 1.45 s | 0.54 s | 降低约 0.9 s |
| TTFB Cloudflare | 1.28 s | 0.42 s | 降低约 0.9 s |
| TTFB YouTube | 1.34 s | 0.41 s | 降低约 0.9 s |

### 11.3 本次修复动作
1. 备份当前配置至 `backup-切单跳前-20261219-042003/`；
2. `xehn.exe disconnect` 断开双跳（CLI，未动 GUI 按钮）；
3. `settings.json`：`openvpn=false`、`timeout_sec=4`（`openvpn_node` 已为空）；
4. `xehn.exe connect -p awg` 重连纯 AWG；
5. 复测确认生效：会话 `AWG`、无 `relay=`、出口 Cloudflare SIN。

### 11.4 当前状态与提醒
- `settings.json`：`openvpn=false`、`timeout_sec=4`、`proto=awg`、`auto_connect=true` —— **已持久化**；
- `state.json`：`connected=true`、`openvpn_mode` 为空（纯单跳）、端点 `8.39.125.41:2408`；
- `control-state.json`：`stopped=false`、`reached=false`（控制码校验走第三方 relay 未连通，不影响实际连接，属外部单点 C3）；
- **重要**：若日后需要住宅 IP 出口（Netflix/ChatGPT 等）而在 GUI 里启用双跳，用完请重新把 `openvpn` 改回 `false`，否则下次开机会再次落到慢速双跳。
