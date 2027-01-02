# AI 编码代理工作指南

本指南适用于仓库根目录及所有子目录；修改前先读目标脚本和 `README.md`。
仅按当前任务修改相关文件，不顺手重构、升级依赖或调整下载源。

## 仓库定位

- 本仓库现名为 `1v7-sing-box-3x-ui-L2`（`qq48674431/1v7-sing-box-3x-ui-L2`），按项目拆分为 `sing-box/`、`3x-ui/`、`l2tp/` 三个目录。
- `sing-box/install.sh` + `sing-box/sing-box.sh` + `sing-box/src/` 是基于 `233boy/sing-box` 魔改的一键脚本。
- sing-box 安装器检测公网 IP，生成七种协议配置、自签 TLS 证书及多 IP 分享链接。
- 七种默认协议为 VLESS-REALITY、Trojan、Hysteria2、VMess-TCP、VLESS-TCP、Shadowsocks、SOCKS5。
- `3x-ui/install-3x-ui.sh` 是自定义 3x-ui 安装器：预检并私有备份旧实例后清空旧数据，再下载并执行官方安装脚本。
- 3x-ui 固定端口 `8080`、路径 `/jing/`、账号 `admin/admin`，随后用官方 CLI 再固定设置；不支持 `PANEL_PORT`、`PANEL_PATH`、`PANEL_USER`、`PANEL_PASS` 环境变量覆盖。
- 根目录 `install.sh` 与 `install-3x-ui.sh` 为兼容转发壳，HTTPS 拉取对应子目录脚本并原样透传参数。
- `l2tp/` 当前仅有设计文档 `l2tp/docs/l2tp-install-flow.md`，安装脚本 `l2tp/install-l2tp.sh` 尚未实现。
- 面板默认使用 HTTP；公开的测试默认值不代表允许使用或记录真实凭据。

## 文件地图

| 路径 | 职责 |
| --- | --- |
| `README.md` | 仓库总入口：三条一键安装命令、简短说明与三项目对照表。 |
| `install.sh` | 根目录兼容转发壳：HTTPS 拉取 `sing-box/install.sh` 并透传全部参数。 |
| `install-3x-ui.sh` | 根目录兼容转发壳：HTTPS 拉取 `3x-ui/install-3x-ui.sh` 并透传全部参数。 |
| `sing-box/README.md` | sing-box 详细参数、协议、DNS、管理命令、下载源与致谢说明。 |
| `sing-box/install.sh` | 检查系统/架构、安装依赖、下载或使用本地核心及脚本、生成配置并安装服务。 |
| `sing-box/sing-box.sh` | 保存脚本版本和参数，加载安装位置 `/etc/sing-box/sh/src/init.sh`。 |
| `sing-box/src/init.sh` | 初始化运行变量、检测服务与版本，必要时生成证书/修复 Caddy 服务，再分派命令。 |
| `sing-box/src/core.sh` | 协议配置增删改、链接/二维码输出、交互菜单、服务管理、更新及卸载的核心逻辑。 |
| `sing-box/src/ip_detect.sh` | 网卡、云 metadata、外部 HTTP 服务及额外 IP 的检测函数；安装器另有内联实现。 |
| `sing-box/src/download.sh` | 查询 GitHub Release 版本，下载并解压核心、管理脚本或 Caddy。 |
| `sing-box/src/systemd.sh` | 为 sing-box/Caddy 生成 systemd 单元或 OpenRC 脚本并启用服务。 |
| `sing-box/src/caddy.sh` | 生成 Caddy 主配置、站点反代及伪装网站配置。 |
| `sing-box/src/dns.sh` | 按核心版本调整 DNS JSON 格式，支持预设、自定义或关闭 DNS，并重启服务。 |
| `sing-box/src/log.sh` | 查看日志、修改日志等级、禁用或删除日志，并重启服务。 |
| `sing-box/src/import.sh` | 导入已有 xray/v2ray 脚本配置，成功后删除源配置，并调整相关服务。 |
| `sing-box/src/bbr.sh` | 检查内核版本，修改 `/etc/sysctl.conf` 并加载 BBR/FQ 参数。 |
| `sing-box/src/help.sh` | 管理命令帮助和项目来源说明。 |
| `sing-box/docs/sing-box-install-flow.md` | sing-box 安装流程、代码依据与改造计划文档。 |
| `3x-ui/README.md` | 3x-ui 固定配置、受检入口、备份恢复与外部访问排错说明。 |
| `3x-ui/install-3x-ui.sh` | 预检并私有备份后清除旧 x-ui，安装官方 3x-ui，固定配置、放行防火墙并验证登录。 |
| `3x-ui/docs/3x-ui-install-flow.md` | 3x-ui 安装流程、系统资源边界与施工清单文档。 |
| `l2tp/docs/l2tp-install-flow.md` | L2TP/IPsec 服务端一键安装设计文档（脚本尚未实现）。 |
| `.github/workflows/release.yml` | push 时从 `sing-box/` 打包 `code.tar.gz`，读取 `sing-box/sing-box.sh` 的 `is_sh_ver` 并发布 Release。 |
| `.gitattributes` | 将 `*.sh` 规范为 LF 行尾。 |
| `LICENSE` | 许可证文本；修改和分发时保留。 |

## 安全红线

- 未经用户明确授权，禁止在真实 VPS 或本机 Linux 上执行安装器。
- 未经用户明确授权，禁止连接真实服务器、push、发布、部署或执行任何破坏性操作。
- 本地文档编写、语法检查和隔离模拟不构成真实安装或联网运维授权。
- 安装器会安装软件、覆盖系统配置、修改防火墙、安装/启停服务及删除数据。
- 3x-ui 重装会清空 `/usr/local/x-ui`、`/etc/x-ui`、日志、数据库和相关服务文件。
- “可重复执行”不表示保留旧数据；不能将重装当成无损升级。
- `sing-box/src/import.sh` 会删除成功导入的源配置；`del`、`uninstall` 等命令也有删除副作用。
- 不要通过执行安装器的 `--help`、source 模块或运行管理入口来代替静态检查。
- `sing-box/src/init.sh` 在命令分派之前即可写证书和修复服务，查看帮助也不能视为纯读取。
- 不运行 `curl | bash` 或远程脚本执行命令来验证修改。
- 验证限定为只读检查与 Git Bash/mock 隔离模拟；真实安装测试另需明确授权。
- 此文件中不要写密钥、私有 IP、个人账号等敏感信息。
- 代码、提交、日志和报告同样不得包含或打印真实密码、密钥、token、Cookie 或完整节点链接。
- 采集日志先脱敏；不要照搬安装器末尾输出的真实面板凭据。

## 改动约定

- 先追踪调用链和全局变量；`sing-box/src/` 多数文件供 `load` 加载，不是独立程序。
- 保持根目录转发壳及 `3x-ui/install-3x-ui.sh` 的 `set -euo pipefail`，显式处理允许失败的探测命令。
- `sing-box/install.sh` 和旧模块当前没有统一启用严格模式；不要顺手添加而改变历史退出语义。
- 脚本依赖 Bash 数组、`[[ ... ]]`、here-string 等语法；使用 Bash，不能宣称可由 POSIX `sh` 执行。
- 外部命令和生成的 `/sbin/openrc-run` 脚本须考虑 POSIX/BusyBox 兼容性。
- 同时考虑 Alpine/OpenRC 与 Debian/Ubuntu、RHEL/CentOS/systemd 的差异。
- 不假定 GNU 专有参数、完整 coreutils、systemctl 或某个防火墙工具始终存在。
- 新增工具依赖须核对安装逻辑；不能把 Windows MSYS 可用当成 Linux 可用的证明。
- 保留路径引用、失败退出、临时文件清理及服务管理分支，避免扩大删除范围。
- 保持 Shell 文件 LF；不要因编辑器设置改写整个文件或 README 的 CRLF/LF。
- 脚本与 README 的参数、默认值、破坏性行为及验证说明必须同步。
- 下载源已统一指向新仓库名 `qq48674431/1v7-sing-box-3x-ui-L2`（sing-box 核心与 jq 走官方 Releases）。
- 修改更新/下载逻辑前同时核对 README、根目录转发壳、各项目安装入口、`sing-box/src/download.sh` 和 `.github/workflows/release.yml`；不要仅凭仓库名猜地址。
- CI 的 push 会触发 Release，且当前没有自动测试步骤；本地提交不等于允许推送。

## 离线验证

在仓库根目录使用 Git Bash，仅解析语法，不执行安装器：

```bash
bash -n install.sh
bash -n install-3x-ui.sh
bash -n sing-box/install.sh
bash -n 3x-ui/install-3x-ui.sh
git diff --check
```

若修改了管理入口或模块，再检查对应文件；需要全量语法检查时使用：

```bash
bash -n sing-box/sing-box.sh
for script in sing-box/src/*.sh; do bash -n "$script" || exit 1; done
git diff --cached --check
```

- 当前仓库没有内置回归测试目录；不要声称现有 Release 工作流运行了测试。
- 指定的隔离回归脚本在仓库外，2027-01-02 检查时不存在，若不存在需另行确认。
- 获得有效的 `run-regression.sh` 后先只读审查：必须拦截系统写入、删除、服务和网络操作。
- 确认隔离有效后，按实际路径运行；可用 `INSTALLER=<脚本路径>` 覆盖被测安装器。
- 回归脚本缺失时如实报告“未运行”，不能用语法通过替代回归通过。
- 提交前检查 `git status --short` 与暂存差异，只提交本任务文件，不夹带其他分支改动。

## 已知限制与证据口径

- `bash -n` 只证明语法可解析；mock 只证明模拟分支行为，均不能证明真实安装成功。
- 本指南新增时未实测真实 Debian/Ubuntu/RHEL/Alpine、systemd/OpenRC。
- POSIX 权限、SELinux、真实防火墙、重启持久化和外网访问均未在本次离线验证中实测。
- Windows MSYS 不校验真实 Linux 的 POSIX 权限位，不能据此判断 chmod 或可执行权限正确。
- README 有历史 Debian 12 VPS 测试记录；这是已有记录，不是本次复测或跨发行版保证。
- 本机 HTTP 响应、端口监听与外部可达是不同证据，不能相互替代。
- 报告注明来源、采集时间和已验证/未验证，区分静态读取、mock 结果与真实环境实测。
