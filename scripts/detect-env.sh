#!/usr/bin/env bash
# detect-env.sh — 检测当前运行平台与可用的部署方式
#
# 输出机器可读的 key=value（stdout），供 AI Agent / 部署脚本判断用；
# 人类可读提示可在需要时用 --human 查看。
#
# 用法：
#   bash scripts/detect-env.sh          # 输出 key=value
#   bash scripts/detect-env.sh --human  # 输出人类可读的部署建议
#
# 兼容 bash 3.2（macOS 自带版本）。
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ENV_FILE="$SCRIPT_DIR/../.env"

# ---------- 平台判定 ----------
PLATFORM="unknown"
if [ -n "${X_IDE_SPACE_KEY:-}" ]; then
    PLATFORM="cloudstudio"
elif [ "${CODESPACES:-}" = "true" ]; then
    PLATFORM="codespaces"
elif [ -n "${GITPOD_WORKSPACE_ID:-}" ]; then
    PLATFORM="gitpod"
elif [ -n "${KUBERNETES_SERVICE_HOST:-}" ]; then
    PLATFORM="kubernetes"
elif [ -n "${RAILWAY_ENVIRONMENT:-}" ] || [ -n "${RAILWAY_PUBLIC_DOMAIN:-}" ]; then
    PLATFORM="railway"
elif [ -n "${RENDER:-}" ] || [ -n "${RENDER_EXTERNAL_URL:-}" ]; then
    PLATFORM="render"
elif [ -n "${FLY_APP_NAME:-}" ]; then
    PLATFORM="fly"
elif [ -n "${ZEABUR_WEB_URL:-}" ] || [ -n "${ZEABUR:-}" ]; then
    PLATFORM="zeabur"
elif [ -n "${KOYEB_PUBLIC_DOMAIN:-}" ] || [ -n "${KOYEB_APP_NAME:-}" ]; then
    PLATFORM="koyeb"
fi

# ---------- 能力检测 ----------
HAS_DOCKER=0
if command -v docker >/dev/null 2>&1 && docker info >/dev/null 2>&1; then
    HAS_DOCKER=1
fi

COMPOSE_CMD=""
if command -v docker >/dev/null 2>&1 && docker compose version >/dev/null 2>&1; then
    COMPOSE_CMD="docker compose"
elif command -v docker-compose >/dev/null 2>&1; then
    COMPOSE_CMD="docker-compose"
fi

HAS_DOCKER_SOCK=0
# 注意 DOCKER_SOCK 可被 .env 覆盖，逐一尝试候选路径
_sock_candidates="/var/run/docker.sock"
_env_sock="$(grep -E '^DOCKER_SOCK=' "$ENV_FILE" 2>/dev/null | tail -1 | cut -d= -f2- || true)"
[ -n "$_env_sock" ] && _sock_candidates="$_env_sock"
for _s in $_sock_candidates; do
    if [ -S "$_s" ]; then HAS_DOCKER_SOCK=1; break; fi
done

HAS_KUBECTL=0
if command -v kubectl >/dev/null 2>&1 && kubectl config current-context >/dev/null 2>&1; then
    HAS_KUBECTL=1
fi

ENV_FILE_EXISTS=0
[ -f "$ENV_FILE" ] && ENV_FILE_EXISTS=1

# ---------- 资源检测（DEPLOY.md 红线第 4 条：内存 ≥4GB、磁盘 ≥10GB）----------
CPU_CORES=""
MEM_TOTAL_MB=""
DISK_FREE_GB=""

case "$(uname -s 2>/dev/null)" in
    Linux)
        CPU_CORES="$(nproc 2>/dev/null || true)"
        [ -n "$CPU_CORES" ] || CPU_CORES="$(grep -c '^processor' /proc/cpuinfo 2>/dev/null || true)"
        MEM_TOTAL_MB="$(awk '/^MemTotal:/{printf "%d", $2/1024}' /proc/meminfo 2>/dev/null || true)"
        ;;
    Darwin)
        CPU_CORES="$(sysctl -n hw.ncpu 2>/dev/null || true)"
        MEM_TOTAL_MB="$(sysctl -n hw.memsize 2>/dev/null | awk '{printf "%d", $1/1048576}' || true)"
        ;;
esac
DISK_FREE_GB="$(df -Pk "$SCRIPT_DIR/.." 2>/dev/null | awk 'NR==2{printf "%d", $4/1048576}' || true)"

# 数字字段一律用 2>/dev/null 保护，非数字/缺失时跳过比较
RESOURCE_OK=1
[ -n "$MEM_TOTAL_MB" ] && [ "$MEM_TOTAL_MB" -lt 3800 ] 2>/dev/null && RESOURCE_OK=0
[ -n "$DISK_FREE_GB" ] && [ "$DISK_FREE_GB" -lt 10 ] 2>/dev/null && RESOURCE_OK=0

# ---------- 推荐部署方式 ----------
RECOMMENDED_COMPOSE="docker-compose.yml"
[ "$HAS_DOCKER_SOCK" = "0" ] && RECOMMENDED_COMPOSE="docker-compose.lite.yml"

RECOMMENDED_COMMAND=""
if [ "$PLATFORM" = "kubernetes" ] && [ "$HAS_KUBECTL" = "1" ]; then
    RECOMMENDED_COMMAND="kubectl apply -k ."
elif [ "$HAS_DOCKER" = "1" ] && [ -n "$COMPOSE_CMD" ]; then
    RECOMMENDED_COMMAND="bash deploy.sh"
fi

# ---------- 输出 ----------
if [ "${1:-}" = "--human" ]; then
    echo "=== devtop 环境探测 ==="
    case "$PLATFORM" in
        cloudstudio) echo "平台: WorkBuddy / CloudStudio 沙箱" ;;
        codespaces)  echo "平台: GitHub Codespaces" ;;
        gitpod)      echo "平台: Gitpod" ;;
        kubernetes)  echo "平台: Kubernetes 集群" ;;
        railway)     echo "平台: Railway" ;;
        render)      echo "平台: Render" ;;
        fly)         echo "平台: Fly.io" ;;
        zeabur)      echo "平台: Zeabur" ;;
        koyeb)       echo "平台: Koyeb" ;;
        *)           echo "平台: 通用 Linux / 本机（无云平台特征变量）" ;;
    esac
    echo "Docker: $([ "$HAS_DOCKER" = 1 ] && echo 可用 || echo 不可用)"
    echo "Compose: ${COMPOSE_CMD:-不可用}"
    echo "docker.sock: $([ "$HAS_DOCKER_SOCK" = 1 ] && echo 存在 || echo 不存在)"
    echo "kubectl: $([ "$HAS_KUBECTL" = 1 ] && echo 可用 || echo 不可用)"
    echo "已存在 .env: $([ "$ENV_FILE_EXISTS" = 1 ] && echo 是 || echo 否)"
    echo "CPU 核心: ${CPU_CORES:-未知}"
    echo "内存: ${MEM_TOTAL_MB:-未知} MB"
    echo "磁盘可用: ${DISK_FREE_GB:-未知} GB"
    if [ "$RESOURCE_OK" = "1" ]; then
        echo "资源检查: ✔ 满足（内存 ≥4GB、磁盘 ≥10GB）"
    else
        echo "资源检查: ✘ 不满足（要求内存 ≥4GB、磁盘 ≥10GB）"
    fi
    echo "推荐 compose 文件: $RECOMMENDED_COMPOSE"
    if [ -n "$RECOMMENDED_COMMAND" ]; then
        echo "✔ 直接运行: $RECOMMENDED_COMMAND"
    else
        echo "✘ 当前环境无法直接部署（无 Docker / 无 kubectl）。按 DEPLOY.md「停止条件」处理：停止并说明原因，不要转移到本地部署。"
    fi
    exit 0
fi

cat <<EOF
PLATFORM=${PLATFORM}
HAS_DOCKER=${HAS_DOCKER}
COMPOSE_CMD=${COMPOSE_CMD}
HAS_DOCKER_SOCK=${HAS_DOCKER_SOCK}
HAS_KUBECTL=${HAS_KUBECTL}
ENV_FILE_EXISTS=${ENV_FILE_EXISTS}
CPU_CORES=${CPU_CORES}
MEM_TOTAL_MB=${MEM_TOTAL_MB}
DISK_FREE_GB=${DISK_FREE_GB}
RESOURCE_OK=${RESOURCE_OK}
RECOMMENDED_COMPOSE=${RECOMMENDED_COMPOSE}
RECOMMENDED_COMMAND=${RECOMMENDED_COMMAND}
EOF