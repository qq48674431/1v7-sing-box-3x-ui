# 1v7-sing-box 一键安装：步骤与流程

> **目录重构与修复更新说明**：仓库已更名为 `qq48674431/1v7-sing-box-3x-ui-L2` 并按项目拆分为 `sing-box/`、`3x-ui/`、`l2tp/`；当前推荐入口已迁至 `https://raw.githubusercontent.com/qq48674431/1v7-sing-box-3x-ui-L2/main/sing-box/install.sh`（根 `install.sh` 保留为兼容转发壳），且核心/jq 404 下载修复（`Ajing/fix-core-download@2ec9e19`）已合入 `main`。正文保留 2027-01-02 对 `ca9cf4e` 的静态盘点行号与历史实测证据，阅读时请结合当前目录 `sing-box/` 及 [sing-box/README.md](../README.md)。

## 1. 一句话定位与证据范围

`install.sh` 为 root 安装 sing-box 核心、管理脚本、七种默认入站及服务；按包管理器识别 Ubuntu/Debian、CentOS、SUSE、Alpine，接受 amd64/x86_64 与 aarch64/armv8，要求存在 systemctl 或 rc-service（`install.sh:34–76`）。
这是 Bash 脚本，不能用 POSIX sh 代替；这里只检查命令存在，未证明 init 正在运行（`install.sh:41–62,375–427`）。

- 来源：本地 `main@ca9cf4e` 的全部 Shell、README、Release 工作流；采集时间：2027-01-02（Asia/Shanghai）；已验证：静态读取。
- `git remote -v` 指向 `https://github.com/qq48674431/1v7-sing-box-3x-ui.git`；旧仓库 Release 地址实测跳转到该仓库，两个安装入口确在同一仓库。
- 下文行号固定对应 `ca9cf4e`；实现存在不等于业务通过。未连接设备、未执行安装器。
- 已读取 `Ajing/agents-md@52ef115:AGENTS.md`，该文件未带入本文分支。

## 2. 一键命令与当前可用性

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/qq48674431/sing-box/main/install.sh)
```

入口 HTTP 200，但**默认安装会在下载检查阶段失败**：`download core` 默认写死 `v1.13.11`，核心与 jq 从脚本仓库的 latest Release 下载（`install.sh:170–200`）。
来源：Windows curl.exe 的 `curl -fsSI -L` HTTP HEAD 与 GitHub Releases API；采集时间：2027-01-02 11:55–11:56 +08:00；已验证：以下网络响应，未验证真实 Linux 安装。

| 实际核对资源 | 跟随重定向后的结果 |
| --- | --- |
| 旧地址 `raw.githubusercontent.com/qq48674431/sing-box/main/install.sh` | HTTP 200，curl exit 0 |
| `sing-box-1.13.11-linux-amd64.tar.gz` | HTTP 404，curl exit 22 |
| `sing-box-1.13.11-linux-arm64.tar.gz` | HTTP 404，curl exit 22 |
| `jq-linux-amd64` | HTTP 404，curl exit 22 |
| `jq-linux-arm64` | HTTP 404，curl exit 22 |
| `code.tar.gz` | HTTP 200，curl exit 0 |
| 新仓库 `/releases/latest` API | tag `v1.16`，assets 数量 1，名称仅 `code.tar.gz` |

资产路径前缀均为 `https://github.com/qq48674431/sing-box/releases/latest/download/`；[Release 页面](https://github.com/qq48674431/1v7-sing-box-3x-ui/releases/tag/v1.16) 含源码归档，API 的 assets 不含自动源码归档。
已有 jq 会跳过 jq 下载，仍不能绕过核心 404；`-l` 只替代脚本包，`-v` 仍在同一 latest 路径查找资产（`install.sh:174–187,401–406,493–511`）。
`-f` 可提供本地核心归档；配合 `-l` 与系统已装 jq 可绕开上述下载项，但本次没有验证这条安装路径（`install.sh:466–504`）。
`bash <(curl ...)` 的下载失败不保证成为外层 Bash 的失败退出码；自动化需显式下载、非空检查和 `bash -n`，再在获授权后执行。

## 3. 按实际执行顺序拆解

1. **环境门槛**：顶层先检查 root、包管理器、init 命令和 CPU，再调用 `main`；不支持即 `err` exit 1，无系统配置回滚需求（`install.sh:26–76,642–643`）。
2. **已有安装与参数**：`main` 先按四个路径组合拒绝已有完整安装，再 `pass_args`；缺参、文件错误或 `-f/-v` 冲突退出，未知参数转帮助并 exit 0；此时不清空原配置（`install.sh:375–427,443–451`）。
3. **准备与依赖**：创建临时目录，复制 `-f` 文件或标记 `-l`，尝试启用系统 NTP；Alpine 同步 apk，其他系统后台 `install_pkg`；依赖失败由后续标志文件检查发现；包安装/NTP 不自动撤销（`install.sh:141–168,463–491`）。
4. **下载与主 IP**：后台 `download core/sh/jq`，同时内联 `get_ip` 依次查网卡 IPv4、metadata、curl 外部服务、wget 兜底；没装 wget 时先等依赖再补下载；`check_status` 缺标志则删临时目录并 exit 1，已装包不回滚（`install.sh:171–248,329–372,493–511`）。
5. **安装前复核**：`-f` 归档试解压并确认包含核心，再要求主 `ip` 非空；失败删临时目录退出；`-i` 尚未被并入数组，不能单独救活主 IP 获取失败（`install.sh:513–531`）。
6. **落盘与入口**：解压/复制脚本与核心，追加 root aliases，覆盖软链接，按需装 `/usr/bin/jq` 并 chmod，创建日志目录；没有统一严格模式和逐项返回码检查，失败可留下部分安装；只能人工按备份恢复（`install.sh:533–567`）。
7. **服务注册与证书**：`load systemd.sh` → `install_service` 写服务并启用；此时配置尚未生成；再加载 `core.sh`，生成自签 TLS 文件；错误未被统一拦截，服务和文件无自动回滚（`install.sh:572–591`；`src/systemd.sh:5–122`）。
8. **汇总 IP**：内联 `get_all_ips` 加 IPv6 与 `-i` 并去重/过滤部分私网；不查国家，不验证 IP 归属、路由或业务；异常不构成完整硬失败；只在内存中汇总（`install.sh:204–209,250–264,593–599`）。
9. **批量配置**：`batch_add` 清理跨协议变量后调用 `add` → `create server` → `info` 收集 URL；首条创建 `config.json`，默认 `dns:{}`；七次调用依次为 reality、trojan、hy2、tcp、vtcp、ss、socks，**没有 tuic**（`install.sh:269–286,601–629`；`src/core.sh:317–394,789–1087`）。
   `add` 的显式参数错误会退出；写文件/jq 失败缺少统一门槛，可能留下不完整文件；没有自动恢复旧配置（`src/core.sh:937–993,1083–1087`）。
10. **重启与链接**：`manage restart` 后 `show_batch_links` 为各 IP 替换 URL、单独处理 VMess base64，再删临时目录退出；没有全协议连通性、认证或完整 JSON 汇总验收，显示链接不证明服务可用（`install.sh:289–327,631–639`；`src/core.sh:724–785`）。

注意：`load core.sh` 会以模块中的 `get_ip` 覆盖同名内联函数；此时主 IP 已由第 4 步设置，模块函数遇到已有 ip 返回；独立 `src/ip_detect.sh` 并未被安装主流程加载（`install.sh:100–102,580,594`；`src/core.sh:134–140`）。

## 4. 主流程图

```mermaid
flowchart TD
    A[顶层 root / 包管理器 / init / 架构检查] --> B{门槛通过且未完整安装?}
    B -->|否| E[err 退出 1]
    B -->|是| C[pass_args]
    C -->|帮助或未知参数| H[帮助退出 0]
    C -->|缺参或冲突| E
    C --> D[临时目录 / NTP / 依赖安装]
    D --> F[下载核心、脚本、jq / 获取主 IP]
    F --> G{check_status / 本地归档 / 主 IP 通过?}
    G -->|否| X[删临时目录退出 1 / 不回滚已装包]
    G -->|是| I[落盘 / aliases / 软链接]
    I --> J[注册服务 / 自签证书 / 多 IP 汇总]
    J --> K[七协议 batch_add / 首条写 config.json]
    K -->|显式校验失败| E
    K --> L[manage restart / 多 IP 链接 / 清理临时目录]
    I -. 未统一检查写入失败 .-> R[可能残留部分安装 / 人工恢复]
    J -. 服务错误未统一阻断 .-> R
    L --> U[结束 / 真实业务仍未验证]
```

图中入口与退出依据为 `install.sh:34–62,375–451,430–440,463–639`；服务检测依据为 `src/core.sh:773–785`。

## 5. 参数、CLI 与交互菜单

安装参数由 `pass_args` 解析（`install.sh:375–427`）；管理入口由 `sing-box.sh:3–6` 加载 init 并分派 `src/core.sh:1678–1840`。`sb` 是同目标软链接（`install.sh:557–558`）。

| 安装参数 | 含义与限制 |
| --- | --- |
| `-f / --core-file <path>` | 本地核心 tar.gz；必须是常规文件；不能同时 `-v` |
| `-l / --local-install` | 从 PWD 复制脚本；要求 `src/core.sh`、`sing-box.sh` 存在 |
| `-p / --proxy <addr>` | 给 `_wget` 设置 https_proxy；不是全部探测流量的统一代理 |
| `-v / --core-version <ver>` | 格式化为 v 前缀；默认下载函数使用 v1.13.11 |
| `-i / --extra-ips <list>` | 逗号分隔 IP；后期才并入数组，无完整格式/归属验证 |
| `-h / --help` | 显示帮助退出；此前已运行环境和已有安装门槛 |

| 管理命令或菜单项 | 行为 / 代码行号（均为 `src/core.sh`） |
| --- | --- |
| 无参数 / `main` | 主菜单；`1609–1675,1814–1815` |
| `add`（别名 `a`） / 菜单 1 | 添加协议，可手动 `add tuic`；`789–1087,1616–1617` |
| `gen` | 生成并显示 JSON；入口初始化仍可能写系统；`340–344,1680–1683` |
| `no-auto-tls` | 添加时不自动配置 TLS；`932–935,1680–1683` |
| `change`（`c/config`） / 菜单 2 | 修改单条配置；`399–652,1619–1620` |
| `full` | 更改多个参数；`404–406,477–478,1825–1836` |
| `new` | 更换协议；`407–409,480–483,1825–1836` |
| `port` | 改端口；`410–412,485–504,1825–1836` |
| `host` | 改域名；`413–415,506–513,1825–1836` |
| `path` | 改路径；`416–418,514–520,1825–1836` |
| `passwd`（`pass/password`） | 改密码；`419–421,522–537,1825–1836` |
| `id`（`uuid`） | 改 UUID；`422–424,539–545,1825–1836` |
| `method`（`ssm/ss-method/ss_method`） | 改 SS 加密；`425–427,547–556,1825–1836` |
| `dda`（`door-addr/door_addr`） | 改目标地址；`428–430,558–564,1825–1836` |
| `ddp`（`door-port/door_port`） | 改目标端口；`431–433,566–574,1825–1836` |
| `key`（`publickey/privatekey`） | 改 REALITY 密钥；`434–436,576–612,1825–1836` |
| `sni`（`servername/servernames`） | 改 serverName；`437–439,615–625,1825–1836` |
| `web`（`proxy-site`） | 改伪装站；`440–442,627–643,1825–1836` |
| `info`（`i`） / 菜单 3 | 显示配置及敏感链接；`1368–1515,1622–1623` |
| `del`（`d/rm`） / 菜单 4 | 删除；CLI 无确认，菜单先 pause；`655–688,1625–1626` |
| `ddel`（`dd`） | 批量删除，不做备份；`1707–1739` |
| `start/stop/restart`（重启别名 `r`） / 菜单 5 | 管理 sing-box；可带 caddy；`724–785,1628–1631,1800–1802` |
| `status`（`s`） | 初始化时的进程匹配结果；`1796–1798` |
| `update`（`u/up`） / 菜单 6 | 更新 core/sh/caddy，可指定版本；`1560–1605,1783–1791` |
| `update.sh`（`U`） | 更新脚本；来源受 init 的 author 影响；`1787–1791` |
| `uninstall`（`un`） / 菜单 7 | 停服删目录；可同时删 Caddy；`691–720,1639–1640` |
| `help`（`h/--help`） / 菜单 8 | 帮助；命令之前已执行 init；`1642–1645,1821–1823` |
| 菜单 9 | 子菜单：BBR、日志、测试运行、重装、DNS；`1647–1667` |
| 菜单 10 | 关于；`1670–1672` |
| `bbr` | 改 sysctl，非安装期自动执行；`1694–1696` |
| `dns` | 预设/自定义/关闭 DNS 并重启；`1741–1743`，`src/dns.sh:1–82` |
| `log` | 读取或改日志等级；none/del 会删日志；`1773–1775`，`src/log.sh:12–43` |
| `url` | 输出选定节点 URL；不重现安装时的全部 IP 批量输出；`1528–1555,1777–1778` |
| `qr` | 选定节点二维码及外部生成页面链接；`1528–1555,1777–1778` |
| `reinstall` | 先卸载，再执行保存的安装器内容；`1323–1326,1807–1808` |
| `import`（`in`） | 导入旧 xray/v2ray 并删除成功导入的源文件；`1770–1771`，`src/import.sh:50–75` |
| `fix` | 按完整参数重建选定配置；`1709–1715` |
| `fix-all` | 遍历重建配置并重启；`1717–1739` |
| `fix-config.json` | 重写主配置；`1750–1751` |
| `fix-caddyfile` | 重写 Caddy 主配置并重启；`1753–1760` |
| `debug` | 输出配置调试字段，需脱敏；`1745–1748` |
| `test`（`t`） | 尝试启动/运行核心，非只读；`1328–1362,1804–1805` |
| `ip` | 调模块 get_ip 返回主 IP；`1766–1768` |
| `get-port` | 随机找可用端口；`143–152,1810–1812` |
| `ss2022`（`ssss`） | 生成 SS2022 密码；`1299–1304,1793–1794` |
| `version`（`v/ver`） | 显示核心/脚本版本；`1817–1819` |
| `bin/pbk/check/completion/format/generate/geoip/geosite/merge/rule-set/run/tools` | 透传核心；pbk 转 generate reality-keypair；`1685–1691` |

## 6. 系统资源与破坏性边界

| 路径或资源 | 新增、修改、删除与恢复边界 |
| --- | --- |
| `/etc/sing-box/sh/`、`bin/`、`conf/*.json`、`config.json` | 安装落盘；主 JSON 可覆盖，残缺安装不先清空；卸载递归删除，**破坏性**；`install.sh:533–591`、`src/core.sh:317–394,700` |
| `bin/tls.cer`、`bin/tls.key` | 缺文件时生成；含私钥，不应进入文档/日志；`install.sh:582–590` |
| `/var/log/sing-box/` | 安装创建；log none/del 与卸载删除，**破坏性**；`install.sh:566–567`、`src/log.sh:21–30` |
| `/usr/local/bin/sing-box`、`/usr/local/bin/sb`、按需 `/usr/bin/jq` | 软链接/二进制可能覆盖同名对象，**破坏性**；卸载不删 jq；`install.sh:557–564`、`src/core.sh:700` |
| `/root/.bashrc` | 追加两条 alias；卸载按含 sing-box 的整行删除，可能误删其他行，**破坏性**；`install.sh:553–554`、`src/core.sh:706` |
| `/lib/systemd/system/sing-box.service` 或 `/etc/init.d/sing-box` | 写入覆盖并 enable/rc-update；卸载删除，**破坏性**；`src/systemd.sh:13–38,68–95,121`、`src/core.sh:698–705` |
| 系统软件包、NTP、临时目录 | 装依赖/尝试启用 NTP；结束删 tmpdir，不回滚包/NTP；`install.sh:141–168,430–440,476–491` |
| `/etc/caddy/`、`/usr/local/bin/caddy`、Caddy 服务 | 仅手动添加相关 TLS 配置等路径触发；会覆盖配置/安装服务，可卸载删除，**破坏性**；`src/core.sh:1003–1022,1314–1320,708–715`、`src/caddy.sh:1–57` |
| `/etc/sysctl.conf` | 仅手动 BBR 删除既有两类参数行再追加并 sysctl -p，**破坏性**；`src/bbr.sh:1–20` |
| 旧 `/etc/xray/conf`、`/etc/v2ray/conf` | 仅 import 读取、停/启旧服务并删成功导入源文件，**破坏性**；`src/import.sh:1–79` |
| 防火墙 / cron | 默认安装及所读 src 没有新增放行规则或 cron 的实现；服务 after firewall 不代表放行；`install.sh:443–639`、`src/systemd.sh:90–93` |

所有删除/覆盖均无通用自动回滚；安装也没有单设备备份阶段（`install.sh:443–639`）。
管理命令加载 init 时可先写证书、修复并重启 Caddy，不能用 `sing-box help` 代替只读检查（`src/init.sh:107–148`）。
更新脚本来源仍设为 `233boy/sing-box`，与安装期 `qq48674431/sing-box` 不同，不能假定更新保留本仓库定制（`src/init.sh:3,86`；`src/download.sh:46–52`）。

## 7. 八项需求逐条对照

✅ 表示完整静态实现；⚠️ 表示部分实现或有阻断；❌ 表示该自动安装需求没有实现。均不代表 Linux 业务实测。

| # | 需求 | 判定 | 代码依据与缺口 |
| --- | --- | --- | --- |
| 1 | 清空原有配置 | ❌ | 已安装时直接退出；残缺目录不先清空；手动 reinstall 先卸载不是默认行为；`install.sh:446–448,533–550`、`src/core.sh:1323–1326` |
| 2 | 自定义备注 | ❌ | 参数没有 remark；文件名由协议+端口/域名决定，URL fragment 或 VMess ps 固定拼接；`install.sh:375–427`、`src/core.sh:325–332,1379–1484` |
| 3 | 查询公网 IP 与国家 | ⚠️ | 有 IP 检测，无国家字段或国家查询；外部响应/额外 IP 校验不足；`install.sh:204–264` |
| 4 | 按国家配置 DNS | ❌ | 初始 DNS 为 `{}`；仅有手动预设/自定义，无国家映射；`src/core.sh:381–392`、`src/dns.sh:1–82` |
| 5 | 安装 sing-box | ⚠️ | 下载/落盘/服务实现存在，但默认核心资产实测 404；`install.sh:174–175,533–575`、第 2 节响应证据 |
| 6 | 自动生成 REALITY/Trojan/Hy2/TUIC/VLESS/SS/SOCKS5 | ⚠️ | 自动七种中用 VMess 代替 TUIC；TUIC 仅可手动 add；`install.sh:607–627`、`src/core.sh:811–812,1178–1183,1441–1446` |
| 7 | 多 IP 每个 IP 的完整链接 | ⚠️ | 对已收集 URL 逐 IP 替换，处理 VMess base64；未验证完整七协议集合和可达性，IPv4 主地址换 IPv6 时非 VMess URL 缺方括号风险；`install.sh:289–327`、`src/core.sh:1379–1484` |
| 8 | 开启 BBR | ⚠️ | 只在手动 CLI/菜单加载 bbr.sh；安装主流程不调用，sysctl -p 失败仍打印成功；`src/core.sh:1647–1652,1694–1696`、`src/bbr.sh:1–20` |

## 8. 下一步改造计划（仅计划，未改脚本）

- [ ] P0 / #5：改 `install.sh:download` 的 core/jq 源及 `.github/workflows/release.yml:25–31` 资产契约，固定版本/架构与校验值；验证 amd64/arm64 URL、归档结构及坏包失败退出，避免把所有版本映射到 latest。
- [ ] P0 / #1：改 `main` 已安装分支与 `get reinstall`，先预检、单设备私有备份，再经显式破坏性授权清理限定配置范围；验证未授权不删、备份失败不删、中途失败可人工恢复。
- [ ] P0 / #5、#6：在 `main`/`batch_add`/`create server` 检查每次写入与返回码，最后运行核心 check、服务 active/enabled 和协议认证验收；用隔离故障注入验证缺 jq、坏 JSON、重启失败均非零且不打印成功。
- [ ] P1 / #6：将 `main:607–627` 的默认协议集合按需求加入 TUIC，明确 VMess 保留为可选还是额外协议；隔离检查七类必需 inbound、证书引用和 URL 各齐一份，再经授权实测 UDP 协议。
- [ ] P1 / #2：在 `pass_args` 加备注字段，在 `info` 的 fragment/VMess ps 统一编码；备注与文件名/密钥分离；验证中文、空格、井号和 shell 元字符不会破坏 JSON/URI 或执行命令。
- [ ] P1 / #3：改内联 `get_ip/get_all_ips/_add_ip`，严格校验地址并查询主 IP 国家代码，设置超时及明确 unknown；验证非法响应、IPv6、多 NAT IP、国家服务失败均不伪造国家。
- [ ] P1 / #4：在 `create config.json` 后按已验证国家代码映射 DNS，并复用 `dns_set` 版本适配；未知国家采用显式默认，保留用户选择；离线检查新旧核心 schema 与映射、失败路径。
- [ ] P1 / #7：改 `_replace_ip_in_url/show_batch_links` 为结构化设置 URI host 或 VMess add，统一 IPv6 方括号与备注编码，保存脱敏清单；验证 IPv4↔IPv6、重复/非法 IP、每 IP 必需协议数与解析后的 host。
- [ ] P2 / #8：在安装收尾调用受控 BBR 检查；改 `_try_enable_bbr/_open_bbr` 先备份、检测内核能力、检查 sysctl 返回码并读回；验证支持/不支持内核、加载失败、恢复原参数与重启持久化。

## 9. 验证方式与未验证面

2027-01-02 本次已在 Windows Git Bash 5.3.20 **仅解析**以下 14 个当前脚本，`bash -n` 全通过；未 source 或执行它们。

```bash
for script in install.sh install-3x-ui.sh sing-box/install.sh sing-box/sing-box.sh 3x-ui/install-3x-ui.sh sing-box/src/*.sh; do
    bash -n "$script" || exit 1
done
git diff --check
git diff --cached --check
```

本次两项 diff 检查通过；不构成运行回归。工作流仅 push 打包并发布 code.tar.gz，没有实际测试步骤（`.github/workflows/release.yml:3,20–31`）。
真实 Linux Debian/Ubuntu/RHEL/Alpine、systemd/OpenRC、POSIX 权限/SELinux、真实防火墙、外网业务访问与重启持久化均未实测。
IP 候选发现、进程名匹配、HTTP 下载成功均不能替代代理握手、DNS 查询及双向业务验证。

## 10. 安全红线

未经用户明确授权，禁止在真实 VPS/本机 Linux 执行安装器、连接真实设备、push、发布、部署、切换线路或执行删除/重装等破坏性操作。
示例一键命令仅用于说明入口；不得直接执行来验证文档。不得把真实 IP、节点链接、密码、私钥、Cookie 或 token 写入文档、报告、Git 或聊天。
