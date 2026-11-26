#!/usr/bin/with-contenv bash
# devtop-init-fix.sh
# 容器启动时通过 linuxserver /custom-cont-init.d/ 机制自动执行的环境兼容修复。
# 各平台通用：CloudStudio 特有问题按条件处理，其他平台为 no-op。
#
# 注意：本脚本刻意不设 `set -e` —— 单个修复失败不应阻塞其余修复，
#       更不能阻塞桌面启动。每一步独立容错。
# 环境变量：
#   SKIP_APT_INSTALL=1  跳过 apt 依赖补装（离线/内网/受限平台建议开启，
#                       docker-compose.lite.yml 默认已开启）

echo "[devtop-init-fix] 开始环境兼容修复..."

# ========== 修复 1: dockremap 用户名冲突 ==========
# CloudStudio 宿主启用 Docker userns-remap 时，会在容器 /etc/passwd 注入
# dockremap:x:1000:1000，与镜像内置用户 (uid=1000) 冲突，导致 ls 等命令
# 显示属主为 dockremap。其他平台无此问题，本操作为 no-op。

if grep -q "^dockremap:x:1000:" /etc/passwd 2>/dev/null; then
    echo "[devtop-init-fix] 检测到 dockremap 用户冲突，移除..."
    sed -i '/^dockremap:x:1000:/d' /etc/passwd || true
    sed -i '/^dockremap:x:1000:/d' /etc/group || true
    echo "[devtop-init-fix] dockremap 已移除，uid=1000 用户唯一"
fi

# ========== 修复 2: .zshrc 和 oh-my-zsh 初始化 ==========
# /config 首次挂载为空目录时，zsh 可能在默认配置复制完成前启动，
# 自动生成空壳 .zshrc（仅含 "# Created by newuser"），覆盖镜像的完整配置。

ZSHRC_FILE="/config/.zshrc"
DEFAULT_ZSHRC="/defaults/devtop-config/.zshrc"

if [ ! -f "$ZSHRC_FILE" ] || [ "$(wc -l < "$ZSHRC_FILE" 2>/dev/null || echo 0)" -lt 10 ]; then
    echo "[devtop-init-fix] .zshrc 缺失或不完整，从默认配置恢复..."
    if [ -f "$DEFAULT_ZSHRC" ]; then
        cp "$DEFAULT_ZSHRC" "$ZSHRC_FILE" && chown 1000:1000 "$ZSHRC_FILE"
        echo "[devtop-init-fix] .zshrc 已恢复 ($(wc -l < "$ZSHRC_FILE") 行)"
    fi
fi

if [ ! -d "/config/.oh-my-zsh" ]; then
    echo "[devtop-init-fix] oh-my-zsh 缺失，从 root 复制..."
    if [ -d "/root/.oh-my-zsh" ]; then
        cp -a /root/.oh-my-zsh /config/.oh-my-zsh
        mkdir -p /config/.oh-my-zsh/completions
        chown -R 1000:1000 /config/.oh-my-zsh
        echo "[devtop-init-fix] oh-my-zsh 已复制到 /config/"
    fi
fi

mkdir -p /config/.oh-my-zsh/completions 2>/dev/null || true
chown -R 1000:1000 /config/.oh-my-zsh 2>/dev/null || true

# ========== 修复 3: hardinfo2 缺失依赖安装 ==========
# hardinfo2 依赖 mesa-utils（glxinfo）和 dmidecode 获取完整系统信息，
# 镜像未预装这些可选依赖，GUI 会弹"未正确打包"警告。
#
# 平台通用化处理：
#   - SKIP_APT_INSTALL=1 时直接跳过（离线/内网/受限平台，避免拖慢启动）
#   - 用 timeout 包裹 apt，源挂了也不会无限卡住容器启动
#   - 安装失败只告警不中断，其余修复继续执行

if [ "${SKIP_APT_INSTALL:-0}" = "1" ]; then
    echo "[devtop-init-fix] SKIP_APT_INSTALL=1，跳过依赖补装"
elif ! dpkg -s mesa-utils dmidecode >/dev/null 2>&1; then
    echo "[devtop-init-fix] 安装 hardinfo2 缺失依赖: mesa-utils dmidecode..."
    if timeout 120 apt-get update -qq 2>/dev/null; then
        if timeout 240 apt-get install -y -qq mesa-utils dmidecode 2>/dev/null; then
            echo "[devtop-init-fix] hardinfo2 依赖已安装"
        else
            echo "[devtop-init-fix] 警告: 依赖安装失败（网络不可达？）。可设 SKIP_APT_INSTALL=1 跳过本步骤"
        fi
    else
        echo "[devtop-init-fix] 警告: apt 源不可达，跳过依赖补装。可设 SKIP_APT_INSTALL=1 消除本提示"
    fi
fi

# ========== 修复 4: fcitx5 自启动（保险措施） ==========
if [ ! -f "/config/.config/autostart/org.fcitx.Fcitx5.desktop" ]; then
    echo "[devtop-init-fix] fcitx5 自启动缺失，配置中..."
    mkdir -p /config/.config/autostart
    if [ -f "/usr/share/applications/org.fcitx.Fcitx5.desktop" ]; then
        cp /usr/share/applications/org.fcitx.Fcitx5.desktop /config/.config/autostart/
        chown -R 1000:1000 /config/.config/autostart
        echo "[devtop-init-fix] fcitx5 自启动已配置"
    fi
fi

# ========== 修复 5: 复制 Codex 配置到 /config/.codex ==========
# /config 是宿主挂载卷，首次启动（或用户误删）时可能缺少 .codex 配置。
# 缺失则从内置默认配置复制（目录不存在时由 mkdir -p 一并创建）。
# 已存在则不覆盖 —— 用户自己的配置优先。

CODEX_DIR="/config/.codex"
CODEX_FILE="${CODEX_DIR}/config.toml"
CODEX_SRC="/defaults/devtop-config/config.toml"

if [ ! -f "$CODEX_FILE" ]; then
    echo "[devtop-init-fix] 未检测到 Codex 配置，准备复制默认配置..."
    mkdir -p "$CODEX_DIR"
    if [ -f "$CODEX_SRC" ]; then
        cp "$CODEX_SRC" "$CODEX_FILE"
        chown -R 1000:1000 "$CODEX_DIR"
        echo "[devtop-init-fix] Codex 配置已写入 ${CODEX_FILE}"
    else
        echo "[devtop-init-fix] 警告: 默认配置源 ${CODEX_SRC} 不存在，跳过"
    fi
else
    echo "[devtop-init-fix] Codex 配置已存在，跳过复制"
fi

echo "[devtop-init-fix] 修复完成。"