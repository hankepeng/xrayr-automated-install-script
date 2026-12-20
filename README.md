# XrayR Automated Install Script

这个项目用于保存一份可直接恢复安装的 XrayR 0.9.4 运行包，并提供一键安装脚本。

它不是 XrayR 官方源码仓库，而是一个已经整理好的运行环境备份包，适合把 XrayR 快速安装到新的 Linux 服务器上。

## 支持架构

- Linux amd64 / x86_64
- Linux arm64 / aarch64

安装脚本会自动读取服务器架构，并下载对应版本：

- `x86_64` / `amd64` 使用 `xrayr-0.9.4-linux-amd64-default-config.tar.gz`
- `aarch64` / `arm64` 使用 `xrayr-0.9.4-linux-arm64-default-config.tar.gz`

## 一键安装

在目标服务器上使用 root 用户运行：

```bash
bash <(curl -Ls https://raw.githubusercontent.com/hankepeng/xrayr-automated-install-script/master/install.sh)
```

脚本会自动完成：

- 检测当前系统 CPU 架构
- 显示识别到的系统架构和即将安装的对应架构版本
- 下载对应架构的 XrayR 运行包
- 校验运行包 SHA256
- 解压文件到 `/usr/local/XrayR` 和 `/etc/XrayR`
- 安装 `XrayR.service`
- 安装 `XrayR` / `xrayr` 管理命令
- 设置 systemd 开机自启

## 安装后配置

安装完成后，先编辑配置文件：

```bash
nano /etc/XrayR/config.yml
```

配置完成后启动服务：

```bash
systemctl start XrayR
```

查看运行状态：

```bash
systemctl status XrayR --no-pager -l
```

查看日志：

```bash
journalctl -u XrayR.service -e --no-pager -f
```

也可以使用管理命令：

```bash
xrayr
```

## 限速补丁（菜单 13）

XrayR 0.9.4（xray-core 1.8.20）在 **VLESS + `xtls-rprx-vision` + REALITY** 节点上，
HTTPS 流量会走内核 splice 直通（DirectCopy），绕过 XrayR 的限速器与流量统计：

- `SpeedLimit` / `AutoSpeedLimit` 限速不生效（测速可远超设置值）
- 下载流量漏计（面板 / 订阅账号流量统计偏少）

管理菜单新增 **`13. 限速补丁`**，通过 systemd drop-in 设置环境变量
`XRAY_BUF_SPLICE=disable`，关闭 freedom 出站的 splice 直通，让数据重新经过限速器与流量统计链路：

- 按账号限速恢复生效（上下行共用一个令牌桶）
- 流量统计恢复完整（下载不再漏计）
- 不改协议 / 端口 / UUID / flow，Vision / REALITY 伪装保留
- 三端客户端（v2rayNG / Clash / v2rayN 等）无需升级、无需重新订阅
- 代价：下载从内核零拷贝改为用户态拷贝，CPU 略增（限速场景下可忽略）
- 开启 / 卸载需重启 XrayR，在线用户会断线 1~2 秒
- 短时测速（约 10 秒）因令牌桶首秒突发可能略高于 `SpeedLimit` 设置值，属正常现象

使用方式（进入菜单 `xrayr` 后选 `13`，或直接命令行）：

```bash
xrayr speedlimit          # 限速补丁菜单（说明 + 状态 + 开启/卸载）
xrayr speedlimit-status   # 查看补丁与运行状态
xrayr speedlimit-on       # 开启补丁（自动校验，失败自动回滚）
xrayr speedlimit-off      # 卸载补丁（恢复原状）
```

补丁文件位置：`/etc/systemd/system/XrayR.service.d/splice.conf`

```ini
[Service]
Environment="XRAY_BUF_SPLICE=disable"
```

卸载补丁会删除该 drop-in 并重启 XrayR；若以后升级到已修复 splice 问题的内核版本（带
`CanSpliceCopy = 3`），可卸载本补丁。

## 嗅探开关（菜单 14）

XrayR 0.9.4 内置的 xray-core 1.8.20 在解析 QUIC（HTTP/3，UDP 443）时存在边界 bug：
`SniffQUIC` 会触发 `panic: slice bounds out of range ... with capacity 2048`，导致整个 XrayR
进程崩溃退出，systemd 约 10 秒后才拉起，期间节点所有用户断线。VLESS + REALITY 隧道内仍有
大量 UDP/QUIC（YouTube、Google、Apple、DNS 等），晚高峰新连接多时尤其容易触发。

管理菜单新增 **`14. 嗅探开关`**，在每个节点的 `ControllerConfig` 下设置
`DisableSniffing: true`（关闭流量嗅探）：

- 不再调用 `SniffQUIC`，panic 根源消失，节点不再莫名断线
- UDP/QUIC 仍正常转发（不是关闭 UDP，只是不解析其域名）
- 限速（`SpeedLimit`）与流量统计不受影响，REALITY / Vision 伪装不受影响
- 日志中目标会显示为 IP 而不是域名；VLESS 客户端请求自带域名，域名路由大多仍可匹配
- 开启 / 关闭需要重启 XrayR，在线用户断线 1~2 秒；关闭（`false`）会恢复嗅探，panic 风险回来

使用方式（进入菜单 `xrayr` 后选 `14`，或直接命令行）：

```bash
xrayr sniff          # 嗅探开关菜单（说明 + 状态 + 开启/关闭）
xrayr sniff-status   # 查看开关与运行状态、近 24 小时 panic 次数
xrayr sniff-on       # 开启开关（DisableSniffing: true，自动校验，失败自动回滚）
xrayr sniff-off      # 关闭开关（DisableSniffing: false）
```

配置示例（每个节点）：

```yaml
      ControllerConfig:
        DisableSniffing: true   # 关闭流量嗅探，规避 SniffQUIC panic
        ListenIP: 0.0.0.0
        ...
```

## 本项目做过的修改

- 从原来的单 amd64 安装包扩展为 amd64 + arm64 双架构安装包
- 新增 ARM64 / AArch64 运行包
- 修改 `install.sh`，自动识别 `x86_64/amd64` 和 `aarch64/arm64`
- 为不同架构配置独立 SHA256 校验
- 保留原来的 XrayR 管理脚本行为，让 `xrayr` 命令进入管理菜单
- 保留 systemd 服务方式，服务入口为 `/usr/local/XrayR/XrayR --config /etc/XrayR/config.yml`
- 管理菜单新增 `13. 限速补丁`：修复 Vision/REALITY 下 SpeedLimit 失效与流量漏计，可一键开启/卸载
- 管理菜单新增 `14. 嗅探开关`：一键设置所有节点的 `DisableSniffing`，规避 xray-core 1.8.20 的 `SniffQUIC` panic 崩溃
- 修复菜单 `12. 升级维护脚本`：改为从本仓库拉取 `xrayr-manager.sh`（带内容校验、旧脚本备份与失败恢复），避免被上游脚本覆盖
- 菜单精简：标题栏显示当前 XrayR 版本与项目地址，移除单独的「查看 XrayR 版本」菜单项（命令行 `xrayr version` 仍保留）

## 文件说明

- `install.sh`：一键安装脚本，自动识别架构
- `xrayr-0.9.4-linux-amd64-default-config.tar.gz`：Linux amd64 运行包
- `xrayr-0.9.4-linux-arm64-default-config.tar.gz`：Linux arm64 运行包
- `xrayr-manager.sh`：XrayR 管理菜单脚本

## 校验值

- amd64 SHA256：`2376ab435eee70e31b9553423865f37289b3e438bb79f01f90f7b49ea91825ff`
- arm64 SHA256：`43fdc96a9ff6362bbf3d917ff5adcfb856e67d3d44615a5bed6cf6ea84e30e64`

## 手动恢复

如果不使用一键脚本，也可以手动解压对应架构的包：

```bash
tar -xzf xrayr-0.9.4-linux-amd64-default-config.tar.gz -C /
systemctl daemon-reload
systemctl enable XrayR
systemctl start XrayR
```

ARM64 服务器请把压缩包文件名换成：

```bash
xrayr-0.9.4-linux-arm64-default-config.tar.gz
```
