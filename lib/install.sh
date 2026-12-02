#!/bin/bash

# 安装模块

get_arch() {

    case "$(uname -m)" in
        x86_64)
            ARCH="amd64"
            ;;
        aarch64)
            ARCH="arm64"
            ;;
        armv7l)
            ARCH="armv7"
            ;;
        *)
            error "暂不支持架构：$(uname -m)"
            return 1
            ;;
    esac
}

show_current_version() {

    echo

    if [ -x "$SINGBOX_BIN" ]; then

        info "当前已安装版本："

        "$SINGBOX_BIN" version

    else

        warn "未安装 sing-box"

    fi

    pause
}

install_dependencies() {

    info "更新软件源..."

    apt update

    info "安装依赖..."

    apt install -y \
        curl \
        wget \
        jq \
        unzip \
        tar \
        iproute2 \
        iptables \
        nftables \
        ca-certificates

    ok "依赖安装完成"
}

download_release() {

    VERSION="$1"

    get_arch || return 1

    URL="https://github.com/SagerNet/sing-box/releases/download/${VERSION}/sing-box-${VERSION#v}-linux-${ARCH}.tar.gz"

    info "下载："

    echo "$URL"

    sbx_download_dir="$(mktemp -d /tmp/sbx-singbox.XXXXXX)" || {
        error "无法创建下载临时目录"
        return 1
    }
    sbx_archive="$sbx_download_dir/sing-box.tar.gz"

    _sbx_try_release_download() {
        local url="$1"
        local use_proxy="$2"

        rm -f "$sbx_archive"
        if [ "$use_proxy" = "1" ]; then
            sbx_curl_download "$sbx_archive" "$url" || return 1
        else
            (
                unset http_proxy https_proxy HTTP_PROXY HTTPS_PROXY
                export SBX_DOWNLOAD_PROXY_READY=1
                sbx_curl_download "$sbx_archive" "$url"
            ) || return 1
        fi

        tar -tzf "$sbx_archive" >/dev/null 2>&1
    }

    if ! _sbx_try_release_download "$URL" 1; then
        warn "代理下载失败，尝试 gh-proxy 镜像..."
        if ! _sbx_try_release_download "https://gh-proxy.com/$URL" 0; then
            warn "镜像下载失败，尝试 GitHub 直连..."
            if ! _sbx_try_release_download "$URL" 0; then
                rm -rf "$sbx_download_dir"
                sbx_download_dir=""
                sbx_archive=""
                error "下载失败或压缩包校验失败"
                return 1
            fi
        fi
    fi

    return 0
}

install_binary() {

    local extract_dir

    if [ -z "${sbx_download_dir:-}" ] || [ ! -d "$sbx_download_dir" ]; then
        error "下载临时目录不存在，请重新下载"
        return 1
    fi

    extract_dir="$sbx_download_dir/extract"
    mkdir -p "$extract_dir" || {
        rm -rf "$sbx_download_dir"
        sbx_download_dir=""
        sbx_archive=""
        error "无法创建解压目录"
        return 1
    }

    if ! tar -xf "$sbx_archive" -C "$extract_dir"; then
        rm -rf "$sbx_download_dir"
        sbx_download_dir=""
        sbx_archive=""
        error "解压失败"
        return 1
    fi

    if ! install -m 755 \
        "$extract_dir"/*/sing-box \
        "$SINGBOX_BIN"; then
        rm -rf "$sbx_download_dir"
        sbx_download_dir=""
        sbx_archive=""
        error "安装 sing-box 失败"
        return 1
    fi

    rm -rf "$sbx_download_dir"
    sbx_download_dir=""
    sbx_archive=""

    ok "安装完成"
    return 0
}

install_latest() {
    local fresh_install=0
    [ -x "$SINGBOX_BIN" ] || fresh_install=1
    check_system || return
    install_dependencies
    create_directory
    enable_forward
    check_tun

    info "获取最新版本..."

    VERSION=$(sbx_curl -s \
        https://api.github.com/repos/SagerNet/sing-box/releases/latest \
        | jq -r '.tag_name')

    if [ -z "$VERSION" ] || [ "$VERSION" = "null" ]; then
        error "获取版本失败"
        pause
        return
    fi

    echo
    echo "最新版本：$VERSION"

    download_release "$VERSION" || {
        pause
        return
    }

    install_binary || {
        pause
        return 1
    }
    if [ "$fresh_install" -eq 1 ]; then
        first_install_setup
    else
        create_service
        prepare_singbox_route_config
        systemctl daemon-reload
        restart_service
        if systemctl is-active --quiet "$SERVICE_NAME"; then
            ok "Sing-box 已覆盖更新并重启"
        else
            error "Sing-box 覆盖更新后启动失败"
            journalctl -u "$SERVICE_NAME" -n 50 --no-pager
        fi
        pause
    fi
}

get_latest_sbx_version() {
    local latest="${DASH_SBX_LATEST:-${SBX_LATEST_VERSION:-}}" cache_file json

    latest="${latest#v}"
    if ! [[ "$latest" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
        cache_file="${DASH_CACHE_DIR:-${SBX_DASHBOARD_CACHE_DIR:-/opt/sbx/data}}/version-cache"
        latest="$(sed -n 's/^sbx=v*//p' "$cache_file" 2>/dev/null | head -n1)"
    fi

    json="$(SBX_DOWNLOAD_TIMEOUT=20 sbx_curl -sS \
        'https://api.github.com/repos/driftbottle61/sbx/tags?per_page=100' 2>/dev/null || true)"
    if printf '%s' "$json" | jq -e 'type == "array"' >/dev/null 2>&1; then
        latest="$(printf '%s' "$json" \
            | jq -r '.[].name | select(test("^v[0-9]+\\.[0-9]+\\.[0-9]+$"))' \
            | sort -V | tail -n1)"
    fi

    latest="${latest#v}"
    [[ "$latest" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] && printf 'v%s\n' "$latest"
}

update_sbx() {
    local current_version="${SBX_VERSION:-未知}" latest_version installer

    latest_version="$(get_latest_sbx_version)"
    [ -n "$latest_version" ] || latest_version="未知"

    [ "$current_version" = "未知" ] || current_version="v${current_version#v}"
    [ "$latest_version" = "未知" ] || latest_version="v${latest_version#v}"

    if [ "$latest_version" = "未知" ]; then
        warn "无法获取 SBX 最新版本，请检查网络连接"
        pause
        return
    fi
    if [ "$current_version" != "未知" ] && [ "$(printf '%s\n' "${current_version#v}" "${latest_version#v}" | sort -V | tail -1)" = "${current_version#v}" ]; then
        ok "SBX 已是最新版本：$current_version"
        pause
        return
    fi

    echo
    echo "当前 SBX 版本：$current_version"
    echo "最新 SBX 版本：$latest_version"
    read -r -p "确认更新 SBX 管理器？[y/N]：" answer
    case "${answer,,}" in
        y|yes) ;;
        *) info "已取消更新"; return ;;
    esac

    info "正在下载并安装 SBX $latest_version..."
    installer=$(mktemp /tmp/sbx-update.XXXXXX)
    if sbx_curl -fsSL https://raw.githubusercontent.com/driftbottle61/sbx/main/install.sh \
        -o "$installer" && bash "$installer" --skip-deps --ref "$latest_version"; then
        ok "SBX 更新完成，请重新进入管理器"
    else
        error "SBX 更新失败，原安装和配置应保持不变"
    fi
    rm -f "$installer"
    pause
}

install_custom() {
    local fresh_install=0
    [ -x "$SINGBOX_BIN" ] || fresh_install=1
    check_system || return
    install_dependencies
    create_directory
    enable_forward
    check_tun

    echo

    read -p "请输入版本号(例如1.13.14)： " VERSION

    [ -z "$VERSION" ] && return

    [[ "$VERSION" != v* ]] && VERSION="v$VERSION"

    download_release "$VERSION" || {
        pause
        return
    }

    install_binary
    if [ "$fresh_install" -eq 1 ]; then
        first_install_setup
    else
        create_service
        prepare_singbox_route_config
        systemctl daemon-reload
        restart_service
        if systemctl is-active --quiet "$SERVICE_NAME"; then
            ok "Sing-box 已覆盖更新并重启"
        else
            error "Sing-box 覆盖更新后启动失败"
            journalctl -u "$SERVICE_NAME" -n 50 --no-pager
        fi
        pause
    fi
}

# Complete the interactive first-install flow. Upgrades do not enter this
# function, so existing subscriptions and service settings remain untouched.
first_install_setup(){
    local enable_boot="" tproxy_url tun_url

    echo
    echo "首次安装向导"
    read -r -p "请输入 TProxy 配置 URL：" tproxy_url
    read -r -p "请输入 TUN 配置 URL：" tun_url
    if [ -z "$tproxy_url" ] || [ -z "$tun_url" ]; then
        warn "两条配置 URL 都不能为空"
        return 1
    fi
    set_config_urls "$tproxy_url" "$tun_url"

    if command -v configure_route_mode_after_install >/dev/null 2>&1; then
        configure_route_mode_after_install
    fi

    read -r -p "是否设置 sing-box 开机自动启动？[Y/n]：" enable_boot
    case "${enable_boot,,}" in
        n|no) info "稍后可在服务管理中启用开机启动" ;;
        *) enable_boot="yes" ;;
    esac

    # Route preparation must happen before the unit is generated.
    create_service

    update_config

    if [ "$enable_boot" = "yes" ]; then
        enable_service
    else
        disable_service
    fi

    systemctl daemon-reload
    restart_service
    if systemctl is-active --quiet "$SERVICE_NAME"; then
        ok "Sing-box systemd 服务已启动"
    else
        error "Sing-box systemd 服务启动失败"
        journalctl -u "$SERVICE_NAME" -n 50 --no-pager
        return 1
    fi
    ok "首次安装配置完成，正在进入 SBX 状态面板"
}

show_release_list() {

    local api_url="https://api.github.com/repos/SagerNet/sing-box/tags?per_page=20"
    local json api_message

    echo

    info "最近20个版本"

    if ! json=$(sbx_curl -sS "$api_url" 2>/dev/null) || [ -z "$json" ]; then
        error "获取版本列表失败：GitHub API 无响应"
        pause
        return 1
    fi

    if ! printf '%s\n' "$json" | jq -e 'type == "array"' >/dev/null 2>&1; then
        api_message=$(printf '%s\n' "$json" | jq -r '.message // empty' 2>/dev/null)
        if [ -n "$api_message" ]; then
            error "获取版本列表失败：$api_message"
        else
            error "获取版本列表失败：GitHub API 返回了非 JSON 内容（可能被代理或网络拦截）"
        fi
        pause
        return 1
    fi

    printf '%s\n' "$json" | jq -r '.[].name'

    pause
}

install_menu() {

while true
do

clear

cat <<EOF

=============================
      Sing-box 安装管理
=============================

1. 安装最新版

2. 安装指定版本

3. 查看最近20个版本

4. 查看当前版本

0. 返回

=============================

EOF

read -p "请选择：" NUM

case "$NUM" in

1)

install_latest

;;

2)

install_custom

;;

3)

show_release_list

;;

4)

show_current_version

;;

0)

return

;;

*)

warn "输入错误"

pause

;;

esac

done

}
