#!/bin/bash
#
# 3x-ui 自定义一键安装脚本
#
# 用法：
#   bash <(curl -fsSL https://raw.githubusercontent.com/qq48674431/1v7-sing-box-3x-ui/main/install-3x-ui.sh)
#
# 做了什么：
#   1. 清空本机已有的 x-ui / 3x-ui 安装、配置、数据库、服务与进程（可重复执行）
#   2. 拉取 MHSanaei/3x-ui 官方最新 install.sh 并以非交互方式安装
#   3. 通过官方 CLI 固定面板配置：端口 8080、路径 /jing/、用户名 admin、密码 admin
#   4. 放行防火墙端口，重启服务，校验服务监听所有网卡、8080 端口与面板登录页可访问
#
# 注意：面板仅提供 HTTP，请仅在测试或受控环境使用，或自行在前面加反向代理 / TLS。
# 若脚本执行成功后外部仍无法访问，请优先检查云厂商安全组是否放行入方向 TCP 8080。

set -euo pipefail

PANEL_PORT="${PANEL_PORT:-8080}"
PANEL_PATH="${PANEL_PATH:-/jing/}"
PANEL_USER="${PANEL_USER:-admin}"
PANEL_PASS="${PANEL_PASS:-admin}"
OFFICIAL_INSTALL_URL="https://raw.githubusercontent.com/mhsanaei/3x-ui/master/install.sh"

OFFICIAL_INSTALLER=""

log() {
    printf '\033[1;32m[3x-ui]\033[0m %s\n' "$*"
}

warn() {
    printf '\033[1;33m[3x-ui]\033[0m %s\n' "$*" >&2
}

die() {
    printf '\033[1;31m[3x-ui]\033[0m %s\n' "$*" >&2
    exit 1
}

cleanup_tmp() {
    if [ -n "${OFFICIAL_INSTALLER:-}" ]; then
        rm -f -- "$OFFICIAL_INSTALLER"
    fi
}
trap cleanup_tmp EXIT

[ "$(id -u)" -eq 0 ] || die "请使用 root 用户执行"
command -v curl >/dev/null 2>&1 || die "缺少 curl，无法下载官方安装脚本"

# 尽力获取本机公网 IP：外部服务 + 常见云平台 metadata 兜底。
get_public_ip() {
    local url ip
    for url in https://api.ipify.org https://ipv4.icanhazip.com; do
        ip="$(curl -fsS --connect-timeout 5 --max-time 8 "$url" 2>/dev/null | tr -d '[:space:]' || true)"
        if [ -n "$ip" ]; then
            printf '%s\n' "$ip"
            return 0
        fi
    done
    for url in \
        http://100.100.100.200/latest/meta-data/eipv4 \
        http://169.254.169.254/latest/meta-data/public-ipv4; do
        ip="$(curl -fsS --connect-timeout 2 --max-time 3 "$url" 2>/dev/null | tr -d '[:space:]' || true)"
        if [ -n "$ip" ]; then
            printf '%s\n' "$ip"
            return 0
        fi
    done
    return 1
}

# 仅移除 x-ui / 3x-ui 自身相关内容，不触碰其他业务数据。
cleanup_old_xui() {
    log "第 1/4 步：清空已有 x-ui / 3x-ui 数据与服务..."

    if command -v systemctl >/dev/null 2>&1; then
        systemctl stop x-ui >/dev/null 2>&1 || true
        systemctl disable x-ui >/dev/null 2>&1 || true
        systemctl stop 3x-ui-pg-maintenance.timer >/dev/null 2>&1 || true
        systemctl stop 3x-ui-pg-maintenance.service >/dev/null 2>&1 || true
    fi
    if command -v rc-service >/dev/null 2>&1; then
        rc-service x-ui stop >/dev/null 2>&1 || true
    fi
    if command -v rc-update >/dev/null 2>&1; then
        rc-update del x-ui >/dev/null 2>&1 || true
    fi

    # 停止残留进程（包括旧面板拉起的 xray / mtg 等）
    pkill -x x-ui >/dev/null 2>&1 || true
    pkill -f '^/usr/local/x-ui/' >/dev/null 2>&1 || true
    sleep 1
    pkill -9 -x x-ui >/dev/null 2>&1 || true
    pkill -9 -f '^/usr/local/x-ui/' >/dev/null 2>&1 || true

    # 移除旧服务单元、drop-in、开机自启链接
    rm -rf -- \
        /etc/systemd/system/x-ui.service \
        /etc/systemd/system/x-ui.service.d \
        /lib/systemd/system/x-ui.service \
        /usr/lib/systemd/system/x-ui.service \
        /etc/init.d/x-ui \
        /etc/systemd/system/3x-ui-pg-maintenance.service \
        /etc/systemd/system/3x-ui-pg-maintenance.timer
    if [ -d /etc/systemd/system ]; then
        find /etc/systemd/system -maxdepth 2 \
            \( -name 'x-ui.service' -o -name '3x-ui-pg-maintenance.service' -o -name '3x-ui-pg-maintenance.timer' \) \
            -print0 2>/dev/null | xargs -0 -r rm -f -- || true
    fi

    # 移除程序、配置、日志、旧数据库、环境文件与 CLI
    rm -rf -- \
        /usr/local/x-ui \
        /etc/x-ui \
        /var/log/x-ui \
        /etc/default/x-ui \
        /etc/conf.d/x-ui \
        /usr/bin/x-ui \
        /usr/local/bin/x-ui
    rm -rf -- /usr/local/.x-ui-install-stage.* 2>/dev/null || true

    # x-ui 相关 fail2ban 配置（若存在）
    rm -f -- /etc/fail2ban/jail.d/3x-ipl.conf /etc/fail2ban/filter.d/3x-ipl.conf 2>/dev/null || true

    if command -v systemctl >/dev/null 2>&1; then
        systemctl daemon-reload >/dev/null 2>&1 || true
        systemctl reset-failed >/dev/null 2>&1 || true
    fi

    [ ! -e /usr/local/x-ui ] || die "旧目录 /usr/local/x-ui 清理失败"
    [ ! -e /etc/x-ui ] || die "旧目录 /etc/x-ui 清理失败"
    log "旧 x-ui / 3x-ui 数据已清空"
}

install_official_xui() {
    log "第 2/4 步：拉取官方最新 install.sh 并安装 3x-ui..."

    OFFICIAL_INSTALLER="$(mktemp /tmp/3x-ui-official-install.XXXXXX.sh)"
    curl -fsSL --retry 3 --retry-delay 2 --connect-timeout 15 \
        "$OFFICIAL_INSTALL_URL" -o "$OFFICIAL_INSTALLER" || die "下载官方 install.sh 失败"
    [ -s "$OFFICIAL_INSTALLER" ] || die "官方 install.sh 为空"

    # 官方脚本支持 XUI_NONINTERACTIVE 与 XUI_* 环境变量；
    # 这里传入目标配置，若官方后续改动导致未生效，下一步还会用官方 CLI 再固定一次。
    local web_base="${PANEL_PATH#/}"
    web_base="${web_base%/}"

    XUI_NONINTERACTIVE=1 \
    XUI_PANEL_PORT="$PANEL_PORT" \
    XUI_WEB_BASE_PATH="$web_base" \
    XUI_USERNAME="$PANEL_USER" \
    XUI_PASSWORD="$PANEL_PASS" \
    XUI_SSL_MODE=none \
    XUI_DB_TYPE=sqlite \
    bash "$OFFICIAL_INSTALLER"

    [ -x /usr/local/x-ui/x-ui ] || die "官方安装后未找到 /usr/local/x-ui/x-ui"
    log "官方 3x-ui 安装完成"
}

configure_panel() {
    log "第 3/4 步：通过官方 CLI 固定面板配置..."

    local xui_bin="/usr/local/x-ui/x-ui"
    local output
    output="$("$xui_bin" setting \
        -username "$PANEL_USER" \
        -password "$PANEL_PASS" \
        -port "$PANEL_PORT" \
        -webBasePath "$PANEL_PATH" 2>&1)" || {
        printf '%s\n' "$output" >&2
        die "x-ui setting 执行失败"
    }
    printf '%s\n' "$output"

    grep -Fq "Port set successfully: ${PANEL_PORT}" <<<"$output" || die "面板端口设置未成功"
    grep -Fq "Username and password updated successfully" <<<"$output" || die "用户名/密码设置未成功"
    grep -Fq "Base URI path set successfully" <<<"$output" || die "后台路径设置未成功"

    local show
    show="$("$xui_bin" setting -show 2>&1)" || {
        printf '%s\n' "$show" >&2
        die "无法读取面板设置"
    }
    printf '%s\n' "$show"
    grep -Fxq "port: ${PANEL_PORT}" <<<"$show" || die "面板端口校验失败"
    grep -Fxq "webBasePath: ${PANEL_PATH}" <<<"$show" || die "面板路径校验失败"

    # 确保 webListen 为空，表示监听所有网卡（*:8080 / [::]:8080）。
    local listen_output listen_ip
    listen_output="$("$xui_bin" setting -getListen 2>&1 || true)"
    listen_ip="$(printf '%s\n' "$listen_output" | awk -F': ' '/^listenIP:/ {print $2}' | tr -d '[:space:]')"
    case "$listen_ip" in
        "" | "0.0.0.0" | "::" | "*") ;;
        *)
            log "当前面板监听地址为 ${listen_ip}，改为监听所有网卡..."
            "$xui_bin" setting -listenIP "" >/dev/null || die "无法将面板监听地址设为所有网卡"
            ;;
    esac
}

open_firewall_port() {
    local port="$1"

    if command -v ufw >/dev/null 2>&1; then
        log "放行 ufw 端口 ${port}/tcp..."
        ufw allow "${port}/tcp" >/dev/null 2>&1 || warn "ufw 放行失败，请手动检查"
        ufw reload >/dev/null 2>&1 || true
    fi

    if command -v firewall-cmd >/dev/null 2>&1 && firewall-cmd --state >/dev/null 2>&1; then
        log "放行 firewalld 端口 ${port}/tcp..."
        firewall-cmd --permanent --add-port="${port}/tcp" >/dev/null 2>&1 || warn "firewalld 放行失败，请手动检查"
        firewall-cmd --reload >/dev/null 2>&1 || true
    fi

    if command -v iptables >/dev/null 2>&1; then
        if ! iptables -C INPUT -p tcp --dport "$port" -j ACCEPT >/dev/null 2>&1; then
            log "放行 iptables 端口 ${port}/tcp..."
            iptables -I INPUT -p tcp --dport "$port" -j ACCEPT >/dev/null 2>&1 || warn "iptables 放行失败，请手动检查"
        fi
        # 尽量持久化，避免重启后规则丢失
        if command -v netfilter-persistent >/dev/null 2>&1; then
            netfilter-persistent save >/dev/null 2>&1 || true
        elif [ -x /etc/init.d/iptables ]; then
            /etc/init.d/iptables save >/dev/null 2>&1 || true
        elif [ -d /etc/iptables ] && command -v iptables-save >/dev/null 2>&1; then
            iptables-save > /etc/iptables/rules.v4 2>/dev/null || true
        fi
    fi

    # nftables 规则形态多样，不自动改写未知规则，只检测默认 DROP 并给出提示。
    if command -v nft >/dev/null 2>&1; then
        local nft_ruleset
        nft_ruleset="$(nft list ruleset 2>/dev/null || true)"
        if [ -n "$nft_ruleset" ] && printf '%s\n' "$nft_ruleset" | grep -Eq 'hook input.*policy drop|policy drop;'; then
            warn "检测到 nftables 已有规则或 input 默认 DROP；脚本不会自动改写 nftables 规则。"
            warn "若外部仍无法访问，请执行 nft list ruleset 检查，并放行入方向 TCP ${port}。"
        fi
    fi
}

check_listener_all_interfaces() {
    local addrs=""
    if command -v ss >/dev/null 2>&1; then
        addrs="$(ss -ltn 2>/dev/null | awk -v p=":${PANEL_PORT}$" '$4 ~ p {print $4}')"
    elif command -v netstat >/dev/null 2>&1; then
        addrs="$(netstat -ltn 2>/dev/null | awk -v p=":${PANEL_PORT}$" '$4 ~ p {print $4}')"
    fi
    [ -n "$addrs" ] || die "未找到 ${PANEL_PORT} 端口监听记录"

    local addr external=0
    while IFS= read -r addr; do
        [ -n "$addr" ] || continue
        case "$addr" in
            127.*:"${PANEL_PORT}" | "[::1]:${PANEL_PORT}" | "::1:${PANEL_PORT}") ;;
            *) external=1 ;;
        esac
    done <<<"$addrs"

    if [ "$external" -ne 1 ]; then
        die "x-ui 仅监听本机回环地址（${addrs}），外部无法访问；请执行 x-ui setting -listenIP \"\" 后重启 x-ui"
    fi
}

restart_and_verify() {
    log "第 4/4 步：放行防火墙、重启服务并校验..."

    open_firewall_port "$PANEL_PORT"

    if command -v systemctl >/dev/null 2>&1; then
        systemctl daemon-reload >/dev/null 2>&1 || true
        systemctl enable x-ui >/dev/null 2>&1 || true
        systemctl restart x-ui || die "x-ui 服务启动失败"
    elif command -v rc-service >/dev/null 2>&1; then
        rc-update add x-ui default >/dev/null 2>&1 || true
        rc-service x-ui restart || die "x-ui 服务启动失败"
    else
        /usr/bin/x-ui restart || die "x-ui 服务启动失败"
    fi

    local listening=0 i
    for i in $(seq 1 30); do
        if command -v ss >/dev/null 2>&1; then
            if ss -ltn 2>/dev/null | awk '{print $4}' | grep -Eq "[:.]${PANEL_PORT}$"; then
                listening=1
                break
            fi
        elif command -v netstat >/dev/null 2>&1; then
            if netstat -ltn 2>/dev/null | awk '{print $4}' | grep -Eq "[:.]${PANEL_PORT}$"; then
                listening=1
                break
            fi
        elif (exec 3<>"/dev/tcp/127.0.0.1/${PANEL_PORT}") 2>/dev/null; then
            exec 3>&- || true
            listening=1
            break
        fi
        sleep 1
    done

    if [ "$listening" -ne 1 ]; then
        if command -v systemctl >/dev/null 2>&1; then
            systemctl status x-ui --no-pager >&2 || true
            journalctl -u x-ui -n 50 --no-pager >&2 || true
        fi
        die "x-ui 未监听 ${PANEL_PORT} 端口"
    fi

    check_listener_all_interfaces

    if command -v ss >/dev/null 2>&1; then
        ss -ltnp 2>/dev/null | grep -E "[:.]${PANEL_PORT}[[:space:]]" || true
    fi

    local http_code check_file
    check_file="$(mktemp /tmp/x-ui-check.XXXXXX)"
    http_code="$(curl -sS -o "$check_file" -w '%{http_code}' "http://127.0.0.1:${PANEL_PORT}${PANEL_PATH}" || true)"
    rm -f -- "$check_file"
    log "本机访问 http://127.0.0.1:${PANEL_PORT}${PANEL_PATH} 返回 HTTP ${http_code}"
    case "$http_code" in
        200|301|302|303|307|308) ;;
        *) die "面板登录页不可访问（HTTP ${http_code}）" ;;
    esac

    local ip
    ip="$(get_public_ip || true)"
    [ -n "$ip" ] || ip="<服务器公网IP>"

    if [ "$ip" != "<服务器公网IP>" ]; then
        local public_code
        public_code="$(curl -sS --connect-timeout 4 --max-time 8 -o /dev/null -w '%{http_code}' \
            "http://${ip}:${PANEL_PORT}${PANEL_PATH}" 2>/dev/null || true)"
        case "$public_code" in
            200|301|302|303|307|308)
                log "公网地址自检 http://${ip}:${PANEL_PORT}${PANEL_PATH} 返回 HTTP ${public_code}"
                ;;
            *)
                warn "本机访问公网地址 http://${ip}:${PANEL_PORT}${PANEL_PATH} 返回 ${public_code:-000}。"
                warn "可能是云主机不支持 NAT 回环，或云安全组/本机防火墙未放行 TCP ${PANEL_PORT}；"
                warn "请从外部机器执行 curl -v http://${ip}:${PANEL_PORT}${PANEL_PATH} 复核。"
                ;;
        esac
    fi

    echo
    log "安装完成："
    echo "  访问地址: http://${ip}:${PANEL_PORT}${PANEL_PATH}"
    echo "  用户名:   ${PANEL_USER}"
    echo "  密码:     ${PANEL_PASS}"
    echo "  面板设置: x-ui setting -show"
    echo "  提示: 外部访问需在云控制台安全组入方向放行 TCP ${PANEL_PORT}；面板当前为 HTTP 明文。"
    echo "  排错: ssh 登录后执行 ss -ltnp | grep ':${PANEL_PORT}' 应看到 *:${PANEL_PORT} 或 0.0.0.0:${PANEL_PORT}；"
    echo "        若只有 127.0.0.1:${PANEL_PORT} 则检查 x-ui setting -getListen；Bad Gateway 通常来自代理/网关而非面板。"
}

cleanup_old_xui
install_official_xui
configure_panel
restart_and_verify
