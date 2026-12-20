# local-tuning — 本地调优与辅助脚本存档

本目录保存本机对 XEHN 的配置调优与辅助脚本，全部为**脱敏版本**，不含任何私钥、控制码或账号凭据。

## 文件

| 文件 | 说明 |
|---|---|
| `settings.template.json` | 脱敏配置模板：`proxy_mode: bypass`（国内直连、其余走代理）+ 可灵/快手域名直连 + AWG 单跳、探测超时 4s。`control_code` 已留空，**请勿把本机控制码填入仓库**。 |
| `start-xehn.bat` | 启动脚本：设置 `HTTP_PROXY` / `HTTPS_PROXY` 后拉起 `xehn.exe` |
| `disable-cloudflare-warp.bat` | 停用官方 Cloudflare WARP 客户端（断开隧道、服务改手动、清除托盘自启项），需管理员权限 |
| `speedtest-optimization-report.md` | 实测优化报告（**脱敏版**）：链路结构还原、A/B 协议对比、吞吐与 TTFB 实测、问题清单与评分 |

## 脱敏规则

`speedtest-optimization-report.md` 由本机完整原件脱敏而来，原件不进入仓库。

**已打码**（指向特定使用者）：

- 测试机所在城市与运营商
- 家庭宽带直连出口 IP
- 本人 WARP 出口 IP
- Teams 组织名
- 本地安装路径

**保留**（公开信息，不指向特定使用者，且构成文中 A3/A4 证据链）：

- 第三方 VPN Gate 志愿者节点 IP 与端口
- Cloudflare 公共边缘端点
- 公共 DNS 地址（`1.1.1.1` / `8.8.8.8` / `223.5.5.5` / `119.29.29.29`）
- 本地回环端口（`127.0.0.1:7890` / `9090`）

如需补充打码范围，请同步修改本节说明，保持文档与实际内容一致。

`settings.template.json` 的用法：复制到本机 `settings.json` 后按需修改；`control_code` 留空即可，客户端会按机器标识自行派生。

## 源码改动（相对上游 main）

`settings.go` 的 `normalize()` 原本在**每次加载和保存**时强制重置这些字段：

```go
s.MTU = 0
s.TimeoutSec = 2
s.Rescan = false
```

后果是手改 `settings.json` 的调优值会在下次启动时被静默清空——表现为「昨晚调好的配置早上又变回去了」，且无论改几次都无法持久化。

本仓库改为：

- **恢复生效**
  - `mtu`：校验范围 `mtuMin`–`mtuMax`（576–1500），`0` 表示自动
  - `timeout_sec`：1–60 秒
  - `rescan`：布尔值，文件里缺省即为 `false`（出厂默认）
  - 超出范围的值回落到出厂默认，不会把非法配置交给渲染器
- **仍然强制**
  - `api_port`、`auto_repair`
  - 全部 DNS 项（`dns_custom` / `dns_off` / `dns_leak`）——DNS 泄漏保护属于安全默认值，不作为可选项放开

对应测试：`settings_test.go` 的 `TestSettingsInternalized` 收窄为「仍被强制」的项，新增 `TestSettingsTuningKnobsHonoured` 覆盖「恢复生效」与「越界回落」两条路径。

> **同步上游时注意**：若上游再次调整 `normalize()` 的这段逻辑，本改动可能被覆盖，需要重新合并。

## 明确不包含

以下内容不会进入本仓库：

- 控制码 relay 相关脚本（绕过上游远程控制机制，不做也不存档）
- `settings.json` 真身（含本机控制码）
- `core/` 全部内容（`config.yaml` 含 WireGuard/OpenVPN 私钥，`client.config` 含 Psiphon 凭据）
- `warpscout-account.json`、`vpngate-*.json`、`state.json`、`control-state.json`、`health-owner`
