#!/usr/bin/env bash
# tunnel.sh — Cloudflare 快速隧道：无公网 IP 也秒得公网 HTTPS 地址
#
# 场景：NAS、家里小主机、内网服务器、PaaS 上无法自定义入口等一切没有
#       现成公网地址的环境。
#
# 用法：
#   bash deploy/tunnel.sh [端口]            # 前台运行，Ctrl-C 停止（人类终端用）
#   bash deploy/tunnel.sh --background [端口]  # 后台运行，打印 URL 后退出（AI/脚本用）
#   bash deploy/tunnel.sh --url            # 查看后台隧道的当前 URL
#   bash deploy/tunnel.sh --stop           # 停止后台隧道
#
# 说明：
#   - quick tunnel 生成 *.trycloudflare.com 的临时地址，无需注册 Cloudflare 账号
#   - 地址随机且重启后变化；长期使用建议用 Caddy + 自有域名（见 vps-install.sh）
#   - Cloudflare 对长时间无数据交互的 WebSocket 会主动断开：桌面挂机很久后
#     若连接失效，刷新页面即可（服务本身不受影响）
#   - 首次运行会自动下载 cloudflared（约 30MB，GitHub 下载，失败可手动放置）
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
RUN_DIR="$SCRIPT_DIR/tunnel"
PID_FILE="$RUN_DIR/cloudflared.pid"
URL_FILE="$RUN_DIR/url.txt"
LOG_FILE="$RUN_DIR/cloudflared.log"

MODE="foreground"
PORT="${PORT:-3000}"

# ---------- 参数 ----------
for arg in "$@"; do
    case "$arg" in
        --background|-b) MODE="background" ;;
        --url|-u)    MODE="url" ;;
        --stop|-s)   MODE="stop" ;;
        --status)    MODE="url" ;;
        -h|--help)
            echo "用法见脚本头部注释"; exit 0 ;;
        -*)
            echo "[tunnel] 未知参数: $arg" >&2; exit 1 ;;
        *)
            PORT="$arg" ;;
    esac
done
export PORT
mkdir -p "$RUN_DIR"

info() { printf '[tunnel] %s\n' "$*"; }
die()  { printf '[tunnel] ❌ %s\n' "$*" >&2; exit 1; }

# ---------- 定位 / 准备 cloudflared ----------
find_cloudflared() {
    for cand in "$RUN_DIR/cloudflared" "$SCRIPT_DIR/../cloudflared"; do
        [ -x "$cand" ] && { CLOUDFLARED="$cand"; return 0; }
    done
    if command -v cloudflared >/dev/null 2>&1; then
        CLOUDFLARED="$(command -v cloudflared)"
        return 0
    fi
    CLOUDFLARED=""
    return 1
}

download_cloudflared() {
    local os arch url dst
    os="$(uname -s | tr '[:upper:]' '[:lower:]')"
    arch="$(uname -m)"
    case "$arch" in
        x86_64|amd64) arch="amd64" ;;
        aarch64|arm64) arch="arm64" ;;
        *) die "不支持的架构: $arch" ;;
    esac
    case "$os" in
        linux) ;;
        darwin) ;;
        *) die "不支持的 OS: $os" ;;
    esac
    url="https://github.com/cloudflare/cloudflared/releases/latest/download/cloudflared-${os}-${arch}"
    dst="$RUN_DIR/cloudflared"
    info "下载 cloudflared（约 30MB）: $url"
    info "若下载失败可手动下载后放到 $dst"
    if command -v curl >/dev/null 2>&1; then
        curl -fSL --connect-timeout 20 "$url" -o "$dst"
    elif command -v wget >/dev/null 2>&1; then
        wget -q "$url" -O "$dst"
    else
        die "未找到 curl 或 wget，无法下载"
    fi
    chmod +x "$dst"
    CLOUDFLARED="$dst"
    info "cloudflared 就绪"
}

ensure_cloudflared() {
    if ! find_cloudflared; then
        download_cloudflared || die "cloudflared 获取失败"
    fi
}

running_pid() {
    [ -f "$PID_FILE" ] || return 1
    local pid
    pid="$(cat "$PID_FILE" 2>/dev/null || true)"
    [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null
}

# ---------- 子命令 ----------
do_url() {
    if [ -f "$URL_FILE" ]; then
        cat "$URL_FILE"
        exit 0
    fi
    die "无后台隧道。先运行: bash deploy/tunnel.sh --background"
}

do_stop() {
    if running_pid; then
        kill "$(cat "$PID_FILE")" 2>/dev/null || true
        sleep 1
        local pid
        pid="$(cat "$PID_FILE" 2>/dev/null || true)"
        kill -9 "$pid" 2>/dev/null || true
        info "隧道已停止"
    else
        info "没有运行中的后台隧道"
    fi
    rm -f "$PID_FILE" "$URL_FILE"
    exit 0
}

# ---------- 后台模式 ----------
do_background() {
    if running_pid; then
        info "隧道已在运行"
        [ -f "$URL_FILE" ] && cat "$URL_FILE"
        exit 0
    fi
    ensure_cloudflared
    rm -f "$URL_FILE" "$LOG_FILE"
    "$CLOUDFLARED" tunnel --url "http://127.0.0.1:${PORT}" --no-autoupdate > "$LOG_FILE" 2>&1 &
    echo $! > "$PID_FILE"
    info "等待隧道建立..."
    local url="" i
    for i in $(seq 1 12); do
        # quick tunnel 的域名可能带下划线子域，用宽松匹配
        url="$(grep -m1 -oE 'https://[a-zA-Z0-9._-]+\.trycloudflare\.com' "$LOG_FILE" 2>/dev/null || true)"
        if [ -n "$url" ]; then
            printf '%s\n' "$url" > "$URL_FILE"
            info "隧道已建立: $url"
            exit 0
        fi
        if ! running_pid; then
            die "cloudflared 提前退出，日志: $(tail -5 "$LOG_FILE" 2>/dev/null || true)"
        fi
        sleep 2
    done
    die "30 秒内未取到隧道地址，请查看日志: $LOG_FILE"
}

# ---------- 前台模式 ----------
do_foreground() {
    ensure_cloudflared
    info "建立隧道到 127.0.0.1:${PORT}（Ctrl-C 停止）..."
    exec "$CLOUDFLARED" tunnel --url "http://127.0.0.1:${PORT}" --no-autoupdate
}

case "$MODE" in
    url)        do_url ;;
    stop)       do_stop ;;
    background) do_background ;;
    foreground) do_foreground ;;
esac