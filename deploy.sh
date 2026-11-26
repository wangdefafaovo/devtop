#!/usr/bin/env bash
# deploy.sh — devtop 一键部署
# 自动生成密码 → 探测平台 → 选择配置 → 启动容器 → 输出访问地址
#
# 用法：
#   bash deploy.sh                # 标准部署（自动选择 docker-compose.yml / .lite.yml）
#   bash deploy.sh --lite         # 强制使用受限平台配置（无 docker.sock / 无 seccomp）
#   bash deploy.sh --tls          # 叠加 Caddy 自动 HTTPS（需先在 .env 设置 DOMAIN）
#   bash deploy.sh --tunnel       # 部署后用 Cloudflare 快速隧道生成临时公网地址
#   bash deploy.sh --migrate      # 清理旧版 workbuddy-devtop 容器后部署
#   bash deploy.sh --status       # 只打印当前容器状态与访问地址
#
# 兼容 bash 3.2（macOS 自带版本）。
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"
ENV_FILE="$SCRIPT_DIR/.env"

# ---------- 输出工具 ----------
info() { printf '[deploy] %s\n' "$*"; }
warn() { printf '[deploy] ⚠️  %s\n' "$*" >&2; }
die()  { printf '[deploy] ❌ %s\n' "$*" >&2; exit 1; }

usage() {
    cat <<'EOF'
用法: bash deploy.sh [选项]

  （无参数）      标准部署：生成/复用 .env，按环境自动选择 compose 文件
  --lite          强制使用 docker-compose.lite.yml（PaaS / 受管 K8s 等受限平台）
  --tls           叠加 Caddy 反向代理 + 自动 HTTPS（需先在 .env 设置 DOMAIN=...）
  --tunnel        部署后通过 Cloudflare 快速隧道生成临时公网 HTTPS 地址
  --migrate       先清理旧版容器 workbuddy-devtop（数据在 ./config 中不会丢失）
  --status        只查看当前状态与访问地址，不启动任何容器
  -h, --help      显示本帮助

示例:
  bash deploy.sh
  bash deploy.sh --tls --tunnel
  DOMAIN=dev.example.com bash deploy.sh --tls
EOF
}

# ---------- 参数解析 ----------
USE_LITE=0; USE_TLS=0; USE_TUNNEL=0; DO_MIGRATE=0; ONLY_STATUS=0; NEW_DEPLOY=0
for arg in "$@"; do
    case "$arg" in
        --lite)    USE_LITE=1 ;;
        --tls)     USE_TLS=1 ;;
        --tunnel)  USE_TUNNEL=1 ;;
        --migrate) DO_MIGRATE=1 ;;
        --status)  ONLY_STATUS=1 ;;
        -h|--help) usage; exit 0 ;;
        -*) die "未知参数: ${arg}（用 bash deploy.sh --help 查看用法）" ;;
    esac
done

# ---------- 前置检查 ----------
command -v docker >/dev/null 2>&1 || die "未找到 docker，请先安装：https://docs.docker.com/engine/install/"

COMPOSE=()
COMPOSE_DISPLAY=""
if docker compose version >/dev/null 2>&1; then
    COMPOSE=(docker compose); COMPOSE_DISPLAY="docker compose"
elif command -v docker-compose >/dev/null 2>&1; then
    COMPOSE=(docker-compose); COMPOSE_DISPLAY="docker-compose"
else
    die "未找到 Docker Compose（v2 插件或 v1 均可），请先安装"
fi

docker info >/dev/null 2>&1 || die "Docker daemon 未运行或当前用户无权限访问"

# ---------- 小程序 ----------
# 生成 20 位随机密码。
# 注意：原实现用 head /dev/urandom | tr | head -c 在 `set -o pipefail` 下
# 会因 SIGPIPE 触发退出（macOS/Linux 均可能），且 BSD tr 在 UTF-8 locale
# 下报 illegal byte sequence。这里用 openssl（回退 od + LC_ALL=C）规避。
generate_password() {
    local pw=""
    if command -v openssl >/dev/null 2>&1; then
        pw="$(openssl rand -base64 24 2>/dev/null | LC_ALL=C tr -dc 'A-Za-z0-9' | cut -c1-20)"
    fi
    if [ -z "$pw" ] && [ -r /dev/urandom ]; then
        pw="$(LC_ALL=C od -An -tx1 -N16 /dev/urandom 2>/dev/null | LC_ALL=C tr -d ' \n' | cut -c1-20)"
    fi
    [ -n "$pw" ] || die "无法生成随机密码（openssl 与 /dev/urandom 均不可用）"
    printf '%s\n' "$pw"
}

# 解析 .env 为环境变量（只认 KEY=VALUE 行；已存在的环境变量优先，与 compose 一致）
# 不 source 文件，避免执行其中的任意代码。
load_env() {
[ -f "$ENV_FILE" ] || return 0
    while IFS= read -r line || [ -n "$line" ]; do
        case "$line" in
            ''|'#'*) continue ;;   # 空行 / 注释
            *'='*) ;;              # 含 = 的 KV 行继续处理
            *) continue ;;
        esac
        local key="${line%%=*}" val="${line#*=}"
        case "$key" in *[!A-Za-z0-9_]*) continue ;; esac   # 非法变量名跳过
        case "$val" in
            \"*\") val="${val#\"}"; val="${val%\"}" ;;
            \'*\') val="${val#\'}"; val="${val%\'}" ;;
        esac
        # 环境变量已存在且非空时跳过（与 compose 的优先级一致）
        local cur=""
        cur="$(printenv "$key" 2>/dev/null || true)"
        [ -n "$cur" ] && continue
        export "$key=$val"
    done < "$ENV_FILE"
}

# 确保 .env 存在且 PASSWORD 非空
ensure_env() {
    if [ ! -f "$ENV_FILE" ]; then
        local pw=""
        pw="$(generate_password)"
        cat > "$ENV_FILE" <<EOF
# devtop 由 deploy.sh 自动生成（含密码，勿提交仓库）
# 全部可配置项说明见 .env.example；直接往本文件追加同名配置项即可覆盖默认值
CUSTOM_USER=${CUSTOM_USER:-admin}
PASSWORD=${pw}
EOF
        chmod 600 "$ENV_FILE"
        info "已生成 .env（含随机密码）"
        NEW_DEPLOY=1
    fi
    load_env
    # .env 里 PASSWORD 为空时（例如从 .env.example 复制的）自动补一个随机密码
    if [ -z "${PASSWORD:-}" ]; then
        PASSWORD="$(generate_password)"
        export PASSWORD
        local tmp="$ENV_FILE.tmp.$$"
        grep -v '^PASSWORD=' "$ENV_FILE" > "$tmp" 2>/dev/null || true
        printf 'PASSWORD=%s\n' "$PASSWORD" >> "$tmp"
        mv "$tmp" "$ENV_FILE"
        chmod 600 "$ENV_FILE"
        info "已在 .env 中写入新生成的随机密码"
        NEW_DEPLOY=1
    fi
    CUSTOM_USER="${CUSTOM_USER:-admin}"
    export CUSTOM_USER
    # WORKSPACE_DIR 探测：宿主存在 /workspace 则默认挂载它（CloudStudio/WorkBuddy 惯例），
    # 否则用本目录下的 ./workspace（macOS/Win/受限平台安全）
    if [ -z "${WORKSPACE_DIR:-}" ]; then
        if [ -d /workspace ] && [ -w /workspace ]; then
            WORKSPACE_DIR="/workspace"
        else
            WORKSPACE_DIR="./workspace"
        fi
        export WORKSPACE_DIR
    fi
}

# ---------- compose 文件选择 ----------
COMPOSE_FILE=""

pick_compose_file() {
    if [ "$USE_LITE" = "1" ]; then
        COMPOSE_FILE="docker-compose.lite.yml"
        return 0
    fi
    local sock="${DOCKER_SOCK:-/var/run/docker.sock}"
    if [ ! -S "$sock" ]; then
        warn "未检测到 ${sock}，自动改用 docker-compose.lite.yml（容器内无 Docker-in-Docker）"
        COMPOSE_FILE="docker-compose.lite.yml"
        return 0
    fi
    COMPOSE_FILE="docker-compose.yml"
}

# compose 调用封装
DC_ARGS=()
dc() { "${COMPOSE[@]}" "${DC_ARGS[@]}" "$@"; }

# ---------- 旧容器 / 端口冲突处理 ----------
check_legacy_and_port() {
    local current="${CONTAINER_NAME:-devtop}"
    local legacy="workbuddy-devtop"

    if [ "$current" != "$legacy" ]; then
        if docker ps -a --format '{{.Names}}' 2>/dev/null | grep -qx "$legacy"; then
            if [ "$DO_MIGRATE" = "1" ]; then
                info "迁移模式：移除旧容器 ${legacy}（./config 数据不受影响）"
                docker rm -f "$legacy" >/dev/null 2>&1 || true
            else
                warn "检测到旧版容器 ${legacy}。若需迁移到新容器名（${current}）："
                warn "    bash deploy.sh --migrate     # 自动清理旧容器（./config 数据不丢）"
                warn "  或在 .env 中添加 CONTAINER_NAME=${legacy} 以沿用原名（无需迁移）。"
            fi
        fi
    fi

    # 端口占用检查（会与新容器发布冲突）
    local port="${HTTP_PORT:-3000}"
    local owners=""
    owners="$(docker ps --filter "publish=${port}" --format '{{.Names}}' 2>/dev/null | grep -vx "$current" || true)"
    if [ -n "$owners" ]; then
        warn "端口 $port 已被容器占用: $owners"
        warn "若是旧版 devtop，运行 bash deploy.sh --migrate；或改 .env 中 HTTP_PORT"
        if [ "$DO_MIGRATE" = "1" ]; then
            # 迁移模式下已尝试清理，若仍占用则停
            owners="$(docker ps --filter "publish=${port}" --format '{{.Names}}' 2>/dev/null | grep -vx "$current" || true)"
            [ -z "$owners" ] || die "迁移后端口 $port 仍被 $owners 占用，请手动处理"
        fi
    fi
}

# ---------- 健康检查（curl -> wget -> /dev/tcp）----------
# 注意用 127.0.0.1 而非 localhost：Docker 的 0.0.0.0 发布只绑 IPv4，
# 而 localhost 可能优先解析到 ::1 导致误判。
http_ok() {
    local port="$1" code=""
    if command -v curl >/dev/null 2>&1; then
        code="$(curl -s -o /dev/null -w '%{http_code}' --max-time 4 "http://127.0.0.1:${port}/" 2>/dev/null || true)"
        case "$code" in 200|301|302|401|403) return 0 ;; "") return 1 ;; *) return 1 ;; esac
    fi
    if command -v wget >/dev/null 2>&1; then
        code="$(wget -S -q -O /dev/null --timeout=4 "http://127.0.0.1:${port}/" 2>&1 | awk '/HTTP\//{print $2; exit}' || true)"
        case "$code" in 200|301|302|401|403) return 0 ;; *) return 1 ;; esac
    fi
    # 兜底：仅验证 TCP 端口可连接
    (exec 3<>"/dev/tcp/127.0.0.1/${port}") 2>/dev/null
}

wait_healthy() {
    local port="$1" tries="${2:-24}" i=0
    while [ "$i" -lt "$tries" ]; do
        i=$((i+1))
        if http_ok "$port"; then
            info "服务已就绪（${port} 端口响应正常）"
            return 0
        fi
        printf '[deploy] 等待启动... (%d/%d)\n' "$i" "$tries"
        sleep 5
    done
    return 1
}

# ---------- --status 模式 ----------
print_status() {
    local current="${CONTAINER_NAME:-devtop}"
    printf '容器状态: '
    docker ps -a --filter "name=^${current}\$" --format '{{.Names}}  {{.Status}}' 2>/dev/null || echo "未找到容器 $current"
    echo ""
    cat deploy-info.txt 2>/dev/null || echo "（无 deploy-info.txt）"
}

# ---------- 主流程 ----------
main() {
    ensure_env

    if [ "$ONLY_STATUS" = "1" ]; then
        print_status
        exit 0
    fi

    pick_compose_file
    DC_ARGS=(-f "$COMPOSE_FILE")

    if [ "$USE_TLS" = "1" ]; then
        if [ "$COMPOSE_FILE" = "docker-compose.lite.yml" ]; then
            die "--tls 只支持标准配置。受限平台请自行配置外部反代（PUBLIC_URL 指定入口）"
        fi
        [ -n "${DOMAIN:-}" ] || die "使用 --tls 需先在 .env 设置 DOMAIN=dev.example.com（域名已解析到本机且 80/443 可用）"
        DC_ARGS+=(-f docker-compose.tls.yml)
    fi

    check_legacy_and_port

    # 配置校验：有问题时给出能理解的报错而不是根因不明的退出码
    info "校验配置：$COMPOSE_DISPLAY ${DC_ARGS[*]}"
    if ! dc config -q 2>/tmp/devtop-config-err.$$ ; then
        die "compose 配置校验失败：$(cat /tmp/devtop-config-err.$$ 2>/dev/null | head -3; rm -f /tmp/devtop-config-err.$$)"
    fi
    rm -f /tmp/devtop-config-err.$$

    info "启动容器（首次会拉取镜像，耐心等待）..."
    dc up -d

    local port="${HTTP_PORT:-3000}"
    if wait_healthy "$port"; then
        : # 就绪
    elif docker ps --format '{{.Names}}' 2>/dev/null | grep -qx "${CONTAINER_NAME:-devtop}"; then
        warn "健康检查超时，但容器仍在运行 —— 可能仍在初始化（首次启动要装依赖）。"
        warn "可稍等 1-2 分钟直接访问；查看进度: $COMPOSE_DISPLAY -f $COMPOSE_FILE logs -f"
    else
        die "容器未能正常运行。排查: $COMPOSE_DISPLAY -f $COMPOSE_FILE logs --tail 50"
    fi

    # ---------- 生成访问地址 ----------
    local access_url=""
    if [ -f "$SCRIPT_DIR/scripts/resolve-access-url.sh" ]; then
        access_url="$(bash "$SCRIPT_DIR/scripts/resolve-access-url.sh" "$port" 2>/dev/null | tail -1)"
    fi
    if [ -z "$access_url" ] && [ -n "${X_IDE_SPACE_KEY:-}" ]; then
        access_url="https://webview.e2b.${X_IDE_PREVIEW_DOMAIN}/?x-cs-sandbox-id=${X_IDE_SPACE_KEY}&x-cs-sandbox-port=${port}"
    fi
    [ -n "$access_url" ] || access_url="http://localhost:${port}"

    # ---------- 可选：Cloudflare 隧道 ----------
    local tunnel_note=""
    if [ "$USE_TUNNEL" = "1" ]; then
        if [ -f "$SCRIPT_DIR/deploy/tunnel.sh" ]; then
            info "创建 Cloudflare 快速隧道..."
            bash "$SCRIPT_DIR/deploy/tunnel.sh" --background "$port" || warn "隧道创建失败，请稍后重试或手动执行 bash deploy/tunnel.sh $port"
            if [ -f "$SCRIPT_DIR/deploy/tunnel/url.txt" ] && [ -s "$SCRIPT_DIR/deploy/tunnel/url.txt" ]; then
                tunnel_note="$(cat "$SCRIPT_DIR/deploy/tunnel/url.txt")"
                access_url="$tunnel_note"
            fi
        else
            warn "缺少 deploy/tunnel.sh，跳过隧道"
        fi
    fi

    # ---------- 输出 ----------
    echo ""
    echo "================================================"
    echo "  ✅ devtop 部署完成"
    echo "================================================"
    echo ""
    echo "  🔗 访问地址：${access_url}"
    echo "  🔑 用户名：${CUSTOM_USER:-admin}"
    echo "  🔑 密码：${PASSWORD}"
    echo ""
    if [ "$NEW_DEPLOY" = "1" ]; then
        echo "  💾 凭据已保存在 .env 与 deploy-info.txt 中"
    fi
    if [ "$USE_TLS" = "1" ]; then
        echo "  🔒 已叠加 Caddy，正式地址: https://${DOMAIN}"
    fi
    if [ -n "$tunnel_note" ]; then
        echo "  🌐 隧道地址（临时）: ${tunnel_note}"
        echo "     停止隧道: bash deploy/tunnel.sh --stop"
    fi
    echo ""
    echo "  💡 首次加载桌面约需 10-20 秒；登录后即可使用。"
    echo ""
    echo "  🛠️ 常用命令:"
    echo "     $COMPOSE_DISPLAY -f $COMPOSE_FILE ps          # 查看状态"
    echo "     $COMPOSE_DISPLAY -f $COMPOSE_FILE logs -f     # 实时日志"
    echo "     $COMPOSE_DISPLAY -f $COMPOSE_FILE down        # 停止并移除容器"
    echo "     bash deploy.sh --status                       # 随时查看访问信息"
    echo "================================================"
    echo ""

    # ---------- 落盘 deploy-info.txt ----------
    cat > deploy-info.txt <<EOF
============================================================
devtop 部署信息（$COMPOSE_FILE$( [ "$USE_TLS" = "1" ] && echo " + tls")）
============================================================

🔗 访问地址: ${access_url}$( [ "$USE_TLS" = "1" ] && printf '\n🔒 HTTPS 地址: https://%s' "${DOMAIN}" )
🔑 用户名: ${CUSTOM_USER:-admin}
🔑 密码: ${PASSWORD}

🐳 容器名: ${CONTAINER_NAME:-devtop}
🐳 镜像: $(grep -E '^DEVTOP_IMAGE=' "$ENV_FILE" 2>/dev/null | cut -d= -f2- || echo docker.cnb.cool/fuliai/devtop/base:1.8)

🛠️ 常用运维命令（在 $(pwd) 执行）:
  $COMPOSE_DISPLAY -f $COMPOSE_FILE ps                            # 查看状态
  $COMPOSE_DISPLAY -f $COMPOSE_FILE logs -f                       # 实时日志
  $COMPOSE_DISPLAY -f $COMPOSE_FILE restart                       # 重启
  $COMPOSE_DISPLAY -f $COMPOSE_FILE down                          # 停止
  $COMPOSE_DISPLAY -f $COMPOSE_FILE up -d                         # 启动
  docker exec -it ${CONTAINER_NAME:-devtop} /bin/bash             # 进容器 shell

============================================================
EOF
}

main