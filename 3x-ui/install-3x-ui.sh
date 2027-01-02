#!/bin/bash
#
# 3x-ui 自定义一键安装脚本（固定配置：8080 / /jing/ / admin / admin）
#
# 即时执行（注意：bash <(curl ...) 无法可靠传递下载失败退出码，自动化请用下方受检入口）：
#   bash <(curl -fsSL https://raw.githubusercontent.com/qq48674431/1v7-sing-box-3x-ui-L2/main/3x-ui/install-3x-ui.sh)
#
# 受检入口（先显式下载并校验成功，再执行；下载失败非零退出，不触碰旧数据）：
#   tmp="$(mktemp)" || exit 1
#   if ! curl -fsSL --connect-timeout 15 --max-time 60 \
#       "https://raw.githubusercontent.com/qq48674431/1v7-sing-box-3x-ui-L2/main/3x-ui/install-3x-ui.sh" -o "$tmp" \
#       || [ ! -s "$tmp" ] || ! bash -n "$tmp"; then
#       echo "3x-ui installer download/check failed" >&2; rm -f "$tmp"; exit 1
#   fi
#   bash "$tmp"; rc=$?; rm -f "$tmp"; exit "$rc"
#
# 行为：
#   1. 销毁前预检：平台/包管理器、真实运行的 init、必备工具、8080 端口归属、
#      官方最新 install.sh 预下载、非空与 bash -n 语法检查；
#   2. 在删除前创建单设备私有备份（仅 root 可读，不打印凭据）；
#   3. 仅退役有归属证据的旧 x-ui/3x-ui 进程、单元、证书任务、jail、环境文件与数据；
#   4. 统一安装器、CLI、服务的 SQLite 环境（不触碰共享 PostgreSQL）；
#   5. 用官方最新安装器安装，过滤官方输出中的 Token/密码但保留错误和退出码；
#   6. 通过官方 CLI 固定端口 8080、路径 /jing/、用户名 admin、密码 admin
#      （固定配置不支持环境变量覆盖）；
#   7. 校验服务 active/enabled、8080 监听进程归属与通配地址、登录页、
#      一次 CSRF+Cookie+POST 认证及受保护 API；失败明确报 AUTH_FAILED 等；
#   8. 尽力处理防火墙并如实报告 IPv4/IPv6/持久化/重启验证状态。
#
# 注意：面板为 HTTP 明文访问，admin/admin 仅适合测试或受控环境。
# 预检通过不等于完整事务回滚；若清理/安装中途失败，请按 README 从私有备份人工恢复。

# 固定配置（需求要求固定，不允许通过环境变量覆盖；main 中显式拒绝）
CONFIG_ENV_OVERRIDES=()
for __fixed_var in PANEL_PORT PANEL_PATH PANEL_USER PANEL_PASS; do
    if [ -n "${!__fixed_var+x}" ]; then
        CONFIG_ENV_OVERRIDES+=("$__fixed_var")
    fi
done
unset __fixed_var
PANEL_PORT=8080
PANEL_PATH=/jing/
PANEL_USER=admin
PANEL_PASS=admin
OFFICIAL_INSTALL_URL="https://raw.githubusercontent.com/mhsanaei/3x-ui/master/install.sh"

# 仅测试/隔离模拟时由回归脚本在 source 后覆盖 ROOT_PREFIX/PROC/等待参数。
ROOT_PREFIX=""
TEMP_FILES=()
BACKUP_DIR=""
RELEASE_ID=""
INIT_SYSTEM=""
OWNED_MAINTENANCE_UNITS=()
LISTENER_TOOL=""
OFFICIAL_INSTALLER=""
OFFICIAL_INSTALL_TIMEOUT=1800
SERVICE_WAIT_ATTEMPTS=20
SERVICE_WAIT_INTERVAL=1
FIREWALL_ACTIONS=()
FIREWALL_V4="未处理"
FIREWALL_V6="未处理"
FIREWALL_PERSISTENCE="未验证"
FIREWALL_RESTART_NOTE="未重启验证"
PUBLIC_IP=""

rp() {
    printf '%s%s' "${ROOT_PREFIX}" "$1"
}

log() {
    printf '[3x-ui] %s\n' "$*"
}

warn() {
    printf '[3x-ui] WARN: %s\n' "$*" >&2
}

die() {
    printf '[3x-ui] ERROR: %s\n' "$*" >&2
    if [ -n "${BACKUP_DIR:-}" ]; then
        printf '[3x-ui] 备份位置: %s（脚本不会自动回滚，请按 README 人工恢复）\n' "$BACKUP_DIR" >&2
    fi
    exit 1
}

die_code() {
    local code="$1"
    shift
    printf '[3x-ui] ERROR: %s\n' "$*" >&2
    if [ -n "${BACKUP_DIR:-}" ]; then
        printf '[3x-ui] 备份位置: %s（脚本不会自动回滚，请按 README 人工恢复）\n' "$BACKUP_DIR" >&2
    fi
    exit "$code"
}

register_temp() {
    if [ -n "${1:-}" ]; then
        TEMP_FILES+=("$1")
    fi
}

create_temp_file() {
    local __var="$1" prefix="${2:-3x-ui}" file
    file="$(umask 077; mktemp "${TMPDIR:-/tmp}/${prefix}.XXXXXX")" || return 1
    TEMP_FILES+=("$file")
    printf -v "$__var" '%s' "$file"
}

cleanup_temp_files() {
    local f
    if [ "${#TEMP_FILES[@]}" -gt 0 ]; then
        for f in "${TEMP_FILES[@]}"; do
            [ -n "$f" ] && rm -f -- "$f" 2>/dev/null || true
        done
    fi
    TEMP_FILES=()
}

# ---------------------------------------------------------------------------
# 预检（全部只读，且必须在删除旧数据之前完成）
# ---------------------------------------------------------------------------

check_fixed_config() {
    if [ "${#CONFIG_ENV_OVERRIDES[@]}" -gt 0 ]; then
        die "固定配置不支持通过环境变量覆盖（检测到 ${CONFIG_ENV_OVERRIDES[*]}）；固定为 8080 / /jing/ / admin / admin"
    fi
}

require_command() {
    command -v "$1" >/dev/null 2>&1 || die "预检失败：缺少必要依赖 ${1}；旧数据未改动"
}

detect_platform() {
    local os_release arch pkg_ok
    os_release="$(rp /etc/os-release)"
    [ -r "$os_release" ] || die "预检失败：不支持的平台（缺少 /etc/os-release）；旧数据未改动"
    RELEASE_ID="$(sed -n 's/^ID=//p' "$os_release" | head -n 1 | tr -d "\"'")"
    [ -n "$RELEASE_ID" ] || die "预检失败：无法从 /etc/os-release 识别发行版；旧数据未改动"

    case "$RELEASE_ID" in
        ubuntu | debian | armbian)
            require_command apt-get
            ;;
        fedora | amzn | virtuozzo | rhel | almalinux | rocky | ol | centos)
            if ! command -v dnf >/dev/null 2>&1 && ! command -v yum >/dev/null 2>&1; then
                die "预检失败：${RELEASE_ID} 缺少 dnf/yum；旧数据未改动"
            fi
            ;;
        arch | manjaro | parch)
            require_command pacman
            ;;
        opensuse-tumbleweed | opensuse-leap)
            require_command zypper
            ;;
        alpine)
            require_command apk
            ;;
        *)
            die "预检失败：不支持的发行版 ID=${RELEASE_ID}；旧数据未改动"
            ;;
    esac

    arch="$(uname -m)"
    case "$arch" in
        x86_64 | amd64 | i386 | i686 | aarch64 | armv8* | armv7* | armv6* | armv5* | s390x)
            ;;
        *)
            die "预检失败：不支持的 CPU 架构 ${arch}；旧数据未改动"
            ;;
    esac
}

detect_init() {
    local comm=""
    if [ -r "$(rp /proc/1/comm)" ]; then
        IFS= read -r comm < "$(rp /proc/1/comm)" || true
    fi
    if [ "$comm" = "systemd" ] && command -v systemctl >/dev/null 2>&1; then
        INIT_SYSTEM="systemd"
        return 0
    fi
    if [ -s "$(rp /run/openrc/softlevel)" ] && command -v rc-service >/dev/null 2>&1 && command -v rc-update >/dev/null 2>&1; then
        INIT_SYSTEM="openrc"
        return 0
    fi
    die "预检失败：未检测到受支持的运行中 init（PID1 comm=${comm:-unknown}，需要 systemd 或 OpenRC）；旧数据未改动"
}

require_wrapper_dependencies() {
    local missing=() c
    for c in curl timeout mktemp awk sed grep tr cp mv rm mkdir chmod find id uname date head cut readlink sleep cat; do
        command -v "$c" >/dev/null 2>&1 || missing+=("$c")
    done
    if command -v ss >/dev/null 2>&1; then
        LISTENER_TOOL="ss"
    elif command -v netstat >/dev/null 2>&1; then
        LISTENER_TOOL="netstat"
    else
        missing+=("ss|netstat")
    fi
    [ -d "$(rp /proc)" ] || missing+=("/proc")
    if [ "${#missing[@]}" -gt 0 ]; then
        die "预检失败：缺少必要依赖 ${missing[*]}；旧数据未改动"
    fi
}

# ---------------------------------------------------------------------------
# 监听与进程归属
# ---------------------------------------------------------------------------

addr_matches_port() {
    local addr="$1" port="$2"
    case "$addr" in
        *":${port}") return 0 ;;
        *) return 1 ;;
    esac
}

addr_is_wildcard() {
    local addr="$1" port="$2" base
    case "$addr" in
        *":${port}") base="${addr%":${port}"}" ;;
        *) return 1 ;;
    esac
    case "$base" in
        "*" | "0.0.0.0" | "::" | "[::]") return 0 ;;
        *) return 1 ;;
    esac
}

listeners_on_port() {
    local port="$1" line addr proc pid pids p output
    if [ "${LISTENER_TOOL:-}" = "ss" ]; then
        output="$(ss -ltnp 2>/dev/null)" || return 1
        while IFS= read -r line; do
            [ -n "$line" ] || continue
            addr="$(printf '%s\n' "$line" | awk '{print $4}')"
            addr_matches_port "$addr" "$port" || continue
            pids="$(printf '%s\n' "$line" | grep -oE 'pid=[0-9]+' | sed 's/^pid=//' || true)"
            if [ -n "$pids" ]; then
                while IFS= read -r p; do
                    [ -n "$p" ] && printf '%s\t%s\n' "$addr" "$p"
                done <<<"$pids"
            else
                printf '%s\t-\n' "$addr"
            fi
        done <<<"$output"
    elif [ "${LISTENER_TOOL:-}" = "netstat" ]; then
        output="$(netstat -ltnp 2>/dev/null)" || return 1
        while IFS= read -r line; do
            [ -n "$line" ] || continue
            addr="$(printf '%s\n' "$line" | awk '{print $4}')"
            addr_matches_port "$addr" "$port" || continue
            proc="$(printf '%s\n' "$line" | awk '{print $7}')"
            pid="${proc%%/*}"
            case "$pid" in
                "" | *[!0-9]*) pid="-" ;;
            esac
            printf '%s\t%s\n' "$addr" "$pid"
        done <<<"$output"
    else
        return 1
    fi
    return 0
}

proc_exe() {
    local pid="$1" target
    target="$(readlink "$(rp /proc)/${pid}/exe" 2>/dev/null || true)"
    target="${target% (deleted)}"
    printf '%s' "$target"
}

proc_cwd() {
    readlink "$(rp /proc)/${1}/cwd" 2>/dev/null || true
}

proc_cgroup() {
    local file
    file="$(rp /proc)/${1}/cgroup"
    [ -r "$file" ] || return 0
    tr '\n' ' ' < "$file" 2>/dev/null || true
}

proc_argv0() {
    local file
    file="$(rp /proc)/${1}/cmdline"
    [ -r "$file" ] || return 0
    tr '\0' '\n' < "$file" 2>/dev/null | head -n 1 || true
}

proc_is_instance_owned() {
    local pid="$1" xui_dir exe cwd cg argv0 base
    case "$pid" in
        "" | *[!0-9]*) return 1 ;;
    esac
    xui_dir="$(rp /usr/local/x-ui)"
    exe="$(proc_exe "$pid")"
    case "$exe" in
        "$xui_dir"/*) return 0 ;;
    esac
    cg="$(proc_cgroup "$pid")"
    if printf '%s\n' "$cg" | grep -Eq '(^|/)(x-ui|3x-ui-pg-maintenance)[.]service(/|[[:space:]]|$)'; then
        return 0
    fi
    # 已读取到其他可执行文件时，不能仅因伪造 argv0/cwd 就认作本实例。
    [ -z "$exe" ] || return 1
    argv0="$(proc_argv0 "$pid")"
    case "$argv0" in
        "$xui_dir"/*) return 0 ;;
    esac
    cwd="$(proc_cwd "$pid")"
    case "$cwd" in
        "$xui_dir" | "$xui_dir"/*)
            base="${argv0##*/}"
            case "$base" in
                x-ui | xray-linux-* | mtg-linux-* | tuic-server | tuic-server-*)
                    return 0
                    ;;
            esac
            ;;
    esac
    return 1
}

proc_is_panel_binary() {
    local pid="$1" xui_bin exe
    case "$pid" in
        "" | *[!0-9]*) return 1 ;;
    esac
    xui_bin="$(rp /usr/local/x-ui/x-ui)"
    # 不接受 argv0/cwd 冒充，也不接受同路径下已删除的旧二进制。
    exe="$(readlink "$(rp /proc)/${pid}/exe" 2>/dev/null)" || return 1
    [ "$exe" = "$xui_bin" ] && [ "$(rp /proc)/${pid}/exe" -ef "$xui_bin" ]
}

collect_instance_pids() {
    local p pid self
    self="$$"
    for p in "$(rp /proc)"/[0-9]*; do
        [ -d "$p" ] || continue
        pid="${p##*/}"
        [ "$pid" = "1" ] && continue
        [ "$pid" = "$self" ] && continue
        if proc_is_instance_owned "$pid"; then
            printf '%s\n' "$pid"
        fi
    done
    return 0
}

preflight_port_ownership() {
    local entries addr pid
    entries="$(listeners_on_port "$PANEL_PORT")" || die "LISTENER_QUERY_FAILED: 预检无法查询监听端口；旧数据未改动"
    if [ -z "$entries" ]; then
        log "预检：端口 ${PANEL_PORT} 空闲"
        return 0
    fi
    while IFS=$'\t' read -r addr pid; do
        [ -n "$addr" ] || continue
        case "$pid" in
            "" | "-")
                die "预检失败：端口 ${PANEL_PORT} 被占用但无法确认监听进程归属（${addr}）；旧数据未改动"
                ;;
        esac
        if ! proc_is_instance_owned "$pid"; then
            die "预检失败：端口 ${PANEL_PORT} 被非本实例进程占用（addr=${addr}, pid=${pid}）；已中止，旧数据未改动且未终止其他进程"
        fi
    done <<<"$entries"
    log "预检：端口 ${PANEL_PORT} 由旧 x-ui 实例监听，允许在备份后清理"
}

preflight_download_official() {
    log "预检：下载官方最新 install.sh 并校验非空/语法..."
    create_temp_file OFFICIAL_INSTALLER "3x-ui-official-install" || die "预检失败：无法创建临时文件；旧数据未改动"
    if ! curl -fsSL --retry 2 --retry-delay 2 --connect-timeout 15 --max-time 60 \
        "$OFFICIAL_INSTALL_URL" -o "$OFFICIAL_INSTALLER"; then
        die "预检失败：下载官方 install.sh 失败；旧数据未改动"
    fi
    [ -s "$OFFICIAL_INSTALLER" ] || die "预检失败：下载到的官方 install.sh 为空；旧数据未改动"
    if ! bash -n "$OFFICIAL_INSTALLER" 2>/dev/null; then
        die "预检失败：官方 install.sh Bash 语法检查失败；旧数据未改动"
    fi
    log "预检：官方 install.sh 已下载并通过非空与语法检查（尚未执行）"
}

# ---------------------------------------------------------------------------
# 私有备份
# ---------------------------------------------------------------------------

backup_one_path() {
    local src="$1" rel dest
    if [ ! -e "$src" ] && [ ! -L "$src" ]; then
        return 0
    fi
    rel="${src#"$ROOT_PREFIX"}"
    rel="${rel#/}"
    dest="$BACKUP_DIR/fs/$rel"
    if [ -e "$dest" ] || [ -L "$dest" ]; then
        return 0
    fi
    mkdir -p -- "${dest%/*}" || return 1
    cp -a -- "$src" "$dest" || return 1
    printf 'path=%s\n' "$rel" >> "$BACKUP_DIR/manifest.txt" || return 1
    return 0
}

backup_matching_paths() {
    local root="$1" depth="$2"
    shift 2
    [ -d "$root" ] || return 0
    local found paths
    create_temp_file paths "3x-ui-backup-paths" || return 1
    find "$root" -maxdepth "$depth" "$@" -print0 > "$paths" 2>/dev/null || return 1
    while IFS= read -r -d '' found; do
        backup_one_path "$found" || return 1
    done < "$paths"
    return 0
}

crontab_is_absent() {
    grep -E "no crontab for|(can't|cannot) open.*No such file or directory" >/dev/null
}

create_private_backup() {
    local base ts now manifest p f cron_error
    base="$(rp /root/.local/state/3x-ui-oneclick/backups)"
    (umask 077; mkdir -p -- "$base" && chmod 700 -- "$base") || die "备份失败：无法创建私有备份目录；旧数据未改动"
    ts="$(date -u +%Y%m%dT%H%M%SZ 2>/dev/null || date +%s)"
    now="$(date -u +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || date +%s)"
    BACKUP_DIR="$base/${ts}-$$"
    (umask 077; mkdir -- "$BACKUP_DIR") || die "备份失败：无法创建备份子目录；旧数据未改动"
    chmod 700 -- "$BACKUP_DIR" || die "备份失败：无法设置备份目录权限；旧数据未改动"
    manifest="$BACKUP_DIR/manifest.txt"
    (umask 077; : > "$manifest") || die "备份失败：无法创建备份清单；旧数据未改动"
    chmod 600 -- "$manifest" || die "备份失败：无法设置备份清单权限；旧数据未改动"
    {
        printf 'created_utc=%s\n' "$now"
        printf 'panel_port=%s\n' "$PANEL_PORT"
        printf 'panel_path=%s\n' "$PANEL_PATH"
        printf 'note=pre-cleanup private backup; restore manually per README; not a transactional rollback\n'
    } >> "$manifest"

    for p in \
        /etc/x-ui \
        /usr/local/x-ui \
        /var/log/x-ui \
        /usr/bin/x-ui \
        /usr/local/bin/x-ui \
        /etc/default/x-ui \
        /etc/sysconfig/x-ui \
        /etc/conf.d/x-ui \
        /etc/systemd/system/x-ui.service \
        /etc/systemd/system/x-ui.service.d \
        /lib/systemd/system/x-ui.service \
        /usr/lib/systemd/system/x-ui.service \
        /etc/init.d/x-ui \
        /etc/systemd/system/3x-ui-pg-maintenance.service \
        /etc/systemd/system/3x-ui-pg-maintenance.timer \
        /etc/fail2ban/jail.d/3x-ipl.conf \
        /etc/fail2ban/filter.d/3x-ipl.conf \
        /etc/fail2ban/action.d/3x-ipl.conf \
        /root/cert/ip/.xui-ip-ssl \
        /root/cert/ip/fullchain.pem \
        /root/cert/ip/privkey.pem; do
        backup_one_path "$(rp "$p")" || die "备份失败：复制 ${p} 失败；旧数据未改动"
    done

    if [ -d "$(rp /etc/systemd/system)" ]; then
        backup_matching_paths "$(rp /etc/systemd/system)" 2 \
            \( -name 'x-ui.service' -o -name 'x-ui.service.d' -o -name '3x-ui-pg-maintenance.service' -o -name '3x-ui-pg-maintenance.timer' \) \
            || die "备份失败：复制 systemd 相关文件失败；旧数据未改动"
    fi
    if [ -d "$(rp /usr/local)" ]; then
        backup_matching_paths "$(rp /usr/local)" 1 -name '.x-ui-install-stage.*' \
            || die "备份失败：复制安装临时目录失败；旧数据未改动"
    fi
    if [ -d "$(rp /etc/fail2ban)" ]; then
        for f in jail.conf jail.local; do
            p="$(rp /etc/fail2ban)/$f"
            if [ -f "$p" ] && grep -Eq '^[[:space:]]*\[3x-ipl\]' "$p"; then
                backup_one_path "$p" || die "备份失败：复制 ${f} 失败；旧数据未改动"
            fi
        done
    fi

    if command -v crontab >/dev/null 2>&1; then
        create_temp_file cron_error "3x-ui-cron-error" || die "备份失败：无法创建 crontab 错误临时文件；旧数据未改动"
        if (umask 077; LC_ALL=C crontab -l > "$BACKUP_DIR/crontab.root") 2>"$cron_error"; then
            chmod 600 -- "$BACKUP_DIR/crontab.root" || die "备份失败：无法设置 crontab 快照权限；旧数据未改动"
        else
            crontab_is_absent < "$cron_error" || die "备份失败：无法读取 root crontab；旧数据未改动"
            rm -f -- "$BACKUP_DIR/crontab.root" 2>/dev/null || true
        fi
    fi

    # 外层 700 隔离访问；保留镜像文件及系统父目录的原权限，供按子路径恢复。
    chmod 700 -- "$BACKUP_DIR" || die "备份失败：无法设置备份目录权限；旧数据未改动"
    log "已创建单设备私有备份：${BACKUP_DIR}（仅 root 可读，未打印任何凭据）"
}

refresh_stopped_config_backup() {
    local src staged dest
    src="$(rp /etc/x-ui)"
    [ -d "$src" ] || return 0
    [ -n "$BACKUP_DIR" ] && [ -d "$BACKUP_DIR/fs/etc/x-ui" ] || die "备份失败：缺少清理前配置备份，停止后续删除"
    staged="$BACKUP_DIR/stopped-config"
    dest="$BACKUP_DIR/fs/etc/x-ui"
    # 首份备份已在停服前生成；现在本实例进程已全部退出，重采配置和 SQLite/WAL。
    cp -a -- "$src" "$staged" || die "备份失败：无法复制停服后的配置，停止后续删除"
    mv -- "$dest" "$BACKUP_DIR/live-config" || die "备份失败：无法保留首份配置备份"
    mv -- "$staged" "$dest" || die "备份失败：无法发布停服后的配置备份（首份仍在 live-config）"
    printf 'config_snapshot=after_instance_processes_stopped\n' >> "$BACKUP_DIR/manifest.txt"
    log "已补采停服后的配置/SQLite 文件备份；首份配置保存在备份目录 live-config"
}

# ---------------------------------------------------------------------------
# 仅退役有归属证据的旧实例对象
# ---------------------------------------------------------------------------

unit_file_owned() {
    local file="$1"
    [ -f "$file" ] || return 1
    grep -qiE 'x-ui|3x-ui|/usr/local/x-ui' "$file"
}

stop_old_services() {
    if [ "$INIT_SYSTEM" = "systemd" ]; then
        if systemctl is-active --quiet x-ui || [ -f "$(rp /etc/systemd/system/x-ui.service)" ] ||
            [ -f "$(rp /lib/systemd/system/x-ui.service)" ] || [ -f "$(rp /usr/lib/systemd/system/x-ui.service)" ]; then
            systemctl stop x-ui >/dev/null 2>&1 || die "SERVICE_STOP_FAILED: 无法停止旧 x-ui，停止后续删除"
            if systemctl is-enabled --quiet x-ui; then
                systemctl disable x-ui >/dev/null 2>&1 || die "SERVICE_STOP_FAILED: 无法禁用旧 x-ui 自启，停止后续删除"
            fi
        fi
        local timer service
        timer="$(rp /etc/systemd/system/3x-ui-pg-maintenance.timer)"
        service="$(rp /etc/systemd/system/3x-ui-pg-maintenance.service)"
        if [ -f "$timer" ] && unit_file_owned "$timer"; then
            OWNED_MAINTENANCE_UNITS+=(3x-ui-pg-maintenance.timer)
            systemctl stop 3x-ui-pg-maintenance.timer >/dev/null 2>&1 || die "SERVICE_STOP_FAILED: 无法停止实例维护定时器"
            systemctl disable 3x-ui-pg-maintenance.timer >/dev/null 2>&1 || die "SERVICE_STOP_FAILED: 无法禁用实例维护定时器"
        fi
        if [ -f "$service" ] && unit_file_owned "$service"; then
            OWNED_MAINTENANCE_UNITS+=(3x-ui-pg-maintenance.service)
            systemctl stop 3x-ui-pg-maintenance.service >/dev/null 2>&1 || die "SERVICE_STOP_FAILED: 无法停止实例维护服务"
        fi
    elif [ "$INIT_SYSTEM" = "openrc" ]; then
        if [ -f "$(rp /etc/init.d/x-ui)" ]; then
            if rc-service x-ui status >/dev/null 2>&1; then
                rc-service x-ui stop >/dev/null 2>&1 || die "SERVICE_STOP_FAILED: 无法停止旧 OpenRC x-ui"
            fi
            if service_is_enabled; then
                rc-update del x-ui default >/dev/null 2>&1 || die "SERVICE_STOP_FAILED: 无法禁用旧 OpenRC x-ui 自启"
            fi
        fi
    fi
}

kill_instance_processes() {
    local pids pid remaining attempt
    pids="$(collect_instance_pids)"
    if [ -n "$pids" ]; then
        for pid in $pids; do
            proc_is_instance_owned "$pid" || continue
            kill -TERM "$pid" 2>/dev/null || true
        done
        remaining="$pids"
        for attempt in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do
            remaining="$(collect_instance_pids)"
            [ -z "$remaining" ] && break
            sleep 0.25
        done
        if [ -n "$remaining" ]; then
            for pid in $remaining; do
                proc_is_instance_owned "$pid" || continue
                kill -KILL "$pid" 2>/dev/null || true
            done
            for attempt in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do
                remaining="$(collect_instance_pids)"
                [ -z "$remaining" ] && break
                sleep 0.25
            done
        fi
        [ -z "$remaining" ] || die "清理失败：无法终止旧 x-ui 实例进程（PID: ${remaining}）"
        log "已终止旧实例进程：${pids//$'\n'/ }"
    fi
}

retire_cert_cron() {
    command -v crontab >/dev/null 2>&1 || return 0
    local existing filtered
    if ! existing="$(LC_ALL=C crontab -l 2>&1)"; then
        if printf '%s\n' "$existing" | crontab_is_absent; then return 0; fi
        die "CRON_RETIRE_FAILED: 无法读取 crontab，停止后续删除"
    fi
    filtered="$(printf '%s\n' "$existing" | awk '!((index($0, "# x-ui managed IP certificate") > 0) && (index($0, ".xui-ip-ssl/renew-v1") > 0))')"
    if [ "$filtered" != "$existing" ]; then
        if [ -n "$filtered" ]; then
            printf '%s\n' "$filtered" | LC_ALL=C crontab - >/dev/null 2>&1 || die "CRON_RETIRE_FAILED: 写入清理后的 crontab 失败，停止后续删除"
        else
            printf '' | LC_ALL=C crontab - >/dev/null 2>&1 || die "CRON_RETIRE_FAILED: 写入清理后的 crontab 失败，停止后续删除"
        fi
        log "已移除实例专属 x-ui IP 证书续期 cron 条目（保留其他 cron 条目）"
    fi
}

retire_cert_state() {
    local state link target dir
    dir="$(rp /root/cert/ip)"
    state="$dir/.xui-ip-ssl"
    if [ -f "$state/renew-v1" ] && grep -Fq '# x-ui managed IP certificate deployment v1' "$state/renew-v1"; then
        rm -rf -- "$state" || die "清理失败：无法移除实例专属 IP 证书状态目录"
        for link in fullchain.pem privkey.pem; do
            if [ -L "$dir/$link" ]; then
                target="$(readlink "$dir/$link" 2>/dev/null || true)"
                case "$target" in
                    *".xui-ip-ssl/current/"*) rm -f -- "$dir/$link" || true ;;
                esac
            fi
        done
        log "已退役实例专属 IP 证书续期状态（未触碰共享 ACME 目录）"
    fi
}

remove_jail_section() {
    local file="$1" tmp
    [ -f "$file" ] || return 0
    grep -Eq '^[[:space:]]*\[3x-ipl\][[:space:]]*$' "$file" || return 0
    create_temp_file tmp "3x-ui-jail" || return 1
    if ! awk '
        /^[[:space:]]*\[/ { skip = ($0 ~ /^[[:space:]]*\[3x-ipl\][[:space:]]*$/) }
        !skip { print }
    ' "$file" > "$tmp"; then
        return 1
    fi
    cat -- "$tmp" > "$file" || return 1
    return 0
}

retire_fail2ban_jail() {
    local jail filter action file f
    jail="$(rp /etc/fail2ban/jail.d/3x-ipl.conf)"
    filter="$(rp /etc/fail2ban/filter.d/3x-ipl.conf)"
    action="$(rp /etc/fail2ban/action.d/3x-ipl.conf)"

    if command -v fail2ban-client >/dev/null 2>&1; then
        if fail2ban-client status 3x-ipl >/dev/null 2>&1; then
            fail2ban-client stop 3x-ipl >/dev/null 2>&1 || die "JAIL_RETIRE_FAILED: 无法停止活动 jail 3x-ipl，停止后续删除"
        fi
    fi

    if [ -f "$jail" ] && grep -Eq 'filter[[:space:]]*=[[:space:]]*3x-ipl' "$jail" &&
        grep -Eq 'action[[:space:]]*=[[:space:]]*3x-ipl' "$jail"; then
        rm -f -- "$jail" || die "JAIL_RETIRE_FAILED: 无法删除实例 jail 配置 ${jail}"
    fi
    if [ -f "$filter" ] && grep -q 'LIMIT_IP' "$filter"; then
        rm -f -- "$filter" || die "JAIL_RETIRE_FAILED: 无法删除实例 filter 配置 ${filter}"
    fi
    if [ -f "$action" ] && grep -q 'exemptports' "$action" &&
        { grep -q 'f2b-<name>' "$action" || grep -q 'iptables-allports' "$action"; }; then
        rm -f -- "$action" || die "JAIL_RETIRE_FAILED: 无法删除实例 action 配置 ${action}"
    fi
    for f in "$(rp /etc/fail2ban/jail.conf)" "$(rp /etc/fail2ban/jail.local)"; do
        if [ -f "$f" ] && grep -Eq '^[[:space:]]*\[3x-ipl\][[:space:]]*$' "$f"; then
            remove_jail_section "$f" || die "JAIL_RETIRE_FAILED: 无法移除 ${f} 中的 [3x-ipl] 段"
        fi
    done
    log "已检查并仅退役实例专属 3x-ipl jail 相关项（未删除其他 jail/共享 fail2ban 配置）"
}

remove_owned_unit_file() {
    local file="$1"
    if [ -e "$file" ] || [ -L "$file" ]; then
        if [ -L "$file" ] || unit_file_owned "$file"; then
            rm -f -- "$file" || die "清理失败：无法移除服务单元 ${file}"
        else
            warn "跳过 ${file}：内容未显示 x-ui 归属证据"
        fi
    fi
}

remove_old_files_and_units() {
    local f p
    for f in \
        /etc/systemd/system/x-ui.service \
        /lib/systemd/system/x-ui.service \
        /usr/lib/systemd/system/x-ui.service \
        /etc/systemd/system/3x-ui-pg-maintenance.service \
        /etc/systemd/system/3x-ui-pg-maintenance.timer; do
        remove_owned_unit_file "$(rp "$f")"
    done
    if [ -d "$(rp /etc/systemd/system/x-ui.service.d)" ]; then
        rm -rf -- "$(rp /etc/systemd/system/x-ui.service.d)" || die "清理失败：无法移除 x-ui.service.d"
    fi
    if [ -d "$(rp /etc/systemd/system)" ]; then
        while IFS= read -r -d '' p; do
            if [ -L "$p" ]; then
                rm -f -- "$p" || die "清理失败：无法移除开机自启链接 ${p}"
            elif [ -f "$p" ] && unit_file_owned "$p"; then
                rm -f -- "$p" || die "清理失败：无法移除服务单元 ${p}"
            fi
        done < <(find "$(rp /etc/systemd/system)" -maxdepth 2 \
            \( -name 'x-ui.service' -o -name '3x-ui-pg-maintenance.service' -o -name '3x-ui-pg-maintenance.timer' \) \
            -print0 2>/dev/null)
    fi
    if [ -f "$(rp /etc/init.d/x-ui)" ]; then
        rm -f -- "$(rp /etc/init.d/x-ui)" || die "清理失败：无法移除 OpenRC 服务脚本"
    fi

    rm -rf -- \
        "$(rp /usr/local/x-ui)" \
        "$(rp /etc/x-ui)" \
        "$(rp /var/log/x-ui)" || die "清理失败：无法移除旧 x-ui 目录"

    rm -f -- \
        "$(rp /usr/bin/x-ui)" \
        "$(rp /usr/local/bin/x-ui)" \
        "$(rp /etc/default/x-ui)" \
        "$(rp /etc/sysconfig/x-ui)" \
        "$(rp /etc/conf.d/x-ui)" || die "清理失败：无法移除旧 x-ui 环境/CLI 文件"

    if [ -d "$(rp /usr/local)" ]; then
        while IFS= read -r -d '' p; do
            rm -rf -- "$p" || die "清理失败：无法移除旧安装临时目录 ${p}"
        done < <(find "$(rp /usr/local)" -maxdepth 1 -name '.x-ui-install-stage.*' -print0 2>/dev/null)
    fi

    if [ "$INIT_SYSTEM" = "systemd" ]; then
        systemctl daemon-reload >/dev/null 2>&1 || true
        # 只重置本实例相关单元，避免越界清理其他服务的 failed 状态
        systemctl reset-failed x-ui.service >/dev/null 2>&1 || true
        if [ "${#OWNED_MAINTENANCE_UNITS[@]}" -gt 0 ]; then
            for f in "${OWNED_MAINTENANCE_UNITS[@]}"; do
                systemctl reset-failed "$f" >/dev/null 2>&1 || true
            done
        fi
    fi
}

verify_old_instance_removed() {
    local entry attempt
    [ ! -e "$(rp /usr/local/x-ui)" ] || die "清理失败：/usr/local/x-ui 仍存在"
    [ ! -e "$(rp /etc/x-ui)" ] || die "清理失败：/etc/x-ui 仍存在"
    [ ! -e "$(rp /etc/sysconfig/x-ui)" ] || die "清理失败：/etc/sysconfig/x-ui 仍存在"
    [ ! -e "$(rp /etc/default/x-ui)" ] || die "清理失败：/etc/default/x-ui 仍存在"
    [ ! -e "$(rp /etc/conf.d/x-ui)" ] || die "清理失败：/etc/conf.d/x-ui 仍存在"
    [ ! -e "$(rp /usr/bin/x-ui)" ] || die "清理失败：/usr/bin/x-ui 仍存在"
    local remaining
    remaining="$(collect_instance_pids)"
    [ -z "$remaining" ] || die "清理失败：仍存在旧 x-ui 实例进程（PID: ${remaining//$'\n'/ }）"
    for attempt in 1 2 3 4 5 6 7 8 9 10; do
        entry="$(listeners_on_port "$PANEL_PORT")" || die "LISTENER_QUERY_FAILED: 清理后无法查询监听端口"
        [ -z "$entry" ] && return 0
        sleep 0.5
    done
    die "清理失败：${PANEL_PORT} 端口仍被占用（${entry//$'\n'/ }）"
}

retire_old_instance() {
    log "第 1/4 步：清理旧 x-ui / 3x-ui 实例（仅退役有归属证据的对象）..."
    preflight_port_ownership
    stop_old_services
    kill_instance_processes
    refresh_stopped_config_backup
    retire_cert_cron
    retire_cert_state
    retire_fail2ban_jail
    remove_old_files_and_units
    verify_old_instance_removed
    log "旧 x-ui / 3x-ui 实例已清理（旧数据已先备份到 ${BACKUP_DIR}）"
}

# ---------------------------------------------------------------------------
# 统一 SQLite 环境、官方安装与输出脱敏
# ---------------------------------------------------------------------------

env_file_for_release() {
    case "$RELEASE_ID" in
        ubuntu | debian | armbian) printf '%s\n' "$(rp /etc/default/x-ui)" ;;
        arch | manjaro | parch | alpine) printf '%s\n' "$(rp /etc/conf.d/x-ui)" ;;
        *) printf '%s\n' "$(rp /etc/sysconfig/x-ui)" ;;
    esac
}

ensure_service_sqlite_env() {
    local env_file tmp dir export_prefix=""
    env_file="$(env_file_for_release)"
    dir="${env_file%/*}"
    mkdir -p -- "$dir" || die "无法创建服务环境目录 ${dir}"
    if [ -f "$env_file" ]; then
        create_temp_file tmp "3x-ui-env" || die "无法创建临时环境文件"
        if ! awk '
            !/^[[:space:]]*(export[[:space:]]+)?XUI_(DB_TYPE|DB_DSN|DB_FOLDER|MAIN_FOLDER|BIN_FOLDER|LOG_FOLDER)=/ { print }
        ' "$env_file" > "$tmp"; then
            die "无法重写服务环境文件 ${env_file}"
        fi
        chmod 600 -- "$tmp" || die "无法设置服务环境文件权限"
        cat -- "$tmp" > "$env_file" || die "无法更新服务环境文件 ${env_file}"
    else
        (umask 077; : > "$env_file") || die "无法写入服务环境文件 ${env_file}"
    fi
    # OpenRC 的 conf.d 是 shell 变量；必须 export 才能传给面板进程。
    [ "$INIT_SYSTEM" != "openrc" ] || export_prefix="export "
    {
        printf '%sXUI_DB_TYPE=sqlite\n' "$export_prefix"
        printf '%sXUI_DB_FOLDER=%s\n' "$export_prefix" "$(rp /etc/x-ui)"
        printf '%sXUI_MAIN_FOLDER=%s\n' "$export_prefix" "$(rp /usr/local/x-ui)"
        printf '%sXUI_BIN_FOLDER=%s\n' "$export_prefix" "$(rp /usr/local/x-ui/bin)"
        printf '%sXUI_LOG_FOLDER=%s\n' "$export_prefix" "$(rp /var/log/x-ui)"
    } >> "$env_file" || die "无法写入 SQLite 环境配置"
    chmod 600 -- "$env_file" || die "无法设置服务环境文件权限 ${env_file}"
    grep -Fxq "${export_prefix}XUI_DB_TYPE=sqlite" "$env_file" || die "服务环境文件未固定为 SQLite：${env_file}"
    if grep -Eq '^[[:space:]]*(export[[:space:]]+)?XUI_DB_(DSN=|TYPE=postgres)' "$env_file"; then
        die "服务环境文件仍存在 PostgreSQL/DSN 配置：${env_file}"
    fi
    log "服务环境已统一为 SQLite：${env_file}（保留其他无关环境项，未触碰共享 PostgreSQL）"
}

run_cli_setting() {
    local xui_bin="$1"
    shift
    (
        unset XUI_DB_TYPE XUI_DB_DSN XUI_DB_FOLDER XUI_MAIN_FOLDER XUI_BIN_FOLDER XUI_LOG_FOLDER XUI_SERVICE
        unset XUI_NONINTERACTIVE XUI_PANEL_PORT XUI_WEB_BASE_PATH XUI_USERNAME XUI_PASSWORD XUI_SSL_MODE
        unset XUI_DOMAIN XUI_ACME_EMAIL XUI_ACME_HTTP_PORT XUI_SSL_IPV6 XUI_SERVER_IP XUI_ALLOW_UNVERIFIED_UPDATE
        export XUI_DB_TYPE=sqlite
        exec "$xui_bin" "$@"
    )
}

run_official_installer_cmd() {
    local web_base cmd
    web_base="${PANEL_PATH#/}"
    web_base="${web_base%/}"
    cmd=(timeout -s TERM -k 30 "$OFFICIAL_INSTALL_TIMEOUT" bash "$OFFICIAL_INSTALLER")
    (
        unset XUI_DB_TYPE XUI_DB_DSN XUI_DB_FOLDER XUI_MAIN_FOLDER XUI_BIN_FOLDER XUI_LOG_FOLDER XUI_SERVICE
        unset XUI_NONINTERACTIVE XUI_PANEL_PORT XUI_WEB_BASE_PATH XUI_USERNAME XUI_PASSWORD XUI_SSL_MODE
        unset XUI_DOMAIN XUI_ACME_EMAIL XUI_ACME_HTTP_PORT XUI_SSL_IPV6 XUI_SERVER_IP XUI_ALLOW_UNVERIFIED_UPDATE
        export XUI_DB_TYPE=sqlite DEBIAN_FRONTEND=noninteractive
        export XUI_NONINTERACTIVE=1
        export XUI_PANEL_PORT="$PANEL_PORT"
        export XUI_WEB_BASE_PATH="$web_base"
        export XUI_USERNAME="$PANEL_USER"
        export XUI_PASSWORD="$PANEL_PASS"
        export XUI_SSL_MODE=none
        exec "${cmd[@]}" </dev/null
    )
}

redact_text_line() {
    local line="$1"
    # 先去 ANSI 颜色，再按大小写无关字段隐藏整行，避免空格/引号/多字段留下半截值。
    line="$(printf '%s\n' "$line" | sed -E $'s/\033\\[[0-?]*[ -/]*[@-~]//g')"
    local sensitive='(^|[^[:alnum:]])(xui_)?(api[ _-]?)?(token|password|cookie|authorization|secret|private[ _-]?key|db[ _-]?dsn|dsn)["[:space:]]*[:=]'
    local credentials='postgres(ql)?://[^[:space:]]+:[^[:space:]]+@|bearer[[:space:]]+'
    if [[ "${line,,}" =~ $sensitive || "${line,,}" =~ $credentials ]]; then
        printf '<redacted sensitive log line>\n'
        return 0
    fi
    printf '%s\n' "$line"
}

print_redacted_log() {
    local file="$1" line
    [ -r "$file" ] || return 0
    while IFS= read -r line || [ -n "$line" ]; do
        redact_text_line "$line"
    done < "$file"
}

print_redacted_text() {
    local text="$1" line
    while IFS= read -r line || [ -n "$line" ]; do
        redact_text_line "$line"
    done <<<"$text"
}

install_official_xui() {
    log "第 2/4 步：执行官方 3x-ui 安装器（SQLite 非交互模式，输出已脱敏）..."
    local install_log rc=0
    create_temp_file install_log "3x-ui-install-log" || die "无法创建官方安装日志临时文件"
    if run_official_installer_cmd >"$install_log" 2>&1; then
        rc=0
    else
        rc=$?
    fi

    if [ "$rc" -ne 0 ]; then
        print_redacted_log "$install_log" >&2
        if [ "$rc" -eq 124 ] || [ "$rc" -eq 137 ]; then
            warn "官方安装超过 ${OFFICIAL_INSTALL_TIMEOUT}s 总时限（exit ${rc}）；系统可能已部分修改，可按备份人工恢复"
        fi
        die_code "$rc" "官方 3x-ui 安装失败（保留官方退出码 ${rc}）"
    fi
    print_redacted_log "$install_log"
    [ -x "$(rp /usr/local/x-ui/x-ui)" ] || die "官方安装后未找到可执行文件 /usr/local/x-ui/x-ui"
    log "官方 3x-ui 安装完成"
}

configure_panel() {
    log "第 3/4 步：通过官方 CLI 固定面板配置（SQLite 环境）..."
    local xui_bin output rc=0 show listen_output listen_ip
    xui_bin="$(rp /usr/local/x-ui/x-ui)"
    [ -x "$xui_bin" ] || die "找不到可执行的 ${xui_bin}"

    if output="$(run_cli_setting "$xui_bin" setting \
        -username "$PANEL_USER" \
        -password "$PANEL_PASS" \
        -port "$PANEL_PORT" \
        -webBasePath "$PANEL_PATH" 2>&1)"; then
        rc=0
    else
        rc=$?
    fi
    print_redacted_text "$output"
    if [ "$rc" -ne 0 ]; then
        die_code "$rc" "x-ui setting 执行失败（exit ${rc}）"
    fi
    grep -Fq "Port set successfully: ${PANEL_PORT}" <<<"$output" || die "面板端口设置未成功"
    grep -Fq "Username and password updated successfully" <<<"$output" || die "用户名/密码设置未成功"
    grep -Fq "Base URI path set successfully" <<<"$output" || die "后台路径设置未成功"

    show="$(run_cli_setting "$xui_bin" setting -show 2>&1)" || die "无法读取面板设置（x-ui setting -show 失败）"
    print_redacted_text "$show"
    grep -Fxq "port: ${PANEL_PORT}" <<<"$show" || die "面板端口校验失败"
    grep -Fxq "webBasePath: ${PANEL_PATH}" <<<"$show" || die "面板路径校验失败"

    read_listen_ip() {
        local raw
        raw="$(run_cli_setting "$xui_bin" setting -getListen 2>&1)" || return 1
        local parsed
        parsed="$(printf '%s\n' "$raw" | awk -F': ' '
            /^listenIP:/ { count++; sub(/^listenIP: ?/, "", $0); value = $0 }
            END { if (count == 1) print value; else exit 1 }
        ')" || return 1
        printf '%s' "$parsed" | tr -d '[:space:]'
        return 0
    }

    if ! listen_ip="$(read_listen_ip)"; then
        die "GET_LISTEN_FAILED: 无法读取或解析 x-ui setting -getListen 输出"
    fi
    if [ -n "$listen_ip" ]; then
        log "面板当前监听地址为 ${listen_ip}，尝试清空为所有网卡..."
        if ! listen_output="$(run_cli_setting "$xui_bin" setting -listenIP "" 2>&1)"; then
            die "LISTEN_SET_FAILED: 无法将面板监听地址设为所有网卡"
        fi
        print_redacted_text "$listen_output"
        if ! listen_ip="$(read_listen_ip)"; then
            die "GET_LISTEN_FAILED: 重设后无法重新读取监听地址"
        fi
        if [ -n "$listen_ip" ]; then
            die "LISTEN_NOT_WILDCARD: 面板监听地址仍为 ${listen_ip}，无法确认监听所有网卡"
        fi
    fi
    log "面板监听地址（listenIP）为空，表示监听所有网卡"
}

# ---------------------------------------------------------------------------
# 防火墙（如实报告各地址族与持久化状态）
# ---------------------------------------------------------------------------

open_firewall_port() {
    local port="$1" detected=0 managed=0
    if command -v ufw >/dev/null 2>&1 && LC_ALL=C ufw status 2>/dev/null | grep -E '^Status: active[[:space:]]*$' >/dev/null; then
        detected=1
        managed=1
        if ufw allow "${port}/tcp" >/dev/null 2>&1; then
            FIREWALL_ACTIONS+=("ufw allow ${port}/tcp 已提交")
            FIREWALL_V4="ufw 规则已提交（未重启验证）"
            FIREWALL_V6="ufw 是否启用 IPv6 未验证，请核对 /etc/default/ufw"
            FIREWALL_PERSISTENCE="由 ufw 自身管理（未重启验证）"
            ufw reload >/dev/null 2>&1 || warn "ufw reload 失败；已提交规则是否进入运行态未验证"
        else
            warn "ufw 放行 ${port}/tcp 失败，请手动检查"
            FIREWALL_ACTIONS+=("ufw 放行失败")
        fi
    fi

    if [ "$managed" -eq 0 ] && command -v firewall-cmd >/dev/null 2>&1 && firewall-cmd --state >/dev/null 2>&1; then
        detected=1
        managed=1
        if firewall-cmd --permanent --add-port="${port}/tcp" >/dev/null 2>&1; then
            firewall-cmd --reload >/dev/null 2>&1 || warn "firewalld reload 失败；永久规则是否进入运行态未验证"
            FIREWALL_ACTIONS+=("firewalld permanent ${port}/tcp 已提交")
            FIREWALL_V4="firewalld 规则已提交（未重启验证）"
            FIREWALL_V6="firewalld 规则已提交（由策略决定，未重启验证）"
            FIREWALL_PERSISTENCE="firewalld permanent 已写入（未重启验证）"
        else
            warn "firewalld 放行 ${port}/tcp 失败，请手动检查"
            FIREWALL_ACTIONS+=("firewalld 放行失败")
        fi
    fi

    if [ "$managed" -eq 0 ] && command -v iptables >/dev/null 2>&1; then
        detected=1
        if iptables -C INPUT -p tcp --dport "$port" -j ACCEPT >/dev/null 2>&1 ||
            iptables -I INPUT -p tcp --dport "$port" -j ACCEPT >/dev/null 2>&1; then
            FIREWALL_ACTIONS+=("iptables IPv4 ${port}/tcp 已添加")
            FIREWALL_V4="iptables 运行时已添加（未重启验证）"
        else
            warn "iptables IPv4 放行 ${port}/tcp 失败，请手动检查"
            FIREWALL_V4="iptables 添加失败"
        fi
        if command -v ip6tables >/dev/null 2>&1; then
            if ip6tables -C INPUT -p tcp --dport "$port" -j ACCEPT >/dev/null 2>&1 ||
                ip6tables -I INPUT -p tcp --dport "$port" -j ACCEPT >/dev/null 2>&1; then
                FIREWALL_ACTIONS+=("ip6tables IPv6 ${port}/tcp 已添加")
                FIREWALL_V6="ip6tables 运行时已添加（未重启验证）"
            else
                warn "ip6tables IPv6 放行 ${port}/tcp 失败，请手动检查"
                FIREWALL_V6="ip6tables 添加失败"
            fi
        else
            FIREWALL_V6="未找到 ip6tables，IPv6 规则未处理（未验证）"
        fi
        # 全局 save 会连带固化其他程序的临时规则，因此不在此自动执行。
        FIREWALL_PERSISTENCE="iptables 未持久化（本脚本不执行全局 save）；运行时规则重启后可能失效（未验证）"
    fi

    if command -v nft >/dev/null 2>&1; then
        detected=1
        local nft_ruleset
        if ! nft_ruleset="$(nft list ruleset 2>/dev/null)"; then
            warn "nftables 规则查询失败，无法确认是否有 DROP 策略"
            FIREWALL_ACTIONS+=("nftables 查询失败（未验证）")
        elif [ -n "$nft_ruleset" ] && printf '%s\n' "$nft_ruleset" | grep -Eq 'hook input.*policy drop|policy drop;'; then
            warn "检测到 nftables 已有规则或 input 默认 DROP；脚本不自动改写 nftables 规则"
            FIREWALL_ACTIONS+=("nftables 已有 DROP 规则，未自动修改")
            if [ "$FIREWALL_V4" = "未处理" ]; then
                FIREWALL_V4="nftables 规则未修改（未验证）"
            fi
            if [ "$FIREWALL_V6" = "未处理" ]; then
                FIREWALL_V6="nftables 规则未修改（未验证）"
            fi
        elif [ -n "$nft_ruleset" ]; then
            FIREWALL_ACTIONS+=("nftables 已有规则（未见默认 DROP），未自动修改")
            if [ "$FIREWALL_V4" = "未处理" ]; then
                FIREWALL_V4="nftables 规则存在（未验证）"
            fi
            if [ "$FIREWALL_V6" = "未处理" ]; then
                FIREWALL_V6="nftables 规则存在（未验证）"
            fi
        elif [ -z "$nft_ruleset" ]; then
            FIREWALL_ACTIONS+=("nftables 规则集为空，未做改动")
            if [ "$FIREWALL_V4" = "未处理" ]; then
                FIREWALL_V4="nftables 无规则（未验证）"
            fi
            if [ "$FIREWALL_V6" = "未处理" ]; then
                FIREWALL_V6="nftables 无规则（未验证）"
            fi
        fi
    fi
    if [ "${#FIREWALL_ACTIONS[@]}" -eq 0 ]; then
        if [ "$detected" -eq 0 ]; then
            FIREWALL_ACTIONS+=("未检测到可用的 ufw/firewalld/iptables/nft，本机未做防火墙改动")
            FIREWALL_PERSISTENCE="不适用（无可用本机防火墙工具）"
        else
            FIREWALL_ACTIONS+=("防火墙工具存在但放行未成功（未验证）")
        fi
    fi
    log "防火墙处理：${FIREWALL_ACTIONS[*]}；IPv4=${FIREWALL_V4}；IPv6=${FIREWALL_V6}；持久化=${FIREWALL_PERSISTENCE}；重启后=${FIREWALL_RESTART_NOTE}"
}

# ---------------------------------------------------------------------------
# 服务启动、监听归属与认证验证
# ---------------------------------------------------------------------------

service_is_active() {
    if [ "$INIT_SYSTEM" = "systemd" ]; then
        systemctl is-active --quiet x-ui
    else
        rc-service x-ui status >/dev/null 2>&1
    fi
}

service_is_enabled() {
    if [ "$INIT_SYSTEM" = "systemd" ]; then
        systemctl is-enabled --quiet x-ui
    else
        rc-update show default 2>/dev/null | awk '$1 == "x-ui" { found=1 } END { exit !found }'
    fi
}

verify_listener_entries() {
    local entries="$1" addr pid
    [ -n "$entries" ] || return 1
    while IFS=$'\t' read -r addr pid; do
        [ -n "$addr" ] || continue
        addr_is_wildcard "$addr" "$PANEL_PORT" || return 1
        case "$pid" in
            "" | "-") return 1 ;;
        esac
        proc_is_panel_binary "$pid" || return 1
    done <<<"$entries"
    return 0
}

restart_and_verify_service() {
    log "第 4/4 步：重启服务并校验 active/enabled、监听归属与通配地址..."
    if [ "$INIT_SYSTEM" = "systemd" ]; then
        systemctl daemon-reload >/dev/null 2>&1 || true
        if ! systemctl enable x-ui >/dev/null 2>&1; then
            die "AUTOSTART_FAILED: 无法启用 x-ui 开机自启（systemctl enable x-ui 失败）"
        fi
        if ! systemctl restart x-ui >/dev/null 2>&1; then
            die "SERVICE_RESTART_FAILED: x-ui 服务重启失败"
        fi
    else
        if ! rc-update add x-ui default >/dev/null 2>&1; then
            die "AUTOSTART_FAILED: 无法将 x-ui 加入 OpenRC default 运行级"
        fi
        if ! rc-service x-ui restart >/dev/null 2>&1; then
            die "SERVICE_RESTART_FAILED: x-ui 服务重启失败"
        fi
    fi

    if ! service_is_enabled; then
        die "AUTOSTART_FAILED: x-ui 未启用开机自启"
    fi

    local attempt entries ready="" last_entries=""
    for ((attempt = 1; attempt <= SERVICE_WAIT_ATTEMPTS; attempt++)); do
        if service_is_active; then
            entries="$(listeners_on_port "$PANEL_PORT")" || die "LISTENER_QUERY_FAILED: 无法查询服务监听端口"
            last_entries="$entries"
            if verify_listener_entries "$entries"; then
                ready="$entries"
                break
            fi
        fi
        sleep "$SERVICE_WAIT_INTERVAL"
    done

    if [ -z "$ready" ]; then
        if [ "$INIT_SYSTEM" = "systemd" ]; then
            systemctl status x-ui --no-pager 2>&1 | while IFS= read -r line; do redact_text_line "$line"; done >&2 || true
            journalctl -u x-ui -n 30 --no-pager 2>&1 | while IFS= read -r line; do redact_text_line "$line"; done >&2 || true
        fi
        die "VERIFY_FAILED: 服务未在限定时间内 active 且由本次 x-ui 监听通配 ${PANEL_PORT}（监听记录: ${last_entries:-无}）"
    fi
    service_is_active || die "VERIFY_FAILED: x-ui 服务最终不是 active 状态"

    log "监听校验通过：${ready//$'\n'/ }"
    # 检查服务进程环境不存在 PostgreSQL/DSN 覆盖
    verify_process_db_env "$ready"
}

verify_process_db_env() {
    local entries="$1" addr pid env_data name value expected
    while IFS=$'\t' read -r addr pid; do
        env_data="$(tr '\0' '\n' < "$(rp /proc)/${pid}/environ" 2>/dev/null)" || die "DB_ENV_UNVERIFIED: 无法读取监听进程环境"
        printf '%s\n' "$env_data" | grep -Fx 'XUI_DB_TYPE=sqlite' >/dev/null || die "DB_ENV_CONFLICT: 监听进程未显式固定 SQLite"
        while IFS='=' read -r name value; do
            case "$name" in
                XUI_DB_TYPE) expected=sqlite ;;
                XUI_DB_DSN) expected="" ;;
                XUI_DB_FOLDER) expected="$(rp /etc/x-ui)" ;;
                XUI_MAIN_FOLDER) expected="$(rp /usr/local/x-ui)" ;;
                XUI_BIN_FOLDER) expected="$(rp /usr/local/x-ui/bin)" ;;
                XUI_LOG_FOLDER) expected="$(rp /var/log/x-ui)" ;;
                *) continue ;;
            esac
            [ "$value" = "$expected" ] || die "DB_ENV_CONFLICT: 监听进程存在 ${name} 覆盖（值已隐藏）"
        done <<<"$env_data"
    done <<<"$entries"
    log "服务进程环境确认 XUI_DB_TYPE=sqlite 且目录无冲突"
}

verify_final_service_state() {
    local entries
    service_is_active && service_is_enabled || die "VERIFY_FAILED: 认证后服务状态改变"
    entries="$(listeners_on_port "$PANEL_PORT")" || die "LISTENER_QUERY_FAILED: 认证后无法查询监听端口"
    verify_listener_entries "$entries" || die "VERIFY_FAILED: 认证后监听归属或地址改变"
    verify_process_db_env "$entries"
}

response_has_success() {
    # login/API 的结构体封套；CSRF 的 gin.H map 使用专门的双键校验。
    tr -d '\r\n' < "$1" | grep -E '^[[:space:]]*\{[[:space:]]*"success"[[:space:]]*:[[:space:]]*true[[:space:]]*[,}]' |
        grep -E '\}[[:space:]]*$' >/dev/null
}

csrf_response_token() {
    local body token_first success_first
    body="$(cat -- "$1")" || return 1
    token_first='^[[:space:]]*\{[[:space:]]*"obj"[[:space:]]*:[[:space:]]*"([A-Za-z0-9_-]+)"[[:space:]]*,[[:space:]]*"success"[[:space:]]*:[[:space:]]*true[[:space:]]*\}[[:space:]]*$'
    success_first='^[[:space:]]*\{[[:space:]]*"success"[[:space:]]*:[[:space:]]*true[[:space:]]*,[[:space:]]*"obj"[[:space:]]*:[[:space:]]*"([A-Za-z0-9_-]+)"[[:space:]]*\}[[:space:]]*$'
    if [[ "$body" =~ $token_first || "$body" =~ $success_first ]]; then
        printf '%s' "${BASH_REMATCH[1]}"
    else
        return 1
    fi
}

verify_panel_auth() {
    local base_url="http://127.0.0.1:${PANEL_PORT}${PANEL_PATH}"
    local cookie payload resp code token csrf_header
    create_temp_file cookie "3x-ui-cookie" || die "无法创建 Cookie 临时文件"
    create_temp_file payload "3x-ui-login-payload" || die "无法创建登录载荷临时文件"
    create_temp_file resp "3x-ui-response" || die "无法创建响应临时文件"
    create_temp_file csrf_header "3x-ui-csrf-header" || die "无法创建 CSRF 请求头临时文件"
    chmod 600 -- "$cookie" "$payload" "$resp" "$csrf_header" || die "无法设置认证临时文件权限"

    # 1) 登录页
    code="$(curl -q --noproxy '*' -sS --connect-timeout 5 --max-time 15 -o "$resp" -w '%{http_code}' "$base_url" 2>/dev/null)" || die "LOGIN_PAGE_FAILED: 登录页 HTTP 传输失败"
    if [ "$code" != "200" ]; then
        die "LOGIN_PAGE_FAILED: 本机访问 ${base_url} 返回 HTTP ${code:-000}（期望 200）"
    fi
    log "登录页校验通过：GET ${PANEL_PATH} -> HTTP 200"

    # 2) CSRF + Cookie
    code="$(curl -q --noproxy '*' -sS --connect-timeout 5 --max-time 15 -c "$cookie" -o "$resp" -w '%{http_code}' "${base_url}csrf-token" 2>/dev/null)" || die "CSRF_FAILED: CSRF HTTP 传输失败"
    if [ "$code" != "200" ]; then
        die "CSRF_FAILED: 获取 CSRF token 失败（HTTP ${code:-000}）"
    fi
    token="$(csrf_response_token "$resp")" || die "CSRF_FAILED: CSRF 响应未返回成功双键封套"
    case "$token" in
        "" | *[!A-Za-z0-9_-]*)
            die "CSRF_FAILED: CSRF token 缺失或格式异常"
            ;;
    esac

    # 3) 仅一次 POST 登录尝试（密码写入 600 临时文件，避免出现在命令行参数/输出）
    printf '{"username":"%s","password":"%s"}\n' "$PANEL_USER" "$PANEL_PASS" > "$payload"
    printf 'X-CSRF-Token: %s\n' "$token" > "$csrf_header"
    code="$(curl -q --noproxy '*' -sS --connect-timeout 5 --max-time 15 \
        -b "$cookie" -c "$cookie" \
        -H @"$csrf_header" \
        -H 'Content-Type: application/json' \
        --data-binary @"$payload" \
        -o "$resp" -w '%{http_code}' \
        "${base_url}login" 2>/dev/null)" || die "AUTH_FAILED: 登录 HTTP 传输失败（单次尝试）"
    if [ "$code" = "403" ]; then
        die "CSRF_FAILED: 登录请求被 CSRF 校验拒绝（HTTP 403）"
    fi
    if [ "$code" != "200" ] || ! response_has_success "$resp"; then
        die "AUTH_FAILED: 凭据登录认证失败（单次尝试，HTTP ${code:-000}）"
    fi
    log "登录认证通过：CSRF + Cookie + POST /login 返回 success=true"

    # 4) 受保护资源
    code="$(curl -q --noproxy '*' -sS --connect-timeout 5 --max-time 15 \
        -b "$cookie" -o "$resp" -w '%{http_code}' \
        "${base_url}panel/api/inbounds/list" 2>/dev/null)" || die "PROTECTED_RESOURCE_FAILED: 受保护资源 HTTP 传输失败"
    if [ "$code" != "200" ] || ! response_has_success "$resp"; then
        die "PROTECTED_RESOURCE_FAILED: 登录后访问受保护资源失败（HTTP ${code:-000}）"
    fi
    log "受保护资源校验通过：GET panel/api/inbounds/list -> HTTP 200 success=true"
}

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

verify_public_selfcheck() {
    local ip code
    ip="$(get_public_ip || true)"
    PUBLIC_IP=""
    if [ -z "$ip" ]; then
        warn "无法获取公网 IP，跳过公网地址自检（不影响本机安装验证）"
        PUBLIC_IP="<服务器公网IP>"
        return 0
    fi
    PUBLIC_IP="$ip"
    code="$(curl -sS --connect-timeout 4 --max-time 8 -o /dev/null -w '%{http_code}' \
        "http://${ip}:${PANEL_PORT}${PANEL_PATH}" 2>/dev/null || true)"
    if [ "$code" = "200" ]; then
        log "公网地址自检 http://${ip}:${PANEL_PORT}${PANEL_PATH} 返回 HTTP 200（不等于云安全组/所有外部网络已验证）"
    else
        warn "本机访问公网地址 http://${ip}:${PANEL_PORT}${PANEL_PATH} 返回 ${code:-000}；可能是云主机不支持 NAT 回环，或云安全组/防火墙未放行 TCP ${PANEL_PORT}，请从外部机器复核"
    fi
}

print_summary() {
    local ip="$1"
    echo
    log "安装完成："
    echo "  访问地址: http://${ip}:${PANEL_PORT}${PANEL_PATH}"
    echo "  用户名:   ${PANEL_USER}"
    echo "  密码:     已隐藏（固定配置见 README，不在运行输出中回显）"
    echo "  服务状态: active + enabled（已校验），监听通配地址且进程属于本次 x-ui（已校验）"
    echo "  登录验证: 登录页 HTTP 200 + CSRF/Cookie/POST 认证 success + 受保护资源 success（已校验）"
    echo "  防火墙:   ${FIREWALL_ACTIONS[*]}"
    echo "            IPv4=${FIREWALL_V4}；IPv6=${FIREWALL_V6}；持久化=${FIREWALL_PERSISTENCE}；重启后=${FIREWALL_RESTART_NOTE}"
    echo "  私有备份: ${BACKUP_DIR}（root-only；失败恢复方法见 README，非自动回滚）"
    echo "  提示: 外部访问仍需云安全组入方向放行 TCP ${PANEL_PORT}；面板为 HTTP 明文，固定弱口令仅适合测试或受控环境。"
}

main() {
    set -euo pipefail
    trap cleanup_temp_files EXIT
    trap 'exit 130' INT
    trap 'exit 143' TERM

    check_fixed_config
    [ "$(id -u)" -eq 0 ] || die "请使用 root 用户执行"
    require_wrapper_dependencies
    detect_platform
    detect_init
    preflight_port_ownership
    preflight_download_official

    create_private_backup
    retire_old_instance
    install_official_xui
    ensure_service_sqlite_env
    configure_panel
    open_firewall_port "$PANEL_PORT"
    restart_and_verify_service
    verify_panel_auth
    verify_public_selfcheck
    verify_final_service_state
    print_summary "${PUBLIC_IP:-<服务器公网IP>}"
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
    main "$@"
fi
