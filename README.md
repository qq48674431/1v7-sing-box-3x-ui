# 1v7-sing-box-3x-ui-L2 一键安装脚本合集

<!-- OPS-SCRIPT-RULE（_ops\stamp-rule.ps1 维护，勿手改） -->
> **但凡有操作，都要对应相对应的脚本。**

本仓库（`qq48674431/1v7-sing-box-3x-ui-L2`）按项目拆分为三个独立目录：`sing-box/`、`3x-ui/` 与 `l2tp/`。根目录 `install.sh` 与 `install-3x-ui.sh` 保留为兼容转发壳，会透传参数并转发到新路径，推荐直接使用下方新入口。

## 一键安装命令

### 1. sing-box（七协议一键安装）

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/qq48674431/1v7-sing-box-3x-ui-L2/main/sing-box/install.sh)
```

- 零交互安装 sing-box 核心与管理脚本，自动生成七种协议、自签 TLS 证书及多 IP 分享链接。详细参数、管理命令、下载源与排错见 [sing-box/README.md](sing-box/README.md)。

### 2. 3x-ui（自定义固定配置一键安装）

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/qq48674431/1v7-sing-box-3x-ui-L2/main/3x-ui/install-3x-ui.sh)
```

- 预检并私有备份旧实例后清空旧数据，拉取官方最新安装器并固定面板配置（`8080` / `/jing/` / `admin` / `admin`，不支持 `PANEL_*` 环境变量覆盖）。受检入口、人工恢复、成功判据与外部访问排错见 [3x-ui/README.md](3x-ui/README.md)。

### 3. L2TP / IPsec VPN（脚本尚未实现，当前仅有设计文档）

> **脚本尚未实现，当前仅有设计文档**：以下入口为重构后的预定路径，当前仓库内尚未提供 `l2tp/install-l2tp.sh`，不可直接执行。

```bash
# 脚本尚未实现，当前仅有设计文档
bash <(curl -fsSL https://raw.githubusercontent.com/qq48674431/1v7-sing-box-3x-ui-L2/main/l2tp/install-l2tp.sh)
```

## 三项目对照表

| 项目 | 目录 | 入口脚本 | 作用 | 状态 | 文档链接 |
|------|------|----------|------|------|----------|
| sing-box | `sing-box/` | `sing-box/install.sh`（根 `install.sh` 兼容转发） | 基于 `233boy/sing-box` 魔改的一键脚本，自动检测公网 IP 并生成七种协议及多 IP 链接 | 可用（已修复核心/jq 下载 404） | [使用说明](sing-box/README.md) / [安装流程文档](sing-box/docs/sing-box-install-flow.md) |
| 3x-ui | `3x-ui/` | `3x-ui/install-3x-ui.sh`（根 `install-3x-ui.sh` 兼容转发） | 预检、私有备份并清空旧 x-ui 后调用官方安装器，固定 `8080`、`/jing/`、`admin/admin` 并校验登录 | 可用（重装会清空旧数据） | [使用说明](3x-ui/README.md) / [安装流程文档](3x-ui/docs/3x-ui-install-flow.md) |
| L2TP | `l2tp/` | `l2tp/install-l2tp.sh`（尚未实现） | strongSwan + xl2tpd + ppp 的 L2TP/IPsec VPN 服务端一键部署方案 | 脚本尚未实现，当前仅有设计文档 | [安装流程设计文档](l2tp/docs/l2tp-install-flow.md) |

## 目录结构

```text
.
├── README.md                              # 总入口（本文件）
├── AGENTS.md                              # AI 编码代理工作指南
├── install.sh                             # 兼容转发壳 -> sing-box/install.sh
├── install-3x-ui.sh                       # 兼容转发壳 -> 3x-ui/install-3x-ui.sh
├── sing-box/
│   ├── README.md                          # sing-box 详细使用说明
│   ├── install.sh                         # sing-box 安装器
│   ├── sing-box.sh                        # sing-box 管理入口
│   ├── src/                               # sing-box 管理模块
│   └── docs/sing-box-install-flow.md      # sing-box 安装流程文档
├── 3x-ui/
│   ├── README.md                          # 3x-ui 详细说明、恢复与排错
│   ├── install-3x-ui.sh                   # 3x-ui 安装器
│   └── docs/3x-ui-install-flow.md         # 3x-ui 安装流程文档
└── l2tp/
    └── docs/l2tp-install-flow.md          # L2TP 安装流程设计文档（脚本尚未实现）
```

> 详细参数、管理命令、备份恢复、下载源说明与排错均已拆分至对应子目录文档中。
