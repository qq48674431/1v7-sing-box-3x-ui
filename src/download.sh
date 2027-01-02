# Keep the bootstrap helpers in install.sh in sync with these download helpers.
fetch_file() {
    local url=$1 target=$2 http_status curl_status=0
    [[ -n ${proxy:-} ]] && export https_proxy=$proxy
    http_status=$(curl --fail --silent --show-error --location \
        --connect-timeout 15 --max-time "${3:-300}" \
        --output "$target.part" --write-out '%{http_code}' "$url") || curl_status=$?
    if [[ $curl_status == 0 && $http_status == 2[0-9][0-9] && -s $target.part ]]; then
        if mv -f "$target.part" "$target"; then
            return 0
        fi
    fi
    rm -f "$target.part"
    printf '下载失败: %s (HTTP %s, curl exit %s). 请检查网络、curl 和 ca-certificates；不会跳过证书校验。\n' \
        "$url" "${http_status:-000}" "$curl_status" >&2
    return 1
}

get_release_version() {
    local repo=$1 pattern=$2 fallback=${3:-} metadata version=
    metadata=$(mktemp) || return 1
    if fetch_file "https://api.github.com/repos/$repo/releases/latest" "$metadata" 30; then
        version=$(sed -n 's/.*"tag_name"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$metadata")
    fi
    rm -f "$metadata"
    if [[ ! $version =~ $pattern ]]; then
        if [[ -z $fallback ]]; then
            printf '无法获取稳定版本: https://api.github.com/repos/%s/releases/latest\n' "$repo" >&2
            return 1
        fi
        printf '无法获取 %s 最新稳定版，回退到 %s。\n' "$repo" "$fallback" >&2
        version=$fallback
    fi
    printf '%s\n' "$version"
}

get_latest_version() {
    local repo pattern='^v[0-9]+\.[0-9]+\.[0-9]+$' fallback=
    case $1 in
    core)
        name=$is_core_name
        repo=$is_core_repo
        fallback=v1.14.13
        ;;
    sh)
        name="$is_core_name 脚本"
        repo=$is_sh_repo
        pattern='^v[0-9]+(\.[0-9]+)*$'
        ;;
    caddy)
        name="Caddy"
        repo=$is_caddy_repo
        ;;
    esac
    latest_ver=$(get_release_version "$repo" "$pattern" "$fallback") || {
        err "获取 ${name} 最新版本失败."
        return 1
    }
    unset name
}
download() {
    latest_ver=${2:-}
    if [[ ! $latest_ver ]]; then
        get_latest_version "$1" || return 1
    fi
    # tmp dir
    tmpdir=$(mktemp -u)
    [[ ! $tmpdir ]] && {
        tmpdir=/tmp/tmp-$RANDOM
    }
    mkdir -p $tmpdir
    case $1 in
    core)
        name=$is_core_name
        tmpfile=$tmpdir/$is_core.tar.gz
        link="https://github.com/${is_core_repo}/releases/download/${latest_ver}/${is_core}-${latest_ver#v}-linux-${is_arch}.tar.gz"
        download_file || return 1
        tar zxf $tmpfile --strip-components 1 -C $is_core_dir/bin
        chmod +x $is_core_bin
        ;;
    sh)
        name="$is_core_name 脚本"
        tmpfile=$tmpdir/sh.tar.gz
        link="https://github.com/${is_sh_repo}/releases/download/${latest_ver}/code.tar.gz"
        download_file || return 1
        tar zxf $tmpfile -C $is_sh_dir
        chmod +x $is_sh_bin ${is_sh_bin/$is_core/sb}
        ;;
    caddy)
        name="Caddy"
        tmpfile=$tmpdir/caddy.tar.gz
        # https://github.com/caddyserver/caddy/releases/download/v2.6.4/caddy_2.6.4_linux_amd64.tar.gz
        link="https://github.com/${is_caddy_repo}/releases/download/${latest_ver}/caddy_${latest_ver:1}_linux_${is_arch}.tar.gz"
        download_file || return 1
        tar zxf $tmpfile -C $tmpdir
        cp -f $tmpdir/caddy $is_caddy_bin
        chmod +x $is_caddy_bin
        ;;
    esac
    rm -rf $tmpdir
    unset latest_ver
}
download_file() {
    if ! fetch_file "$link" "$tmpfile"; then
        rm -rf "$tmpdir"
        err "\n下载 ${name} 失败.\n"
        return 1
    fi
    if ! tar tzf "$tmpfile" >/dev/null 2>&1; then
        rm -rf "$tmpdir"
        err "下载文件不是有效的 tar.gz: $link"
        return 1
    fi
}
