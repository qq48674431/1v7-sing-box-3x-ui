# L2TP 服务端一键安装：步骤与流程（设计）

## 1. 一句话定位与证据范围

为 root 提供 L2TP/IPsec VPN 服务端一键部署，目标为 Debian/Ubuntu、仍受维护的 RHEL 系（含 CentOS Stream）、Alpine，首批架构 x86_64/amd64 与 aarch64/arm64，分别适配运行中的 systemd/OpenRC。
**脚本尚未实现，本文件为设计文档**；目标平台不是已经通过的兼容清单，过期 CentOS、其他架构、容器/WSL 不默认支持。

- 来源：本地 `main@ca9cf4e` 的 `README.md`、`install-3x-ui.sh`，以及下述分支文件；采集时间：2027-01-02（Asia/Shanghai）；已验证：静态读取。
- 已读 `Ajing/flow-docs@2e115c5:docs/sing-box-install-flow.md`、`docs/3x-ui-install-flow.md`，保持十章、编号步骤、流程图、资源表和施工清单形式。
- 已读 `Ajing/agents-md@52ef115:AGENTS.md`；备份/脱敏/错误约定取自 `Ajing/3xui-oneclick-install@8c706f8:install-3x-ui.sh`，下称 R；它们均未合入本分支。
- 来源：下文链接的官方包索引、手册及平台说明；采集时间：2027-01-02（Asia/Shanghai）；已验证：网页资料核对；未验证：任何真实 Linux 或 VPN 业务。
- 根目录预期只保留三条安装入口；本文件放 `l2tp/docs/`，使文档随 L2TP 项目归属移动。本次不重构目录、不改 README、不新增或修改脚本。

## 2. 一键命令与当前可用性

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/qq48674431/1v7-sing-box-3x-ui-L2/main/l2tp/install-l2tp.sh)
```

仓库已更名为 `qq48674431/1v7-sing-box-3x-ui-L2` 并完成三目录重构（详见 [../../README.md](../../README.md)）；这是重构后预定入口，**尚无实现，不能据此安装**，本次未请求该脚本 URL，也未执行此命令。
调用端需预装 Bash、curl、CA 证书；Alpine 的 BusyBox `sh` 不能替代 Bash。后续自动化入口应先下载到受限临时文件，检查下载退出码、非空和 `bash -n`，再经授权运行。
进程替换中的 curl 失败不保证成为外层 Bash 的失败退出码；沿用 R 的受检入口原则，不将一行命令视为事务保证。

## 3. 方案选型、认证与固有限制

**推荐首版使用 strongSwan（starter/stroke 兼容接口）+ xl2tpd + ppp**：Debian/Ubuntu 与 Alpine 有发行版包，RHEL 系有 EPEL 候选，可用一套 strongSwan 配置语义缩小首版维护面。
这是带门槛的兼容方案：strongSwan 上游已弃用 `ipsec.conf`/`ipsec.secrets` 控制接口且不再默认构建；缺 starter/stroke 或 IKEv1 能力必须退出，不临时源码编译、不悄悄改用 swanctl。[上游配置说明](https://docs.strongswan.org/docs/latest/config/config.html)、[接口现状](https://docs.strongswan.org/docs/latest/howtos/introduction.html)。

| 平台与包管理器 | strongSwan 候选 | libreswan 候选与取舍 |
| --- | --- | --- |
| Debian / apt | `strongswan`、`strongswan-starter`、`xl2tpd`、`ppp`；确认依赖带入 `strongswan-charon`；[starter](https://packages.debian.org/trixie/strongswan-starter)、[xl2tpd](https://packages.debian.org/trixie/xl2tpd) | 有 `libreswan`，不是缺包；需要第二套配置/服务适配，首版不选；[包索引](https://packages.debian.org/trixie/libreswan) |
| Ubuntu / apt | `strongswan`、`strongswan-starter`、`xl2tpd`、`ppp`；[starter](https://packages.ubuntu.com/noble/strongswan-starter)、[xl2tpd](https://packages.ubuntu.com/noble/xl2tpd)、[PPP](https://packages.ubuntu.com/noble/amd64/ppp)；所查 noble 的 xl2tpd 亦在 universe，缺组件即阻断 | `libreswan` 位于所查 noble 的 universe；[包索引](https://packages.ubuntu.com/noble/net/libreswan)；不自动启用缺失组件 |
| RHEL 系 / dnf（旧版本 yum） | EPEL 的 `strongswan`、`xl2tpd`，另需 `ppp`；[strongSwan](https://packages.fedoraproject.org/pkgs/strongswan/strongswan/)、[xl2tpd](https://packages.fedoraproject.org/pkgs/xl2tpd/xl2tpd/)；仅使用已获准且已启用的仓库 | RHEL 原生提供 `libreswan`，原生集成优于 EPEL 方案；但首版不维持双后端；[RHEL 说明](https://docs.redhat.com/en/documentation/red_hat_enterprise_linux/9/epub/configuring_and_managing_networking/configuring-802-3-link-settings_configuring-and-managing-networking) |
| Alpine / apk | `strongswan`、`strongswan-openrc`、`xl2tpd`、`xl2tpd-openrc`、`ppp`；按依赖核对 `ppp-l2tp`；[strongSwan](https://pkgs.alpinelinux.org/package/v3.24/main/armhf/strongswan)、[xl2tpd](https://pkgs.alpinelinux.org/package/v3.24/main/aarch64/xl2tpd)、[PPP](https://pkgs.alpinelinux.org/package/v3.24/main/x86_64/ppp) | `libreswan` 在目标 Alpine 版本的包可用性**未确认 U1**；不得用其他分支包或混源替代 |

两个 IPsec 上游均仍发布版本/安全修复，不能把未选方案说成停止维护：[strongSwan 发布页](https://www.strongswan.org/)、[Libreswan 发布页](https://libreswan.org/)。
包索引仅证明所列发行版/架构有记录；RHEL 的 xl2tpd 索引显示维护者为 orphan，应评估补丁来源。所有目标组合的完整包、文件与服务矩阵**未确认 U1**，需逐版查询并在获授权的隔离 Linux 验证。
不选 Libreswan 的主要代价判断是跨 Alpine 的可用性不明、双模板和 IKEv1 策略分支增加维护量；不是认为其 RHEL 支持差。若 starter 被移除，须重新审议后端选择，不能继续宣称此设计可用。

认证分两层：IPsec PSK 认证机器/建立加密保护；PPP 用户名密码认证用户，默认要求 MS-CHAPv2；CHAP 仅作为明确选择的兼容模式，不自动降级，不启用 PAP/裸 L2TP。
预定支持多用户：共享站点 PSK、每人独立 PPP 密码及地址租约；不创建 Linux 登录账户。删用户只阻止新认证，已有会话须显式断开；共享 PSK 泄露需全员换钥。
PSK 默认由系统 CSPRNG 生成 32 随机字节的十六进制串，密码独立生成 24 随机字节的十六进制串；随机源失败即退出，无固定默认密码；客户端长度兼容属 U4。
MS-CHAPv2 存在已知安全弱点，不能脱离 IPsec 保护；不输出破解步骤。[微软安全公告](https://learn.microsoft.com/en-us/security-updates/securityadvisories/2012/2743314)。IKEv1 本身已被弃用，本方案仅满足旧客户端兼容需求。[RFC 9395](https://datatracker.ietf.org/doc/html/rfc9395)。
UDP 500 用于 IKE，4500 用于 NAT-T，1701 承载 L2TP；无 UDP 封装时还涉及 ESP（IP 协议 50）。**1701 只接收经 IPsec 保护的报文，禁止公网裸放行**；[协议说明](https://www.rfc-editor.org/rfc/rfc3193.html)。
公有云安全组、NAT/CGNAT 和运营商网络可能干扰或封锁 IPsec；部分地区可识别并阻断该协议，不能承诺可穿透或适合所有线路。NAT-T 不等于必然穿透，多客户端共用 NAT 的会话隔离/重连效果亦未实测。

## 4. 按预定执行顺序拆解

每步统一说明“做什么 / 失败处理 / 可逆性”；严格模式 `set -euo pipefail` 加显式返回码检查，沿用 R 的 `log/warn/die_code`、超时及 EXIT/INT/TERM 清理。

1. **参数与默认值**：`parse_args` 先处理帮助、未知/缺失参数、互斥项；生成安装计划，不在顶层写系统。默认随机凭据、IPv4 地址池、单一后端；已有受管实例只读报告，不隐式重装/换钥。错误 `ARG_INVALID`，无系统修改，可逆。
2. **环境门槛**：`preflight_platform` 检查 root、`/etc/os-release` 的 ID/版本、架构、工具和真实运行的 init（PID1 或 OpenRC 运行级）；检查 `/dev/ppp`、PPP/L2TP/XFRM/ESP/NAT 能力与权限。只读区分内建模块/可加载模块，不能因 `lsmod` 缺行断言不支持；缺权限/不支持报 `PLATFORM_UNSUPPORTED`，无业务修改，可逆。
3. **冲突与网络**：`preflight_conflicts` 查 charon/pluto、其他 VPN 服务、UDP 500/4500/1701 的 PID/二进制归属；检查地址池与本机路由/已有 VPN 重叠、外网接口和路由来源。未知归属、共享配置或多个防火墙管理器报 `CONFLICT`，不杀进程。先记录现有 ipsec/xl2tpd/PPP 文件及服务状态；只读，可逆。
4. **备份与变更门槛**：`create_private_backup` 在任何包安装、停服或系统配置修改前生成单机快照及 manifest；备份配置、权限/链接、相关单元/运行级、sysctl 原值、规则快照、包清单。失败 `BACKUP_FAILED` 禁止继续；保留备份，可逆；已有非本项目 VPN 默认拒绝接管，备份不等于允许覆盖。
5. **依赖与模块**：`install_dependencies` 先预检仓库元数据与完整包事务，再用 apt/dnf/yum/apk 安装对应包、Bash/诊断工具；禁止自动换源、远程脚本或启用 EPEL。防止包安装钩子提前启动 VPN；记录/恢复临时抑制措施。备份后才受控加载所需模块，再核对 starter/stroke、IKEv1 和包文件。失败 `DEPENDENCY_FAILED` 停止后续；包事务和模块加载不保证自动可逆，不自动卸包。
6. **内核参数**：`configure_sysctl` 先保存运行原值（包括 ip_forward 重置影响的其他 IPv4 参数），再写 `/etc/sysctl.d/90-l2tp-oneclick.conf`；先置 `net.ipv4.ip_forward=1`，再按原策略重施需保留的值及下列目标值并读回。按批准的接口策略设 `net.ipv4.conf.all.rp_filter=0`、`net.ipv4.conf.default.rp_filter=0` 和相关现有接口值；不能只改 default。对 all/default/相关接口设 `accept_redirects=0`、`send_redirects=0`，核对有效值。失败 `SYSCTL_FAILED`，需按清单恢复文件和逐键原值，可逆但影响主机全局转发/反欺骗策略；[内核语义](https://www.kernel.org/doc/html/latest/networking/ip-sysctl.html)。
7. **配置与凭据落盘**：`render_configs` 用同目录临时文件、权限检查和受检替换生成下表五类配置；解析检查通过才发布，避免跨文件半更新。拒绝符号链接逃逸、换行/引号注入和未知共享条目；失败 `CONFIG_INVALID`，只恢复本次路径，已有会话可能中断，文件可逆。
8. **防火墙/NAT**：`apply_firewall` 只走一个已确认管理后端；先建立并核验明文 1701 拒绝/受保护接收规则，再启动服务。落实下一表的 INPUT、FORWARD 和限源 NAT，逐条记录所有权/是否原已存在。失败 `FIREWALL_FAILED` 不启动新服务，保留备份并进入人工恢复；逐条可逆，严禁 flush、全局 save 或改变默认策略。
9. **注册与启动**：`start_services` 使用包提供的服务文件，不覆盖 vendor 单元。systemd 核对 `ExecStart` 指向 starter 后，启用并启动对应 IPsec 单元及 xl2tpd，逐个验证 active/enabled；OpenRC 先核对 `/etc/init.d/` 脚本实际启动后端，再 `rc-update add <service> default`、`rc-service <service> start`，验证运行级/状态。任一失败 `SERVICE_FAILED`，只停本次新启动实例；按备份恢复原自启/状态，可逆但中断新会话。
10. **自检与摘要**：`verify_local/print_summary` 有界等待服务、监听 PID 归属和端口、配置权限、有效 sysctl、规则计数与持久化计划；不要求尚无客户端时出现 SA。失败非零且不打印安装成功；成功仅报“本机检查通过，业务未验证”。默认隐藏 PSK/密码，提示 root-only 凭据文件位置；本机自检不拨号，不回显配置内容；只读，可逆。

| 生成对象 | 预定关键语义与检查 |
| --- | --- |
| `ipsec.conf` | strongSwan 的 `keyexchange=ikev1`、`type=transport`、`authby=psk`、`auto=add`；本地 UDP 1701、远端 UDP 任意源端口选择器；使用对应版本支持的字段，`leftprotoport/rightprotoport` 已标弃用，纳入 U1；[手册](https://manpages.debian.org/trixie/strongswan-starter/ipsec.conf.5.en.html) |
| `ipsec.secrets` | PSK 为 `<generated>`；限定到预定连接身份，权限 600；不得让调试输出泄露；不同包实际配置根目录见第 7 节；[手册](https://manpages.debian.org/trixie/strongswan-starter/ipsec.secrets.5.en.html) |
| `/etc/xl2tpd/xl2tpd.conf` | `[lns default]`、`ip range`、`local ip`、`pppoptfile = /etc/ppp/options.xl2tpd`、`require authentication = yes`；不使用系统账户认证、不启用 PPP debug；[手册](https://manpages.debian.org/trixie/xl2tpd/xl2tpd.conf.5.en.html) |
| `/etc/ppp/options.xl2tpd` | `auth`、`require-mschap-v2`、`name l2tp-oneclick`；CHAP 兼容模式独立模板；`ms-dns` 来自经校验可达的 DNS，不能下发本机 stub；MTU/MRU 由 U3 验证，不盲目照抄固定值；[pppd 手册](https://manpages.debian.org/trixie/ppp/pppd.8.en.html) |
| `/etc/ppp/chap-secrets` | 四列 client/server/secret/addresses；以专属 server 名 `l2tp-oneclick` 隔离项目用户，与 pppd `name` 对齐，密码 `<generated>`；保留其他 VPN 的条目，原子更新，600；[认证文件说明](https://manpages.debian.org/trixie/ppp/pppd.8.en.html#AUTHENTICATION) |

算法组合、客户端接受的 PSK 长度及 IKEv1 身份匹配**未确认 U4**：实现前建立客户端能力矩阵，不允许自动启用弱算法或关闭系统安全策略；FIPS/SELinux 阻断时明确失败，不降级运行。

| 防火墙后端 | 预定处理与失败边界 |
| --- | --- |
| 共同规则 | 在批准的外网接口放行 UDP 500/4500，按协商需要允许 ESP；UDP 1701 必须匹配入站 IPsec policy/XFRM，未保护的 1701 在宽泛 ACCEPT 前拒绝；PPP 池仅向批准出口转发，反向仅 established/related，默认隔离客户端互访及服务器管理网 |
| iptables | 检查 legacy/nft 后端与 policy 扩展；使用专属 `L2TP_OC_IN`、`L2TP_OC_FWD`、`L2TP_OC_NAT` 链及显式挂接；以 `-m policy --dir in --pol ipsec` 保护 1701。POSTROUTING 仅对 `<POOL_CIDR>`、`<WAN_IF>` 作 MASQUERADE，并避免 NAT 已匹配出站 IPsec 的流量；不重复添加，不删除原有规则；[policy 手册](https://man7.org/linux/man-pages/man8/iptables-extensions.8.html) |
| nftables | 原生规则采用专属命名对象，先 `nft -c -f` 检查，再原子提交；IPsec 入站匹配、现有 hook/priority 和跨链 DROP 必须核对，不能以新链 ACCEPT 宣称穿透其他链。未知规则集拒绝自动整合，提供待审方案；与 iptables-nft 不并行写；[nft 手册](https://netfilter.org/projects/nftables/manpage.html) |
| firewalld | 识别活动 zone、接口绑定及运行/永久配置；通过其管理接口实现 IPsec 入口、PPP 转发和限源 NAT，不混写底层 iptables。policy/rich/direct 的版本兼容及 IPsec-only 1701 表达式 **未确认 U2**；未验明时阻断自动安装，不全局开启 masquerade 或把 PPP 接口塞入 trusted |
| ufw | 活动 ufw 必须通过其规则和批准的 `before.rules` 管理 IPsec-only INPUT、route 转发与限源 NAT；改前备份，受检 reload，不能仅 `ufw allow 1701/udp`。policy 匹配、持久化合并及 IPv6 联动 **未确认 U2**，不明则阻断，不停用 ufw |
| 持久化 | 原生 iptables/nft 仅维护专属规则恢复入口；路径/启动顺序属 U2，未确定时不宣称安装完整。firewalld/ufw 比较运行与持久配置；重启后另测；不固化其他业务的临时规则、不修改云安全组 |

## 5. 主流程图

```mermaid
flowchart TD
    A[参数与随机默认策略] --> B{帮助或参数错误?}
    B -->|帮助| H[只读帮助 / 退出 0]
    B -->|错误| E[非零退出 / 不改业务]
    B -->|有效| C[平台 / 内核能力 / init / 包元数据]
    C --> D[端口归属 / VPN 配置 / 地址池 / 防火墙冲突]
    C -->|失败| E
    D -->|冲突或未知| E
    D --> K[单机私有备份 / manifest]
    K -->|失败| E
    K --> I[安装依赖 / 加载模块 / sysctl / 五类配置]
    I -->|失败| R[非零退出 / 保留备份 / 给出人工恢复清单]
    I --> F[单后端防火墙 / IPsec-only 1701 / NAT]
    F -->|失败或未确认| R
    F --> S[systemd 或 OpenRC 注册启动]
    S -->|失败| R
    S --> V{本机服务 / PID / 参数 / 规则通过?}
    V -->|否| R
    V -->|是| O[隐藏凭据的摘要 / 业务与重启未验证]
    R --> M[另获授权后按 manifest 逐路径和逐规则恢复]
    M --> Q[恢复原服务与参数 / 再验业务]
```

EXIT trap 只删除本次登记的临时文件，不自动卸包、清空规则或覆盖系统快照；与 R 一样，备份不等于自动事务回滚。

## 6. 参数、CLI 与交互边界（均为设想）

| 安装输入 | 预定含义 / 默认 / 校验 |
| --- | --- |
| `-h / --help` | 参数解析最先处理，纯帮助退出 0，不要求 root，不初始化系统 |
| `-p / --psk-file <path>` | 从 root 所有、600、非链接的私有文件读 PSK；省略则随机生成；不提供明文 PSK 参数，避免 shell history/进程列表泄露 |
| `-u / --user <name>` | 初始 PPP 用户，省略生成非个人化随机用户名；只允许受限安全字符，禁止空白、通配符、换行、重复名 |
| `--password-file <path>` | 与 PSK 文件同权限门槛；省略独立随机生成，不接收明文密码参数 |
| `--pool <CIDR> / --wan <interface>` | 默认从本机路由选择唯一出口、挑选不重叠私有池；无法唯一决定即停止，要求显式选择；pool 内网关和租约范围由校验器生成 |
| `--dns <list> / --auth <mode>` | DNS 默认取可用的非回环 IPv4 上游，无可用项即要求输入；auth 默认 `mschapv2`，`chap` 必须显式选且提示弱认证风险 |
| `--firewall <auto\|iptables\|nftables\|firewalld\|ufw>` | auto 只选择一个可安全整合的活动后端；未知、多管理器或不可持久化即失败，不能跳过关键防护 |

| 预定管理入口 `/usr/local/sbin/l2tpctl` | 行为 / 权限 / 破坏性 |
| --- | --- |
| `user add <name> [--password-file <path>]` | root，备份后原子增添专属 CHAP 条目；默认随机密码，只提示私有文件位置 |
| `user del <name> --confirm` | root，备份后只删专属条目；**破坏性**，会话断开另需明确选择，不扫杀所有 pppd |
| `status` | root，只读脱敏服务、监听、SA/PPP 会话计数、规则/持久化状态；不把 active 等同拨号通过 |
| `credentials` | root，只报字段存在与私有文件位置；明文只由用户在受控本机私下读取，禁止回传聊天/报告 |
| `uninstall --confirm` | root，先备份并展示影响；停受管服务、删受管条目/规则/文件、恢复原值；**破坏性**，不删备份、不默认卸包，不修改非本项目条目 |

子命令必须先分派再进入写初始化；不允许因看帮助/状态触发安装。暂不提供一键重装、远程管理或全局 VPN 清理命令。

## 7. 系统资源、破坏性边界与人工恢复

采用 R 的 `/root/.local/state/<project>-oneclick/backups/<UTC>-<PID>/` 约定，L2TP 使用 `/root/.local/state/l2tp-oneclick/backups/<UTC>-<PID>/`，简称 `<BACKUP>`。
`umask 077`、目录 700、manifest 600，镜像放 `<BACKUP>/fs/<原绝对路径去掉首个斜杠>`，保留原属主/模式/链接；不制作项目 ZIP，不自动过期删除备份。

| 资源路径或对象 | 创建/修改/删除、备份与恢复边界 |
| --- | --- |
| `<BACKUP>/manifest.txt`、`fs/`、`sysctl.before`、`firewall.before`、`packages.before`、`services.before` | 新建 root-only 备份/元数据；记录原不存在路径、哈希、所属项目、时间、包版本、规则标识及原运行/自启状态；备份规则快照仅供比对，不全量恢复 |
| `/etc/ipsec.conf`、`/etc/ipsec.secrets` | Debian/Ubuntu 候选位置；首次写入前备份至 `fs/etc/…`；覆盖/删连接为**破坏性**。本项目可拥有整个新文件；发现既有非受管内容拒绝接管 |
| `/etc/strongswan/ipsec.conf`、`/etc/strongswan/ipsec.secrets` | EPEL 9 包清单给出的不同根目录；先解析包实际路径，不能两套都写；相同备份/破坏性规则；[EPEL 文件清单](https://packages.fedoraproject.org/pkgs/strongswan/strongswan/epel-9.html)；Alpine 精确布局属 U1 |
| `/etc/xl2tpd/xl2tpd.conf`、`/etc/ppp/options.xl2tpd` | 新建或替换专属配置；**覆盖/删除有破坏性，必须先备份**；原共享内容拒绝覆盖；卸载仅删除哈希/所有权吻合的新建文件，或按清单恢复原文件 |
| `/etc/ppp/chap-secrets` | **增删用户有破坏性，先完整私有备份**；仅操作专属 server 名的记录；恢复时合并项目条目，不覆盖别人的新用户 |
| `/etc/sysctl.d/90-l2tp-oneclick.conf` 与对应运行键 | 新建受管文件；覆盖、删除或改运行值均影响全局，**先备份文件与原值**；恢复须按先 ip_forward 后其他键顺序执行，已有后续变更则停止并人工合并 |
| 包提供的 `strongswan-starter.service`、`xl2tpd.service`；`/etc/init.d/<IPsec服务>`、`/etc/init.d/xl2tpd` | 只启停/注册自启，影响会话，**先记录状态与实际单元文件**；强制核对 ExecStart，不能误启动 swanctl 单元；名称/路径逐包核验属 U1，不覆盖 `/lib/systemd/system/` 或 `/usr/lib/systemd/system/` |
| `/etc/systemd/system/l2tp-oneclick-firewall.service` 或 `/etc/init.d/l2tp-oneclick-firewall` | 原生规则后端预定新增专属恢复入口，依赖防火墙加载完成且先于 VPN 启动；新写/删均登记；实现内容、顺序及原生持久化文件路径 **未确认 U2** |
| iptables INPUT/FORWARD/POSTROUTING 跳转及三条专属链 | 新增放行/拒绝、转发、MASQUERADE；改变访问范围，**先规则快照**；只撤销本次新增跳转/链/规则，拒绝删除共享链；不存在则不误删相似规则 |
| nft 命名对象；firewalld 对象及其 `/etc/firewalld/` 实际文件；`/etc/ufw/before.rules` 等实际受改文件 | **可能扩大访问或中断连接，先备份具体文件和运行配置**；原生 nft 受管 include 的路径、firewalld/ufw 持久化细节属 U2；不覆盖整个目录、`nft.conf` 或完整 ruleset |
| `/root/.local/state/l2tp-oneclick/credentials`、`state`；`/usr/local/sbin/l2tpctl` | 新建 600 凭据/状态、受管管理入口；不输出明文；替换/卸载前备份，同名非受管文件阻断；本次仅预定路径 |
| `${TMPDIR:-/tmp}/l2tp-oneclick.*`、包/模块/日志 | 临时文件 600，退出仅删登记项；包安装/模块加载非完全事务；服务日志沿用系统设施，不开密钥/认证调试，不自动删系统日志；不新增 cron |

恢复须另获授权：先核对单机身份与 manifest，停本次新服务；按变更清单逐条撤销本次防火墙规则、恢复具体配置及原权限/属主，再恢复 sysctl 和原服务/自启，最后验证业务。
原不存在的受管文件只有当前哈希仍吻合才可删；共享文件按项目条目合并。不得将整个 `fs/` 复制到 `/`、全量 `iptables-restore`/清空 nft 或批量重置 firewalld/ufw。
依赖包/模块保留并记录，不承诺自动恢复包事务；新凭据未用上也不能在日志中回显；恢复失败保留现场，输出脱敏错误和 `<BACKUP>` 位置，不能声称已经回滚。
禁止 `set -x`、原样打印 secrets/chap 文件、原始 XFRM state 密钥或认证载荷；诊断只收集无密钥字段及脱敏计数，原始受限临时日志退出即清理。

## 8. 客户端连接要点与常见坑

各平台都需 `<SERVER>`（服务器地址/域名）、`<USER>`、密码 `<generated>`、PSK `<generated>`；PSK 与 PPP 密码是不同字段。不要选择无 IPsec 的 L2TP，不要把 PSK 填进 L2TP tunnel secret。

| 客户端 | 设置要点与边界 |
| --- | --- |
| Windows | VPN 类型选 L2TP/IPsec、PSK 和 PPP 用户密码，核对允许 MS-CHAPv2。服务端位于 NAT 后时，可能需管理员在 `HKLM\SYSTEM\CurrentControlSet\Services\PolicyAgent` 设置 DWORD `AssumeUDPEncapsulationContextOnSendRule`；1 对应服务端 NAT，2 对应两端 NAT，修改前导出原项并重启；这是客户端另行授权的变更，不是安装器自动动作。微软文档主要列旧 Windows，当前版本适用性属 U4；[官方说明](https://learn.microsoft.com/en-us/troubleshoot/windows-server/networking/configure-l2tp-ipsec-server-behind-nat-t-device) |
| iOS / iPadOS | 添加 L2TP 类型（或受管描述文件），服务器、账户、密码、共享密钥分别填写；核对是否发送所有流量及 DNS，不能以 VPN 图标证明全隧道/无泄漏；[Apple 字段说明](https://support.apple.com/en-ae/guide/deployment/dep73d1b38bc/web) |
| Android | 有 L2TP/IPsec PSK 选项的旧系统按四字段连接；Android 12 AOSP 已限制新增旧 VPN 类型，不承诺新系统提供原生选项；OEM/版本兼容属 U4。没有选项就报告“不支持此客户端组合”，不指导关安全选项、降级系统；[AOSP 实现](https://android.googlesource.com/platform/packages/apps/Settings/+/refs/heads/android12-release/src/com/android/settings/vpn2/ConfigDialog.java) |
| macOS | 使用 L2TP over IPsec，用户认证填密码、机器认证填共享密钥；核对所有流量、服务顺序、DNS 与本地路由冲突，具体 UI 随版本验证；[Apple 支持协议](https://support.apple.com/guide/security/vpn-security-sec802e8ab55/web) |

排错分层：IKE/PSK → IPsec SA → L2TP → PPP 认证 → 地址/路由/DNS → 业务双向流量。认证失败记 `AUTH_FAILED`，只做一次已知凭据尝试，禁止猜密码或高速重试。
能 ping、看到 UDP 监听、SA 存在或取得 PPP 地址，都不代表业务正常；应在授权后验证正向访问、回程、DNS、重连和多用户隔离。NAT-T、MTU/MRU、同 NAT 并发及 IPv6 泄漏控制 **未确认 U3**，首版不宣称提供 IPv6 隧道或 kill switch。

## 9. 后续实现清单（施工单，按优先级）

- [ ] P0 `parse_args/dispatch_command`：先分派纯帮助/status，缺参/未知参数失败，重复安装不换钥；用隔离命令记录验证只读命令没有写入、依赖安装或网络调用。
- [ ] P0 `detect_platform/detect_init/resolve_package_layout`：按版本/架构白名单核对包、starter/stroke/IKEv1、服务 ExecStart/配置根；以包清单 fixture 验证未知布局失败；U1 解锁前不标支持。
- [ ] P0 `preflight_kernel/preflight_conflicts`：识别内建/可加载模块、权限、PID 归属、地址池/出口与共享配置；mock 覆盖模块内建、权限不足、端口无 PID、多出口、池重叠，全部阻断不受控写入。
- [ ] P0 `create_private_backup/plan_restore`：先私有镜像与 manifest，记录缺失路径/原值/哈希/状态；mock 注入磁盘满、复制/权限失败及链接逃逸，证明未停旧服务、不继续安装；演练逐对象恢复，不全量覆盖。
- [ ] P0 `generate_credentials/redact_log`：CSPRNG 独立生成 PSK/密码，文件600、目录700、无明文参数/日志，随机失败即停；mock 捕获 stdout/stderr/进程参数与临时文件，验证不泄露且失败后清理。
- [ ] P0 `install_dependencies/load_kernel_modules`：分 apt/dnf/yum/apk，检查包事务与启服副作用，不自动启第三方仓库；mock 包失败、钩子自动启动、超时/信号，保留原退出码和备份，禁止误报完成。
- [ ] P0 `configure_sysctl/restore_sysctl`：先保存再按顺序设置及读回 all/default/接口有效值；mock ip_forward 重置、副作用和后续管理员修改，验证恢复不覆盖新变更。
- [ ] P0 `render_ipsec/render_xl2tpd/render_ppp/update_chap_secrets`：分布局原子发布五类配置，限定认证、选择器和项目 server 名；fixture 检查注入、共享条目保留、重复用户及部分写失败；U4 未解不固定算法模板。
- [ ] P0 `select_firewall/apply_firewall/undo_firewall`：各后端互斥、1701 仅 IPsec、限池出口 NAT、默认客户端隔离；mock 验证第二次无重复、失败不启服、只撤销本次规则；经授权 Linux 验证裸1701被拒、IPsec封装通过、SSH管理仍可达；先解 U2。
- [ ] P0 `register_services/verify_local/print_summary`：systemd/OpenRC 分支，有界等待、PID/配置归属、逐键/逐规则自检；mock 注入启用失败、假 active、错误 PID、持久配置缺失，保证非零及“业务未验证”摘要。
- [ ] P1 `user_add/user_del/show_status/show_credentials/uninstall`：root 权限、锁、备份、条目归属和显式破坏性确认；mock 验证并发编辑、现有会话不误杀、卸载保留他人 PPP 条目与备份。
- [ ] P1 `verify_authorized_session`：只由另行授权的项目内 Python 验收入口组织真实客户端/服务器检查；验证 IKE/PPP、正向业务、回程/会话、DNS/IPv6、同 NAT 多用户与重连，单次失败记 AUTH_FAILED；输出三要素及脱敏证据，关闭 U3/U4。
- [ ] P1 `verify_persistence/verify_restore`：经授权逐发行版、架构、init/防火墙矩阵重启与故障恢复，确认启动顺序、规则/用户保留、旧状态恢复；失败组合不列入已支持。

## 10. 验证方式、未验证面与安全红线

本次只新增本文件；2027-01-02 在 Windows Git Bash 仅解析现有 3x-ui 脚本，`bash -n` 通过，不 source、不执行；文档 `git diff --check` 与暂存区检查通过。L2TP 安装器不存在，以下未来检查须待实现后执行。

```bash
# 当前参考脚本与转发壳静态检查
bash -n install-3x-ui.sh
bash -n 3x-ui/install-3x-ui.sh
git diff --check
git diff --cached --check
# 待实现后的语法检查，不代表已运行
bash -n l2tp/install-l2tp.sh
```

隔离 mock 尚未实现/运行：未来必须在仓库外的会话 scratch 拦截包管理器、网络、sysctl、服务、防火墙和所有系统写入；不能让测试前缀或 PATH 漏洞落到真实系统，不能运行安装入口帮助来冒充静态检查。
真实 Debian/Ubuntu/RHEL 系/Alpine、systemd/OpenRC、内核模块、POSIX 权限、SELinux/FIPS、防火墙/NAT、云安全组、真实客户端拨号、重启持久化及人工恢复均**未实测**。

| 未确认编号 | 缺口与关闭条件 |
| --- | --- |
| U1 | 各受支持版本/架构的完整包、Alpine Libreswan、starter/stroke/IKEv1、选择器字段、配置路径和服务映射：先查官方包文件/手册，再在获授权的隔离 Linux 验证；未满足组合硬退出 |
| U2 | 四类防火墙的 IPsec-only 1701、链优先级/管理器合并、持久化路径与启动顺序：审核各版本规则语法，并在授权矩阵中测明文拒绝、保护流量通过及重启；未满足不得启动服务 |
| U3 | NAT-T/同 NAT 多会话、MTU/MRU、路由/DNS 与 IPv6 泄漏：授权真实客户端做双向业务、会话/重连及泄漏测试；不得由监听/ping 替代 |
| U4 | Windows 当前版本注册表必要性、Android OEM/各平台 UI、PSK 长度、算法/身份与认证兼容：官方版本资料加授权客户端矩阵验证；不得自动降安全策略 |

所有状态统一输出 `来源 | 采集时间 | 已验证/未验证`；静态资料、mock、真实业务分开表述。此次不读取私有凭据，不含真实 IP、个人账户、邮箱、密钥、token、Cookie 或节点链接，凭据一律占位。
未经用户明确授权，**禁止在真实 VPS/本机 Linux 执行安装、连接真实服务器、push、发布、部署及破坏性操作**；本地文档提交不构成以上授权。运维时遵循项目内 Python 管理入口及全设备实际登录门槛，不拿旧清单或历史记录当实时证据。
