# 3x-ui 自定义一键安装：步骤与流程

> **目录重构与合并更新说明**：仓库已更名为 `qq48674431/1v7-sing-box-3x-ui-L2` 并按项目拆分为 `sing-box/`、`3x-ui/`、`l2tp/`；修复版（`Ajing/3xui-oneclick-install@8c706f8`）已合入 `main` 并迁至 `3x-ui/install-3x-ui.sh`（根 `install-3x-ui.sh` 保留为兼容转发壳）。当前推荐入口为 `https://raw.githubusercontent.com/qq48674431/1v7-sing-box-3x-ui-L2/main/3x-ui/install-3x-ui.sh`，使用说明见 [3x-ui/README.md](../README.md)。正文保留 2027-01-02 静态盘点时的 `R`/`M` 对照与历史记录。

## 1. 一句话定位与版本边界

这是以 root 运行的 Bash 重装包装器：预检并备份旧实例，再清空旧 x-ui 数据、执行官方安装器、固定 HTTP 面板配置，验证服务和一次登录会话（修复版 `install-3x-ui.sh:1309–1338`）。

**本文以 `Ajing/3xui-oneclick-install@8c706f8` 修复版为准，该分支尚未合并入 main。**
本文约定 `R:行号` = `git show Ajing/3xui-oneclick-install:install-3x-ui.sh`，共 1338 行；`M:行号` = `main@ca9cf4e:install-3x-ui.sh`，共 360 行。
可从[修复版源文件](https://github.com/qq48674431/1v7-sing-box-3x-ui-L2/blob/8c706f8/install-3x-ui.sh)核对 R 行号；本文编写时只新增文档，未合并或复制修复脚本（后续合并与路径迁移见文首说明）。

- 来源：本地 Git、README、两版脚本及 Release 工作流；采集时间：2027-01-02（Asia/Shanghai）；已验证：静态读取及分支祖先关系，未验证真实主机状态。
- `git remote -v` 指向 `https://github.com/qq48674431/1v7-sing-box-3x-ui.git`；`git merge-base --is-ancestor Ajing/3xui-oneclick-install main` 返回 1。
- main 没有 AGENTS.md，已读取 `Ajing/agents-md@52ef115:AGENTS.md`；该分支改动没有带入本次提交。

R 预检接受的系统（`R:133–171`）是白名单，不能当成真实安装成功矩阵：

| 发行版 ID | 预检要求包管理器 |
| --- | --- |
| ubuntu / debian / armbian | apt-get |
| fedora / amzn / virtuozzo / rhel / almalinux / rocky / ol / centos | dnf 或 yum |
| arch / manjaro / parch | pacman |
| opensuse-tumbleweed / opensuse-leap | zypper |
| alpine | apk |

架构白名单：x86_64、amd64、i386、i686、aarch64、armv8*、armv7*、armv6*、armv5*、s390x（`R:163–170`）。
init 必须为实际 PID 1 是 systemd 且存在 systemctl，或 OpenRC softlevel 非空并有 rc-service/rc-update（`R:173–187`）。
包装器还要求 curl、timeout、mktemp 等工具和 `/proc`、ss 或 netstat；这里只检查，不自动安装这些前置工具（`R:189–205`）。
官方安装器动态拉取，具体发行版、架构、软件包和服务行为不在本仓库固定，本次未审计其下载时脚本体（`R:45,373–385,832–900`）。

## 2. 一键命令与当前可用性

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/qq48674431/1v7-sing-box-3x-ui/main/install-3x-ui.sh)
```

来源：curl.exe HTTP HEAD；采集时间：2027-01-02 11:55 +08:00；已验证：该 raw URL 返回 HTTP 200，curl exit 0；**未验证安装成功**。
URL 显式读取 main，因此目前取得的是 M，不能获得 R 的预检、私有备份和登录验收。R 需待单独审查合并后再对应此命令。
进程替换的下载错误不保证传递为外层 Bash 非零退出码；R 文件头给出“先下载、检查非空、bash -n、再执行”的受检入口（`R:5–15`）。本次没有执行任何入口。

| 差异 | main 的 M | 修复分支的 R |
| --- | --- | --- |
| 配置来源 | `PANEL_*` 可由环境覆盖；`M:19–22` | 固定值；设置任一 PANEL_* 即拒绝，哪怕值相同；`R:33–44,123–127` |
| 销毁顺序 | 先清空再下载，无备份；`M:73–155,357–360` | 预检下载、备份后才退役；`R:1315–1325` |
| 进程清理 | 按名称及路径 pkill；`M:89–94` | /proc 归属证据并复核后 TERM/KILL；`R:292–349,560–588` |
| 服务验收 | 监听端口与非回环、本机页面 2xx/部分 3xx；`M:243–324` | active/enabled、通配监听归属、HTTP 200、认证及受保护 API；`R:1071–1252` |
| 日志与凭据 | CLI 输出及结尾会显示口令；`M:166–185,346–350` | 过滤敏感日志行，结尾隐藏口令；`R:852–878,1294–1306` |
| 防火墙 | 可依次改多种工具并全局 save；`M:202–240` | 优先管理器或运行时 iptables/ip6tables；不全局 save；`R:965–1065` |

## 3. 修复版按实际执行顺序拆解

1. **主入口与固定值**：文件顶层记录 PANEL_* 覆盖尝试并赋固定值；直接执行才进入 `main`，启用 `set -euo pipefail`、退出清理及中断 trap；`check_fixed_config` 后检查 root，失败退出且不退役旧实例（`R:33–44,123–127,1309–1316,1336–1338`）。
2. **工具、平台、init**：`require_wrapper_dependencies` → `detect_platform` → `detect_init`；缺工具、不支持的平台或未运行受支持 init 则 exit 1；此阶段只读，无旧数据恢复需求（`R:133–205,1317–1319`）。
3. **端口归属**：`preflight_port_ownership` 查询 8080 的 PID；无 PID 或非旧实例进程则阻断，不杀其他业务；成功仅允许后续在备份后清理；只读（`R:231–370,1320`）。
4. **预下载官方安装器**：`preflight_download_official` 从固定官方 URL 下载到受限临时文件，检查非空与 `bash -n`；失败退出且 EXIT 清临时文件，不删旧数据；可逆（`R:102–117,373–385,1321`）。
5. **私有备份**：`create_private_backup` 镜像候选程序、配置、日志、单元、环境、证书、fail2ban 文件及 root crontab；任一必需复制/权限/读取失败阻止退役；已创建备份保留，无自动清理策略（`R:391–500,1323`）。
6. **退役旧实例**：`retire_old_instance` 再查端口，依次 `stop_old_services`、`kill_instance_processes`、`refresh_stopped_config_backup`、证书 cron/状态、fail2ban、旧文件/单元清理与 `verify_old_instance_removed`；停服后补采 SQLite/WAL，失败停止后续删除，但前面变化不自动回滚（`R:502–772,1324`）。
7. **执行官方安装**：`install_official_xui` → `run_official_installer_cmd` 清理冲突 XUI 环境，固定 SQLite、非交互与 HTTP；stdin 指向 /dev/null，timeout 1800 秒、TERM 后 30 秒 KILL；先捕获日志再过滤输出，失败保留退出码，124/137 警告超时；系统可能已部分修改，须人工恢复（`R:56,832–900,1325`）。
8. **统一数据库环境**：`ensure_service_sqlite_env` 按发行版改环境文件，清 DSN/目录覆盖并固定 SQLite，OpenRC 使用 export，chmod 600；写入或复核失败退出；修改可由私有备份人工恢复（`R:778–818,1326`）。
9. **固定面板设置**：`configure_panel` 用 `run_cli_setting` 隔离 CLI 环境，设置账户、口令、8080 与 `/jing/`，检查成功文案、`-show` 和 `-getListen`；非空监听地址尝试清空再读回，解析失败或仍非空硬退出；配置已改变，不自动回滚（`R:820–829,902–959,1327`）。
10. **本机防火墙**：`open_firewall_port` 优先活动 ufw，否则活动 firewalld，否则 iptables 并尽力 ip6tables；nft 仅查询提示；失败告警后继续，逐地址族报告，不以“提交规则”冒充重启后放行；撤销需人工核对新增规则（`R:965–1065,1328`）。
11. **服务与监听**：`restart_and_verify_service` 强制开机自启并重启，最多 20 次、每次间隔 1 秒等待 active 与通配监听；PID 必须 exe 路径及 inode 同属本次二进制，再核对进程 SQLite 环境；失败输出脱敏诊断并退出，不自动恢复旧服务（`R:57–58,326–335,1071–1169,1329`）。
12. **认证会话**：`verify_panel_auth` 依次要求登录页 200、CSRF 响应/Cookie、单次 POST login 成功、携 Cookie 访问 `panel/api/inbounds/list` 返回 200 且 success=true；失败为 `LOGIN_PAGE_FAILED/CSRF_FAILED/AUTH_FAILED/PROTECTED_RESOURCE_FAILED`，不重试密码；临时认证文件权限 600 并在退出时删除（`R:1180–1252,1330`）。
13. **公网自检与最终状态**：`verify_public_selfcheck` 查询公网地址并从本机 HTTP 自检；IP 获取失败或非 200 只警告；之后 `verify_final_service_state` 再校验服务/监听/环境，失败仍阻止成功摘要；此自检不是外部网络证明（`R:1172–1178,1254–1292,1331–1332`）。
14. **摘要与退出清理**：`print_summary` 打印地址、用户名、隐藏口令、验证状态及备份路径；EXIT trap 清临时脚本、日志、Cookie/载荷等，保留私有备份；不自动回滚（`R:109–117,1294–1306,1311,1333`）。

## 4. 修复版主流程图

```mermaid
flowchart TD
    A[固定值检查 / root / 工具 / 平台 / 运行中 init] --> B{预检通过?}
    B -->|否| E[非零退出 / 保留旧实例]
    B -->|是| C[8080 归属预检 / 官方脚本预下载与 bash -n]
    C -->|失败| E
    C --> D[单设备私有备份]
    D -->|失败| E
    D --> F[退役旧服务进程 / 停服后补采 / 清理文件与任务]
    F -->|失败| X[非零退出 / 保留备份 / 人工恢复]
    F --> G[官方安装 / SQLite 服务环境 / 固定面板配置]
    G -->|失败或超时| X
    G --> H[尽力放行本机防火墙 / 如实记录失败]
    H --> I[自启及重启 / active / 通配监听 PID / SQLite 环境]
    I -->|失败| X
    I --> J[登录页 / CSRF / Cookie / 一次认证 / 受保护 API]
    J -->|失败| X
    J --> K[公网地址自检]
    K -->|失败或跳过，仅警告| L[最终服务状态复核]
    K -->|HTTP 200| L
    L -->|失败| X
    L -->|通过| M[隐藏口令的摘要 / 退出清临时文件 / 保留备份]
```

顺序依据为 `R:1315–1333`；所有退出由 `R:78–94,109–117,1311–1313` 管理，均没有事务回滚。

## 5. 参数、CLI 与菜单边界

R 没有安装参数解析器，`main "$@"` 也不使用位置参数；**`-h/--help` 不能当帮助入口，会进入安装流程**（`R:1309–1338`）。

| 输入 / 命令 | 实际行为与依据 |
| --- | --- |
| `PANEL_PORT` | R 固定 8080；外部设置即拒绝；M 可覆盖；`R:33–44,123–127`、`M:19` |
| `PANEL_PATH` | R 固定 `/jing/`；外部设置即拒绝；M 可覆盖；`R:33–44,123–127`、`M:20` |
| `PANEL_USER` | R 固定测试账号，本文不抄录账号；覆盖即拒绝；`R:33–44,123–127` |
| `PANEL_PASS` | R 固定测试口令，本文不抄录口令；覆盖即拒绝；`R:33–44,123–127` |
| `-h/--help` 等位置参数 | 无帮助/子命令分派，参数被忽略；`R:1309–1338` |
| `ROOT_PREFIX` | 顶层置空，仅供隔离测试覆盖，不是部署参数；`R:47–48,66–68` |
| `/usr/local/x-ui/x-ui setting` | 包装器设置账户、口令、端口、路径；会修改数据库；`R:908–923` |
| `/usr/local/x-ui/x-ui setting -show` | 读回端口和路径；输出可能含敏感信息，不能直接粘贴；`R:925–928` |
| `/usr/local/x-ui/x-ui setting -getListen` | 必须可解析一条 listenIP，再确认空值；`R:930–955` |
| `/usr/local/x-ui/x-ui setting -listenIP ""` | 必要时清空监听地址并重读，属于写配置；`R:945–955` |
| `systemctl enable x-ui` | 注册自启并检查 enabled；`R:1103–1122` |
| `systemctl restart x-ui` | systemd 重启后验收；`R:1108–1148` |
| `rc-update add x-ui default` | OpenRC 自启注册并检查运行级；`R:1079–1084,1112–1114` |
| `rc-service x-ui restart` | OpenRC 重启后验收；`R:1115–1148` |
| 安装后的 `x-ui` 交互菜单 | 来自动态下载的官方脚本；本仓库未固定菜单实现，具体选项未确认，不照搬上游历史菜单；`R:373–385,832–900` |

## 6. 系统资源、删除范围与人工恢复

以下均为 R 的包装器可确认范围；官方脚本额外安装的软件、证书任务、文件及规则未确认，不把包装器清单冒充完整上游清单（`R:832–900`）。

| 资源 | 行为、破坏性与证据 |
| --- | --- |
| `/root/.local/state/3x-ui-oneclick/backups/<UTC>-<PID>/` | 新建单设备备份、`manifest.txt`、`fs/` 与可选 `crontab.root`；目录 700、清单/cron 600，镜像保留原权限；`R:391–500` |
| 备份下 `live-config`、`fs/etc/x-ui` | 停服后重采 SQLite/WAL，保留停服前镜像；不能把运行中副本单独当成一致性数据库保证；`R:502–515` |
| `/usr/local/x-ui`、`/etc/x-ui`、`/var/log/x-ui` | **破坏性**：备份后递归删除，旧数据库/配置不保留在活动路径；官方安装再创建；`R:711–714,880–900` |
| `/usr/bin/x-ui`、`/usr/local/bin/x-ui` | **破坏性**：清除旧 CLI 文件/链接；新 CLI 形态由官方决定；`R:716–721` |
| `/etc/default/x-ui`、`/etc/sysconfig/x-ui`、`/etc/conf.d/x-ui` | **破坏性**：旧文件均删除；按发行版重写其中一个为 SQLite，权限 600；`R:716–721,778–818` |
| `/etc/systemd/system/x-ui.service`、`/lib/systemd/system/x-ui.service`、`/usr/lib/systemd/system/x-ui.service` | **破坏性**：链接或内容有归属证据才删除；重载与本实例 reset-failed；`R:672–691,729–738` |
| `/etc/systemd/system/x-ui.service.d`、相关自启链接、`/etc/init.d/x-ui` | **破坏性**：专属 drop-in、匹配自启链接和 OpenRC 文件被清理；非所有路径均逐文件验证归属；`R:693–708` |
| `/etc/systemd/system/3x-ui-pg-maintenance.service` 与 `.timer` | **破坏性**：依归属证据停用/移除，仅重置已确认单元状态；`R:536–546,683–691,733–736` |
| `/usr/local/.x-ui-install-stage.*` | **破坏性**：先备份候选，再按限定父目录匹配删除；`R:474–476,723–726` |
| root crontab | **破坏性**：只删同时含 `# x-ui managed IP certificate` 和 `.xui-ip-ssl/renew-v1` 的行；不新增 cron；`R:590–606` |
| `/root/cert/ip/.xui-ip-ssl` 与 fullchain.pem/privkey.pem 链接 | **破坏性**：有 renew-v1 管理标记才删状态目录，仅删指向状态目录 current 的证书链接；不删共享 ACME；`R:608–624` |
| `/etc/fail2ban/{jail.d,filter.d,action.d}/3x-ipl.conf` | **破坏性**：匹配内容后删除专属文件并停止活动 jail；`R:641–663` |
| `/etc/fail2ban/jail.conf`、`jail.local` | **破坏性**：只移除 `[3x-ipl]` 节，不整文件删除；`R:626–639,664–668` |
| ufw/firewalld、iptables/ip6tables | 新增 TCP 8080 放行，扩大访问面；iptables 仅运行态、不自动全局持久化；`R:965–1021` |
| nftables 与云安全组 | nft 只查询，不自动重写；无修改云安全组实现；`R:1023–1054,1287–1290,1306` |
| `${TMPDIR:-/tmp}/3x-ui-*` | 创建 600 临时安装器/日志/认证文件等，退出删除；不保留到项目公共目录；`R:102–117,883,1201–1205` |

恢复不是脚本自动能力：失败时 `die/die_code` 仅给出备份位置，EXIT trap 仅清临时文件（`R:78–117`）。
人工恢复必须另行授权：先停新实例，逐一核对 manifest 与 `fs/` 的原相对路径，仅恢复本实例子路径；数据库使用停服后快照，必要时核对 `live-config`；再按原 init 恢复单元、自启和业务验证。
不要将整个 `fs/` 覆盖到 `/`，不要直接全量覆盖 crontab；应逐条核对本实例任务。main 的 README 没有 R 所指的完整私有备份恢复章节，不能把该提示当作现成恢复手册。

## 7. 已实现与未实现

✅ 仅指 R 有静态实现；⚠️ 为部分实现或限制；❌ 为未实现，均未声称真实安装通过。

| 能力 | 判定 | 依据与边界 |
| --- | --- | --- |
| 销毁前平台、init、工具、端口归属和下载预检 | ✅ | `R:123–385,1315–1321`；下载会写临时文件，“预检只读”仅指旧实例 |
| 单设备备份与停服后数据库补采 | ✅ | `R:425–515`；本机私有文件备份，无项目 ZIP |
| 旧数据清空与范围控制 | ⚠️ | `R:521–772`；进程有证据控制，固定数据路径/drop-in 仍递归删，不是任意文件的归属证明 |
| 固定面板配置、统一 SQLite | ✅ | `R:778–848,902–959`；不支持外部 PANEL_* 覆盖 |
| 本机服务、监听 PID、登录和受保护 API 验收 | ✅ | `R:1071–1252`；仅脚本实现，未在真实主机重放 |
| 日志和临时认证资料保护 | ⚠️ | `R:852–878,1201–1240,1300`；过滤基于文本模式，CLI setting 仍把口令作为进程参数传入（`R:908–912`） |
| 防火墙双栈、持久化与外部可达保证 | ⚠️ | `R:965–1065,1275–1292`；尽力处理，本机公网回环不等于外部访问，未重启验证 |
| 自动事务回滚 | ❌ | `R:78–117,1323–1333`；只保留备份，不自动还原已删内容或防火墙 |
| TLS/强凭据策略 | ❌ | 固定 HTTP 及测试凭据，默认禁用官方 SSL 模式；`R:41–44,847,1306` |
| 自动生成 sing-box 的八项需求 | 不适用 | R 安装的是 x-ui，不调用 install.sh 的七协议批量逻辑；`R:1309–1338` |

## 8. 下一步改造计划（仅计划，未改脚本）

- [ ] P0：针对 `retire_old_instance/remove_old_files_and_units` 固定目录递归删与 drop-in 范围补归属审查及路径拒绝规则；隔离验证伪造链接/混合配置不扩大删除，备份失败不继续。
- [ ] P0：给 `create_private_backup/die` 配套受检恢复清单，明确只还原实例子路径、停止写入后的 SQLite/WAL 一致性与 cron 合并；验证预下载失败、停服失败、官方超时的人工恢复演练，禁止整体覆盖系统目录。
- [ ] P0：审查 `configure_panel/run_cli_setting:908–912` 的 CLI 口令参数暴露；若官方支持安全文件/stdin 入口则切换，否则明确权限与残余边界；用隔离进程参数和日志采集验证不泄露凭据。
- [ ] P1：为 `redact_text_line/print_redacted_log` 建立隔离样本，覆盖多行 JSON、ANSI、无字段名敏感串、CLI 错误与部分写日志；验证失败退出码不丢失且敏感值不进入报告。
- [ ] P1：为 `open_firewall_port` 增加本次规则变更记录及明确的逐规则人工撤销方案，补 IPv6、ufw IPv6 配置与 firewalld reload 失败验收；不使用全局 save，授权后在各防火墙及重启场景复测。
- [ ] P1：在 `verify_public_selfcheck` 之外增加经授权的外部客户端登录/受保护 API 与双向链路验证，区分云安全组、NAT 回环、IPv4/IPv6；验证本机成功而外部失败不会被报告为外网通过。
- [ ] P2：经需求确认后调整 `check_fixed_config/configure_panel/run_official_installer_cmd` 的强凭据与 TLS 策略，替代固定测试配置；验证证书信任、跳转、认证及迁移兼容，不将该计划冒充已有功能。

## 9. 验证方式与未验证面

2027-01-02 本次在 Windows Git Bash 5.3.20 执行 `bash -n`，main 的 14 个 Shell 与 R 修复版均通过；`git diff --check` 和 `git diff --cached --check` 通过。

```bash
bash -n install-3x-ui.sh
bash -n 3x-ui/install-3x-ui.sh
git show Ajing/3xui-oneclick-install:install-3x-ui.sh | bash -n
for script in install.sh sing-box/install.sh sing-box/sing-box.sh sing-box/src/*.sh; do bash -n "$script" || exit 1; done
git diff --check
git diff --cached --check
```

只解析、不 source、不安装；没有运行隔离回归或真实安装。README 的历史 Debian 12 结果不是本次复测，更不能证明尚未合并的 R 通过。
真实 Linux Debian/Ubuntu/RHEL/Alpine、systemd/OpenRC、POSIX 权限/SELinux、真实防火墙、外网访问、重启持久化与完整人工恢复均未实测。
Release 工作流只在 push 时打包并发布 code.tar.gz，没有有效测试步骤（`.github/workflows/release.yml:3,20–31`）；本地提交不授权触发它。

## 10. 安全红线

未经用户明确授权，禁止在真实 VPS/本机 Linux 执行任何安装入口、连接真实设备、push、部署、发布及删除/重装等破坏性操作。
不得通过运行 `--help` 或 source 模块验证流程；不得把实际登录凭据、真实 IP、Cookie、token、私钥或未脱敏日志放入文档、报告、Git 或聊天。
