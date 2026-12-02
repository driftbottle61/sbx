# SBX

SBX is an interactive Sing-box manager for Debian and Ubuntu. It installs and
upgrades Sing-box, manages its configuration and systemd service, and provides
TUN/TProxy routing tools.

## Install

Run as `root`, or pipe the script to `sudo bash`:

```bash
curl -fsSL https://github.com/driftbottle61/sbx/raw/refs/heads/main/install.sh | sudo bash
```

With `wget`:

```bash
wget -qO- https://github.com/driftbottle61/sbx/raw/refs/heads/main/install.sh | sudo bash
```

Install the fixed `v1.2.51` release as `root`:

```bash
curl -fsSL https://github.com/driftbottle61/sbx/releases/download/v1.2.51/install-oneclick.sh | bash
```

Then start the manager:

```bash
sudo sbx
```

The same install command upgrades SBX. Existing `/opt/sbx/data/sbx.conf` is
preserved during an upgrade.

## Download proxy

SBX automatically checks `http://127.0.0.1:8080` when it starts. If the local
proxy is available, dependency, GitHub API, configuration, and Sing-box release
downloads use it automatically. If it is unavailable, SBX uses the direct
connection with bounded timeouts and retries. Release downloads use resumable
curl transfers, abort stalled connections, and fall back from the proxy to the
`gh-proxy` mirror and then GitHub direct.

Set a different proxy for one run:

```bash
SBX_DOWNLOAD_PROXY=http://192.168.100.18:8080 sbx
```

Force direct downloads:

```bash
SBX_DOWNLOAD_PROXY=off sbx
```

## CLI 面板

`sbx` 主界面按终端宽度自适应，分区显示服务状态、代理模式、直连/代理连通性、CPU、Sing-box RSS、系统内存、版本更新和功能检查。版本与网络探测会缓存到 `/opt/sbx/data` 并在后台刷新，首屏不再等待 GitHub；面板刷新采用原地重绘，不会整屏闪烁。

如终端或主题不适合彩色输出，可设置 `SBX_DASHBOARD_COLOR=never`；`NO_COLOR` 也会自动关闭颜色。

## Web 面板

在 `sbx` 主菜单选择 `6. Web 面板`，先执行“安装/更新服务”，再选择“配置面板与 AdGuard”。面板默认监听 `127.0.0.1:9096`；如需从局域网访问，将监听地址改为 `0.0.0.0`，随后菜单会显示带访问令牌的 URL。

面板显示服务器 CPU、内存、磁盘及网卡实时流量。DNS 动态从 AdGuard Home 的 Query Log API 获取，因此能显示真实请求客户端、域名、记录类型和解析结果，而不是只显示 mosdns。请在 AdGuard Home 中创建专门的低权限只读账号并填入其地址、用户名和密码；未配置 AdGuard 时，系统指标仍可使用，DNS 列表为空。

面板配置在 `/etc/sbx-web/config.json`，权限为 `600`，升级不会覆盖。该文件含 AdGuard 密码及访问令牌，严禁提交到 Git。局域网访问时应保留随机令牌，并在 RouterOS 或反向代理侧限制可访问的设备。

## 内网允许网段

在 `sbx` 主菜单选择 `4. 路由设置`，再选择 `6. 内网允许网段`，可以查看、添加、删除允许通过代理的内网网段，也可以清除手动列表恢复自动检测。修改会写入 `config.json` 的 DNS 直连/拦截规则，并重启 Sing-box 使运行态立即生效（会有短暂中断）。

自动检测之外需要长期放行的网段，可写入 `/opt/sbx/data/sbx.conf`：

```bash
LAN_IPV4_EXTRA="192.168.88.0/24 192.168.50.0/24"
```

在菜单中增删后会改为手动列表 `LAN_IPV4_ALLOW`；选择“恢复自动检测”会删除该项，回到自动检测加 `LAN_IPV4_EXTRA`。

## Install a release or fork

```bash
curl -fsSL https://github.com/driftbottle61/sbx/raw/refs/heads/main/install.sh \
  | sudo bash -s -- --ref v1.2.51
```

```bash
curl -fsSL https://raw.githubusercontent.com/OWNER/REPO/main/install.sh \
  | sudo SBX_REPO=OWNER/REPO bash
```

Use `--skip-deps` if all required system packages are already installed.

## Uninstall

Remove SBX while leaving the Sing-box binary and `/etc/sing-box` in place:

```bash
sudo /opt/sbx/uninstall.sh
```

Add `--keep-data` to copy the SBX and Sing-box configuration into a timestamped
directory under `/var/lib` before removal.

## Files

- `/opt/sbx`: SBX application files
- `/usr/local/bin/sbx`: command entry point
- `/etc/sing-box/config.json`: Sing-box configuration
- `/etc/systemd/system/sing-box.service`: generated systemd service
- `/etc/sbx-web/config.json`: Web 面板私有配置

## PVE CT 模板

当前 SBX CT 的 PVE 创建命令和初始化检查见 [`docs/pve-ct-template.md`](docs/pve-ct-template.md)。

## OpenWrt / ImmortalWrt

SBX 还提供旁路由场景下的 LuCI 插件，支持 TUN/TProxy 模式切换、远程配置链接、策略路由、运行状态、实时日志和只读当前配置查看。构建和使用说明见 [`docs/openwrt-luci-app.md`](docs/openwrt-luci-app.md)。

## Supported systems

- Debian and Ubuntu
- `amd64`, `arm64`, and `armv7` for Sing-box downloads

## License

MIT
