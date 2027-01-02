# sing-box / 3x-ui 一键安装脚本

<!-- OPS-SCRIPT-RULE（_ops\stamp-rule.ps1 维护，勿手改） -->
> **但凡有操作，都要对应相对应的脚本。**

本仓库根目录包含两个用途不同的入口，请勿混用：

| 入口 | 文件 | 用途 |
|------|------|------|
| sing-box 一键安装 | `install.sh` | 基于 [233boy/sing-box](https://github.com/233boy/sing-box) 修改的 sing-box 安装脚本 |
| 3x-ui 自定义一键安装 | `install-3x-ui.sh` | 清空旧 x-ui/3x-ui 实例后，拉取官方最新安装器并固定面板配置 |

> 2026-12-31 只读核对：历史 sing-box 链接 `https://raw.githubusercontent.com/qq48674431/sing-box/main/install.sh` 返回 HTTP 200，内容为 sing-box 安装脚本；本仓库根目录的 `install.sh` 同样用于 sing-box。该历史链接不是 3x-ui 入口，3x-ui 请使用 `install-3x-ui.sh`。

## 1v7-sing-box 一键安装

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/qq48674431/sing-box/main/install.sh)
```

功能特性：

- 一键安装，零交互，装完即用
- 自动检测公网 IP（本地网卡 → 云平台 metadata → 外部服务）
- 支持 `-i` 参数手动添加额外公网 IP（适用于 NAT 云主机多 IP 场景）
- 安装时自动生成 7 种协议（VLESS-REALITY / Trojan / Hysteria2 / VMess / VLESS / SS / SOCKS5）
- 多 IP 时自动为每个 IP 生成完整链接（含 VMess base64 正确替换）
- 自签 TLS 证书（Trojan / Hysteria2 自动生成）
- BBR 加速一键启用
- 支持 x86_64 和 ARM64 架构
- 支持 Ubuntu / Debian / CentOS / SUSE / Alpine

### sing-box 本地安装

先将仓库下载到 VPS，然后从本地目录安装：

```bash
git clone https://github.com/qq48674431/sing-box.git
cd sing-box
bash install.sh -l
```

如果已有 sing-box 核心文件，跳过下载直接用本地文件：

```bash
bash install.sh -f /root/sing-box-linux-amd64.tar.gz
```

两个参数可以组合使用：

```bash
bash install.sh -l -f /root/sing-box-linux-amd64.tar.gz
```

### 指定额外公网 IP

如果 VPS 有多个公网 IP 但脚本只检测到一个（常见于 NAT 云主机），用 `-i` 指定：

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/qq48674431/sing-box/main/install.sh) -i 1.2.3.4
```

多个 IP 用逗号分隔：

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/qq48674431/sing-box/main/install.sh) -i 1.2.3.4,5.6.7.8
```

### 其他 sing-box 安装参数

```bash
-f <路径>       # 使用本地 sing-box 核心文件
-l              # 本地安装（使用当前目录的脚本）
-p <地址>       # 使用代理下载，如 -p http://127.0.0.1:2333
-v <版本>       # 指定 sing-box 版本，如 -v v1.8.13
-i <IP列表>     # 添加额外公网 IP，如 -i 1.2.3.4,5.6.7.8
-h              # 显示帮助
```

## 3x-ui 自定义一键安装

### 固定配置

- 面板端口：`8080`
- 后台路径：`/jing/`
- 用户名 / 密码：`admin` / `admin`

以上为需求要求的固定配置，**不支持环境变量覆盖**：若设置 `PANEL_PORT`、`PANEL_PATH`、`PANEL_USER` 或 `PANEL_PASS`，脚本会在任何清理动作前直接失败。

### 一键命令

即时执行（与其他仓库同风格；注意 `bash <(curl ...)` 无法可靠传递下载失败退出码）：

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/qq48674431/1v7-sing-box-3x-ui/main/install-3x-ui.sh)
```

受检入口（自动化/需要可靠退出码时推荐；使用同一个公网 URL，先显式下载并校验成功再执行；下载或语法检查失败时非零退出且不执行任何清理）：

```bash
tmp="$(mktemp)" || exit 1
if ! curl -fsSL --connect-timeout 15 --max-time 60 \
    "https://raw.githubusercontent.com/qq48674431/1v7-sing-box-3x-ui/main/install-3x-ui.sh" -o "$tmp" \
    || [ ! -s "$tmp" ] || ! bash -n "$tmp"; then
    echo "3x-ui installer download/check failed" >&2
    rm -f "$tmp"
    exit 1
fi
bash "$tmp"; rc=$?
rm -f "$tmp"
exit "$rc"
```

### 脚本行为

1. **销毁前预检（只读）**
   - 校验 root、发行版 ID 与对应包管理器（apt-get / dnf 或 yum / pacman / zypper / apk）、CPU 架构；
   - 通过 PID1 与实际运行状态识别 systemd 或 OpenRC；只有 `systemctl` 二进制但非 systemd 的环境会被拒绝；
   - 校验必需工具（含 `curl`、`timeout`、`ss` 或 `netstat` 之一等；`ss`/`netstat` 缺失时在清理前失败）；
   - 检查 8080 端口监听归属：空闲或属于旧 x-ui 实例才继续；查询工具失败报 `LISTENER_QUERY_FAILED`，被无法确认 PID 或非本实例进程占用时直接失败，旧数据与原服务不变，不终止其他进程；备份后、停止旧服务前再次核对端口归属；
   - 预下载官方最新 `install.sh`（`--connect-timeout 15 --max-time 60`），校验非空并执行 `bash -n` 语法检查。失败则非零退出且不进入清理阶段。
2. **删除前创建单设备私有备份**
   - 备份目录：`/root/.local/state/3x-ui-oneclick/backups/<UTC时间>-<pid>/`，外层备份目录及其上级 backups 权限 `700`，通过外层限制访问；镜像内部保留原文件权限，不递归改变系统父目录权限；
   - 备份旧实例文件到 `fs/`（镜像绝对路径），包括 `/etc/x-ui`、`/usr/local/x-ui`、`/var/log/x-ui`、x-ui CLI、`/etc/default/x-ui`、`/etc/sysconfig/x-ui`、`/etc/conf.d/x-ui`、Systemd/OpenRC 单元、维护单元、实例专属 fail2ban 与 IP 证书状态、root crontab 快照等；
   - 仅打印备份路径，不打印任何凭据、Token 或数据库内容；
   - 首份**人工恢复用文件备份**在停服前生成；终止本实例进程后、删除数据前，会再次复制 `/etc/x-ui`（含 SQLite/WAL）到 `fs/etc/x-ui`，首份配置保存在备份目录 `live-config`；未在真实 Linux 验证数据库恢复，恢复前仍需检查完整性；这不是事务回滚，失败时不自动恢复；目录枚举、crontab 读取（明确无 crontab 除外）或补采失败会中止后续删除。
3. **仅退役有归属证据的旧实例对象**
   - 通过 `/proc/<pid>` 可执行文件路径、cwd、argv0、cgroup 判断进程是否属于旧 x-ui 实例，再按 PID 终止；不使用全局 `pkill -x`/`pkill -f`；
   - 仅移除有 x-ui 证据的服务单元、drop-in、自启链接、维护定时器、`/etc/init.d/x-ui`、x-ui 已知目录与文件（含 RHEL 的 `/etc/sysconfig/x-ui`）；
   - crontab 仅过滤含 `# x-ui managed IP certificate` 且指向 `.xui-ip-ssl/renew-v1` 的条目；IP 证书状态目录仅在包含官方 runner 标记时退役；fail2ban 仅停止活动 `3x-ipl` jail 并移除实例专属文件/`[3x-ipl]` 段；cron 改写或活动 jail 停止失败即中止后续删除；`reset-failed` 只作用于 x-ui 与确认归属的维护单元；
   - 不删除共享 ACME 目录（如 `~/.acme.sh`）、其他 cron 条目、其他 fail2ban jail 或共享 PostgreSQL 数据目录/外部数据库。
4. **统一 SQLite 环境**
   - 清理旧环境文件后，按发行版写入 x-ui 服务环境文件（Debian/Ubuntu：`/etc/default/x-ui`；RHEL 系：`/etc/sysconfig/x-ui`；Arch/Alpine：`/etc/conf.d/x-ui`），移除其中数据库和目录覆盖项，固定 `XUI_DB_TYPE=sqlite`，数据库、主程序、核心与日志目录分别固定为 `/etc/x-ui`、`/usr/local/x-ui`、`/usr/local/x-ui/bin`、`/var/log/x-ui`；OpenRC 使用显式 `export` 传给子进程；
   - 官方安装器与 `x-ui setting` CLI 均在清空 `XUI_DB_DSN` 等变量的独立环境中运行，保证安装器、CLI、服务三者使用同一 SQLite 目标（默认 `/etc/x-ui/x-ui.db`），不改动共享 PostgreSQL。
5. **官方最新安装器**
   - 每次执行都从 `https://raw.githubusercontent.com/mhsanaei/3x-ui/master/install.sh` 预下载官方最新 `install.sh`，不复制、不修改官方脚本体；
   - 以 `XUI_NONINTERACTIVE=1 XUI_DB_TYPE=sqlite XUI_SSL_MODE=none XUI_PANEL_PORT=8080 XUI_WEB_BASE_PATH=jing XUI_USERNAME=admin XUI_PASSWORD=admin` 非交互执行，使用已预检存在的 `timeout` 给安装阶段设置 1800 秒总时限，超时时提示系统可能已部分修改；
   - 官方 stdout/stderr 写入私有临时文件后脱敏输出，先去除 ANSI 颜色，大小写无关地隐藏含 Token、Password、Cookie、DSN、带凭据 PostgreSQL URL 或 Bearer 的整行；保留正常用户名行，不再全局替换短密码子串；其他错误信息与官方退出码保留；登录载荷与 CSRF 请求头使用 600 临时文件，避免值进入 `curl` 命令行参数（官方 `x-ui setting -password` 仍需按官方 CLI 接口传参）；临时文件统一纳入退出/可捕获中断清理，SIGKILL 无法执行 trap。
6. **固定配置与监听**
   - 装完后用官方 CLI 再次设置 `-username admin -password admin -port 8080 -webBasePath /jing/`，并校验 `setting -show` 的 `port: 8080`、`webBasePath: /jing/`；
   - 读取 `x-ui setting -getListen`；读取/解析失败明确报 `GET_LISTEN_FAILED`，若为具体网卡则清空并回读，仍非空则报 `LISTEN_NOT_WILDCARD`，只有 `listenIP` 为空（监听所有网卡）才通过。
7. **服务与监听校验**
   - 校验 x-ui 服务 `active` 且 `enabled`（OpenRC 校验 default 运行级）；
   - 等待有上限（默认 20 次 × 1s），要求 8080 上每个监听地址都是通配地址（`*:8080`、`0.0.0.0:8080`、`[::]:8080`），且每个监听 PID 的 `/proc/<pid>/exe` 指向当前 `/usr/local/x-ui/x-ui` 并与磁盘文件身份相同；不接受 argv0/cwd 冒充、已删除或被替换的旧二进制；其他程序占用 8080 返回 200/302 不会被接受；
   - 每个监听进程都必须可读环境，显式使用 SQLite，且数据库/程序/日志目录无冲突；无法读取环境报 `DB_ENV_UNVERIFIED`，目标冲突报 `DB_ENV_CONFLICT`。
8. **真实登录校验**
   - 仅一次完整流程：GET `/jing/` 必须 HTTP 200 → GET `/jing/csrf-token` 取 Token 与 Cookie → 一次 POST `/jing/login`（`admin`/`admin`）必须 HTTP 200 且 `success=true` → 使用同一 Cookie 访问受保护资源 `/jing/panel/api/inbounds/list` 必须 HTTP 200 且 `success=true`；
   - 错误凭据报 `AUTH_FAILED`（不做第二次凭据尝试），CSRF 拒绝报 `CSRF_FAILED`，受保护资源失败报 `PROTECTED_RESOURCE_FAILED`，均非零退出；不输出 Token/Cookie/密码。
   - 本机认证请求禁用代理与用户 `.curlrc`，HTTP 传输失败即中止；认证和公网自检之后，再核对服务 active/enabled、监听二进制身份与数据库环境，服务已退出或监听已改变时不报告成功。
9. **防火墙与公网自检**
   - 优先使用 active 的 ufw，否则使用运行中的 firewalld；有活跃管理器时不穿透写原始 iptables/ip6tables，即使管理器放行失败也保留其错误报告；只有没有活跃管理器时才处理原始规则；nftables 不自动改写未知规则，仅查询并在默认 DROP 时告警；
   - 如实分别报告 IPv4、IPv6、持久化机制与“重启后未验证”状态；iptables/ip6tables 只处理运行时规则，不执行全局 save 或改写 `rules.v4`/`rules.v6`，避免固化其他程序的临时规则；ufw IPv6 是否启用、reload 失败与 nftables 查询失败均明确标注；
   - 公网地址自检（本机访问自身公网 IP）仅作提示，失败不判定安装失败；外部可达性仍需云安全组与外部机器验证。

### 成功判据

脚本只有同时满足以下条件才返回成功（exit 0）：

1. 预检通过，私有备份创建成功，官方最新 `install.sh` 预下载非空且通过 `bash -n`；
2. 旧实例清理完成且 8080 端口释放，官方安装器退出码为 0，官方 CLI 输出三条成功文案且 `setting -show` 显示 `port: 8080`、`webBasePath: /jing/`，`listenIP` 为空；
3. x-ui 服务 `active` 且 `enabled`；8080 所有监听地址均为通配地址且监听 PID 属于本次 `/usr/local/x-ui/x-ui` 面板二进制；
4. 本机登录页 HTTP 200，CSRF + Cookie + 单次 POST 登录 `success=true`，受保护 API `/jing/panel/api/inbounds/list` 返回 HTTP 200 且 `success=true`，传输全部成功，流程结束后服务/监听/数据库环境复查通过。

以下**不属于**脚本成功判据，脚本可能只告警而不失败：公网地址自检、云安全组是否放行、外部多节点可达性、防火墙规则重启后是否持久、IPv6 规则是否由对应工具覆盖。这些需自行在云控制台和外部机器验证。

### 私有备份与失败恢复

- 备份路径由脚本在开始清理前打印：`/root/.local/state/3x-ui-oneclick/backups/<UTC时间>-<pid>/`；清单 `manifest.txt` 记录时间与备份路径，`fs/` 按原绝对路径镜像保存文件，crontab 快照在 `crontab.root`。
- 备份目录及其上级 backups 权限为 `700`，清单和 crontab 快照为 `600`，镜像内部保留源文件模式；不要将备份或 `install-result.env` 内容粘贴到工单/聊天。
- 清理或安装中途失败时脚本**不会自动回滚**。人工恢复思路（在确认失败后执行，按实际备份内容调整）：
  ```bash
  BACKUP='/root/.local/state/3x-ui-oneclick/backups/<时间>-<pid>'
  [ -d "$BACKUP/fs" ] || exit 1
  systemctl stop x-ui || exit 1
  rm -rf /usr/local/x-ui /etc/x-ui /var/log/x-ui || exit 1
  # 只复制明确的实例子路径，绝不把整个 fs 镜像复制到 /。
  for path in /usr/local/x-ui /etc/x-ui /var/log/x-ui \
      /usr/bin/x-ui /usr/local/bin/x-ui /etc/default/x-ui \
      /etc/sysconfig/x-ui /etc/conf.d/x-ui \
      /etc/systemd/system/x-ui.service /etc/systemd/system/x-ui.service.d \
      /etc/init.d/x-ui; do
      src="$BACKUP/fs$path"
      if [ -e "$src" ] || [ -L "$src" ]; then
          mkdir -p -- "${path%/*}" || exit 1
          cp -a -- "$src" "${path%/*}/" || exit 1
      fi
  done
  if [ -f "$BACKUP/crontab.root" ]; then
      crontab "$BACKUP/crontab.root" || exit 1
  fi
  systemctl daemon-reload || exit 1
  systemctl start x-ui
  ```
  恢复出错立即停止，不要启动服务；库内单元、自启链接、维护单元及证书路径须按清单逐项恢复，不能复制系统父目录；共享 jail.conf/jail.local 仅合并本实例段，不能整文件覆盖其他业务配置。若旧实例只使用 OpenRC，请相应替换为 `rc-service x-ui restart`。恢复旧数据库前建议再次备份当前状态。
- 另外，官方安装器会在 `/etc/x-ui/install-result.env`（mode 600）记录本次安装凭据/Token；脚本不打印其内容，请限制该文件访问。

### 历史验证记录与当前边界

以下为**历史记录**，不是当前设备实时状态：

- 时间：2026-12-31 15:01—16:23（+08:00）；对象：Debian 12 x86_64 测试 VPS（阿里云 `ap-northeast-1`）；代码：`ca9cf4e`（含此前 `546d622`）。
- 来源：旧 README 与 worker 交接转述，缺少仓库内可追溯的原始采集文件；其声明包括多次重装 exit 0、服务 active、8080 通配监听、本机/公网地址 HTTP 200、CSRF 会话登录成功与部分外部节点 HTTP 200；这些声明均未在本轮复核，不能视作验收通过。
- 该历史验证由旧 worker 使用 plink 完成，不满足现行“项目 Python + 私有凭据”管理连接要求，仅作为历史证据；未在本轮重新连接该 VPS，也不代表当前设备仍处于该状态。
- 本轮（预检/备份/归属清理/认证校验/脱敏/文档修复）仅在 Windows Git Bash 通过隔离/模拟回归验证，**未**在真实 Linux、RHEL、Alpine/OpenRC 上运行生产安装器；本分支改动在独立审核通过并由协调者发布前，raw `main` 仍可能指向旧提交。

### 外部访问排错

安装成功不等于云侧一定放行或客户端网络可达。外部打不开时按顺序检查：

1. **云安全组 / 云防火墙**：在云控制台确认实例入方向放行 **TCP 8080**（0.0.0.0/0 或你的来源 IP）。本脚本无法修改云安全组；即使本机 curl 200，云安全组仍可能拦截特定来源 IP。
2. **确认面板在监听通配地址且属于本次 x-ui**：
   ```bash
   ss -ltnp | grep ':8080'
   # 应为 *:8080、0.0.0.0:8080 或 [::]:8080，且 PID/Program 为 x-ui；
   # 指定单网卡（如 192.0.2.1:8080）或 127.0.0.1:8080 均不能被当作“所有网卡”。
   /usr/local/x-ui/x-ui setting -show        # port: 8080 / webBasePath: /jing/
   /usr/local/x-ui/x-ui setting -getListen   # listenIP 应为空（表示所有网卡）
   ```
3. **本机与公网分流对比**：
   ```bash
   curl -I http://127.0.0.1:8080/jing/
   curl -I http://<公网IP>:8080/jing/
   ```
   本机 200 只证明面板活着；需再从外部机器 `curl -v http://<公网IP>:8080/jing/`。部分云主机不支持 NAT 回环，本机访问自身公网 IP 失败不代表外部不可达（脚本此时只告警不失败）。
4. **本机防火墙 / nftables**：
   ```bash
   command -v ufw >/dev/null && ufw status
   command -v firewall-cmd >/dev/null && firewall-cmd --list-all
   command -v iptables >/dev/null && iptables -S
   command -v ip6tables >/dev/null && ip6tables -S
   command -v nft >/dev/null && nft list ruleset
   ```
   重点看 INPUT 链是否有默认 `drop`/`reject` 且未放行 `dport 8080`；若使用 nftables 请手动在 input 链放行 TCP 8080。脚本对 ufw/firewalld/iptables/ip6tables 的处理结果、持久化机制与重启验证状态会在结尾分别报告；未重启验证前不要假定重启后仍生效。
5. **Bad Gateway 与连接超时的区别**：
   - **连接超时**：通常是对端网络不可达、云安全组未放行、或客户端/本地网络到该 IP 被阻断（可同时测试 22 端口对比，并用外部多节点探测确认）。
   - **Bad Gateway / 502**：通常来自浏览器/系统代理、Clash/v2ray 等代理客户端、或前置 nginx/Caddy/网关，而不是 3x-ui 面板本身。检查浏览器代理设置，并在 VPS 上确认没有 nginx/caddy 占用 80/443 或反代到不存在的后端：
     ```bash
     ss -ltnp | grep -E ':(80|443)\s'
     ```
6. **面板未运行**：`systemctl status x-ui --no-pager`、`journalctl -u x-ui -n 50 --no-pager` 查看日志；面板日志应出现 `Web server running HTTP on [::]:8080`。OpenRC 环境使用 `rc-service x-ui status`。
7. **认证失败**：若脚本报 `AUTH_FAILED`，检查 `/etc/x-ui/install-result.env` 权限与 `/etc/x-ui/x-ui.db` 是否被其他程序/数据库环境覆盖；服务环境应为 `XUI_DB_TYPE=sqlite` 且不含 `XUI_DB_DSN`。不要重复暴力尝试登录（面板有 5 次失败锁定 15 分钟策略）。

### 已知限制

- 面板以 HTTP 明文提供，固定 `admin/admin` 为需求配置且较弱；公网长期使用请自行配置 TLS 反向代理或改强密码。
- 云安全组、外部 DNS/网络、NAT 回环无法由脚本控制。
- nftables 未知规则不自动修改，仅检测默认 DROP 并提示；防火墙持久化与重启后可用性未验证。
- 真实 Linux 各发行版（尤其 RHEL `/etc/sysconfig/x-ui`、Alpine/OpenRC）的完整端到端安装本轮未实测，只完成隔离模拟回归；后续上游 `install.sh` 或 CLI 行为变化可能影响兼容性。

## sing-box 自动生成的协议

安装完成后自动生成以下 7 种协议配置：

| # | 协议 | 传输 | 加密 | 说明 |
|---|------|------|------|------|
| 1 | VLESS-REALITY | TCP | REALITY | 伪装 TLS 握手，随机 SNI |
| 2 | Trojan | TCP | 自签 TLS | 自动生成 TLS 证书 |
| 3 | Hysteria2 | UDP (QUIC) | 自签 TLS | 基于 QUIC，低延迟高速 |
| 4 | VMess-TCP | TCP | 无 | 经典 VMess 协议 |
| 5 | VLESS-TCP | TCP | 无 | 轻量 VLESS |
| 6 | Shadowsocks | TCP | chacha20-ietf-poly1305 | 传统加密代理 |
| 7 | SOCKS5 | TCP | 无 | 通用 SOCKS 代理 |

### 手动添加更多协议

```bash
sing-box add reality          # VLESS-REALITY
sing-box add trojan           # Trojan
sing-box add hy2              # Hysteria2
sing-box add tcp              # VMess-TCP
sing-box add vtcp             # VLESS-TCP
sing-box add ss               # Shadowsocks
sing-box add socks            # SOCKS5
sing-box add tuic             # TUIC
sing-box add anytls           # AnyTLS
sing-box add vmess-ws-tls     # VMess-WS-TLS
sing-box add vless-ws-tls     # VLESS-WS-TLS
sing-box add trojan-ws-tls    # Trojan-WS-TLS
```

## DNS 配置

默认 DNS: `1.1.1.1` (Cloudflare)

| 命令 | DNS | 说明 |
|------|-----|------|
| `sing-box dns 11` | `1.1.1.1` | Cloudflare |
| `sing-box dns 88` | `8.8.8.8` | Google |
| `sing-box dns google` | `h3://dns.google/dns-query` | Google DoH3 |
| `sing-box dns cloudflare` | `h3://cloudflare-dns.com/dns-query` | Cloudflare DoH3 |
| `sing-box dns set <地址>` | 自定义 | 任意 DNS |
| `sing-box dns none` | 关闭 | 不使用 DNS |

## 管理命令

```bash
sing-box info          # 查看配置信息
sing-box url           # 查看所有节点链接
sing-box add <协议>    # 添加协议
sing-box del <名称>    # 删除配置
sing-box change        # 修改配置
sing-box dns           # 切换 DNS
sing-box start         # 启动
sing-box stop          # 停止
sing-box restart       # 重启
sing-box status        # 运行状态
sing-box log           # 查看日志
sing-box update        # 更新内核
sing-box update.sh     # 更新脚本
sing-box reinstall     # 重新安装
sing-box uninstall     # 卸载
sing-box bbr           # 启用 BBR
sing-box help          # 帮助
```

快捷命令: `sb`（等同于 `sing-box`）

## IP 检测顺序

脚本安装时自动按以下顺序检测公网 IP：

1. **本地网卡** — `ip addr` 获取 IPv4 / IPv6（过滤内网地址）
2. **云平台 metadata** — 华为云 / AWS / 腾讯云 / 阿里云 metadata API
3. **外部服务 (curl)** — cloudflare / ifconfig.me / ipify / ip.sb
4. **外部服务 (wget)** — ifconfig.me / ip.sb 兜底
5. **`-i` 参数** — 手动指定额外 IP

## 下载源

| 资源 | 来源 |
|------|------|
| 安装脚本 | `github.com/qq48674431/1v7-sing-box-3x-ui` |
| 脚本包 (code.tar.gz) 与脚本自更新 | `github.com/qq48674431/1v7-sing-box-3x-ui/releases` |
| sing-box 内核 | 官方 `github.com/SagerNet/sing-box/releases`，Linux amd64 / arm64 |
| jq（系统未安装时） | 官方 `github.com/jqlang/jq/releases`，Linux amd64 / arm64；Alpine 优先使用系统包 |

内核和 jq 优先查询 GitHub 最新稳定版；查询失败时分别回退到已核验资产存在的 `v1.14.13` 和 `jq-1.8.2`。`-v` 指定的内核版本直接从官方对应 Release 下载，不会被默认版本覆盖。

下载保持 HTTPS 证书校验；失败会显示 URL、HTTP 状态码（未收到 HTTP 响应时为 `000`）和 curl 退出码，并在安装文件落盘前退出。证书验证失败时请安装或更新系统的 `ca-certificates`，不要跳过证书校验。依赖安装会先于下载完成，空文件和损坏的 tar.gz 不会进入安装阶段。

## 致谢

- [233boy/sing-box](https://github.com/233boy/sing-box) — 原版脚本
- [SagerNet/sing-box](https://github.com/SagerNet/sing-box) — sing-box 核心
