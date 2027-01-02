#!/bin/bash
# 根目录兼容转发壳：保留旧链接可用，转发到 3x-ui/install-3x-ui.sh
set -euo pipefail

TARGET_URL="https://raw.githubusercontent.com/qq48674431/1v7-sing-box-3x-ui-L2/main/3x-ui/install-3x-ui.sh"

printf '[提示] 根目录 install-3x-ui.sh 已迁移为兼容转发壳，推荐改用新路径：\n' >&2
printf '  bash <(curl -fsSL %s)\n' "$TARGET_URL" >&2

if ! command -v curl >/dev/null 2>&1; then
    printf '[错误] 缺少 curl，无法拉取 %s\n' "$TARGET_URL" >&2
    exit 1
fi

tmp_script="$(mktemp "${TMPDIR:-/tmp}/3x-ui-install.XXXXXX")" || {
    printf '[错误] 无法创建临时文件\n' >&2
    exit 1
}
cleanup() {
    rm -f "$tmp_script"
}
trap cleanup EXIT INT TERM
chmod 600 "$tmp_script"

curl_status=0
http_code="$(curl --fail --silent --show-error --location \
    --proto '=https' --tlsv1.2 \
    --connect-timeout 15 --max-time 60 \
    --output "$tmp_script" --write-out '%{http_code}' \
    "$TARGET_URL")" || curl_status=$?

case "${http_code:-000}" in
2[0-9][0-9]) ;;
*)
    printf '[错误] 下载失败: %s (HTTP %s, curl exit %s)\n' \
        "$TARGET_URL" "${http_code:-000}" "$curl_status" >&2
    exit 1
    ;;
esac

if [ "$curl_status" -ne 0 ] || [ ! -s "$tmp_script" ]; then
    printf '[错误] 下载失败: %s (HTTP %s, curl exit %s)\n' \
        "$TARGET_URL" "${http_code:-000}" "$curl_status" >&2
    exit 1
fi

if ! bash -n "$tmp_script"; then
    printf '[错误] 下载的脚本语法检查失败: %s (HTTP %s)\n' \
        "$TARGET_URL" "${http_code:-000}" >&2
    exit 1
fi

rc=0
if [ "$#" -gt 0 ]; then
    bash "$tmp_script" "$@" || rc=$?
else
    bash "$tmp_script" || rc=$?
fi
exit "$rc"
