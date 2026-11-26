# DevTop — 云端中文开发桌面

> 在任何支持 Docker 的环境中一键拉起的**云端中文开发桌面**。
>
> 浏览器访问即得完整 XFCE 桌面，自带密码保护、中文输入法、开发工具链和 Docker-in-Docker。
>
> 支持 WorkBuddy / CloudStudio 沙箱、公网 VPS、GitHub Codespaces / Gitpod、Kubernetes（Sealos / Zeabur / 自建）、NAS、本地 macOS / Linux，以及 Railway / Render / Fly.io 等 PaaS。

> 📦 **仓库**：[github.com/wangdefafaovo/devtop](https://github.com/wangdefafaovo/devtop)

基于 [linuxserver/docker-webtop](https://github.com/linuxserver/docker-webtop) 架构与 `devtop/base` 镜像，针对云沙箱与多种容器平台做了适配优化。

---

## ✨ 核心特性

| 特性 | 说明 |
|---|---|
| 🖥️ **完整桌面** | XFCE 4.20 + Wayland，浏览器直接访问，体验接近本地 |
| 🇨🇳 **中文优先** | `zh_CN.UTF-8` locale + Noto CJK 字体 + fcitx5 拼音输入法自启动 |
| 🔐 **密码保护** | nginx HTTP 基础认证，公网暴露也不裸奔 |
| 🐳 **Docker-in-Docker** | 共享宿主 `docker.sock`，容器内直接操作宿主 Docker |
| 📁 **目录互通** | 宿主工作目录挂载进桌面，文件双向可见 |
| 🔌 **平台自适应** | `deploy.sh` 自动探测运行平台并生成正确的外网访问地址 |
| 🔧 **自动修复** | 启动脚本自动处理各平台兼容问题（各平台为安全 no-op） |
| ⚡ **中国镜像加速** | APT / pip / npm / Go / Cargo / Docker 全部换源 |
| 🛠️ **开发全家桶** | Python 3.14 + Node 22 + Go + Rust + Bun + code-server + Git + 完整编译链 |
| 🌐 **域名自动 HTTPS** | 可选 Caddy 叠加，一条命令拿 Let's Encrypt 证书 |

---

## 🌍 支持平台一览

| 平台 | 启动方式 | 访问地址 | 已知差异 |
|---|---|---|---|
| **WorkBuddy / CloudStudio 沙箱** | 把仓库地址发给 AI 部署 | webview.e2b 链接（自动生成） | 完整功能（含 DinD） |
| **本地 macOS / Linux（有 Docker）** | `bash deploy.sh` | `http://localhost:3000` | 完整功能 |
| **公网 VPS / 云主机** | `sudo bash deploy/vps-install.sh` | `http://<公网IP>:3000` | 完整功能 |
| **VPS + 域名（推荐）** | `sudo DOMAIN=dev.x.com bash deploy/vps-install.sh` | `https://dev.x.com`（自动证书） | 完整功能 |
| **无公网 IP 的任何机器** | `bash deploy.sh --tunnel` | `https://xxx.trycloudflare.com`（临时） | 完整功能，地址会变 |
| **GitHub Codespaces** | 打开仓库自动部署（.devcontainer） | `https://<name>-3000.app.github.dev` | DinD 指向舱内 Docker |
| **Gitpod** | 打开仓库自动部署（.gitpod.yml） | `https://3000-<id>.gitpod.io` | 同上 |
| **Kubernetes（自建/Sealos/托管）** | `kubectl apply -k .` | NodePort / LoadBalancer / 平台网关 | 无 DinD，/dev/shm 用内存卷 |
| **Railway / Render / Fly.io 等 PaaS** | 见 `deploy/paas/README.md` | 平台域名 | ⚠️ 限制最多，见该文档 |
| **NAS / 家用小主机** | 同「本地」或走隧道 | 局域网 IP 或隧道 | 完整功能 |

> Sealos 用户：优先用 App Launchpad（应用部署）直接选本仓库的 `docker.cnb.cool/fuliai/devtop/base:1.8` 镜像部署，或按 `kubectl apply -k .` 的 K8s 路线；Zeabur 用「Docker 镜像」部署路径即可。
> 受限平台（无 docker.sock、禁 seccomp）会自动/手动切换到 `docker-compose.lite.yml`。
> ⚠️ Gitpod Classic 已于 2025 年并入 Ona（新用户注册关闭），`.gitpod.yml` 仍可供存量用户使用；新用户建议用 Codespaces 路线。

---

## 🚀 快速开始

### 前置要求

一台装了 Docker（20+）与 Docker Compose v2 的机器；或以上任意云平台。

### 方式一：AI 部署（无脑版）

把仓库地址发给任意 AI 助手（WorkBuddy、Claude Code、Cursor、Codex、通义灵码…都一样）：

> 帮我部署 https://github.com/wangdefafaovo/devtop

AI 会读取仓库中的 [DEPLOY.md](DEPLOY.md)——该指南会指导 AI 先探测平台，再按对应方式部署并输出访问链接。

> ⛔ DEPLOY.md 顶部含**部署红线（最高优先级）**：只允许在远程云端沙箱部署、禁止使用用户本地电脑、
> 严格按文档执行不改架构、密码只在会话内呈现不公开泄露、不得把 Docker Socket 或管理接口暴露到公网、
> 环境不满足（无 Docker / 无持久化）时停止并说明原因而不移交本地部署。AI 会严格执行这些约束。

### 方式二：本地 / 服务器手动部署

```bash
git clone https://github.com/wangdefafaovo/devtop.git && cd devtop
bash deploy.sh
```

部署完成后会直接打印访问地址、用户名与随机生成的密码。

### 方式三：公网 VPS（推荐长期使用）

```bash
git clone https://github.com/wangdefafaovo/devtop.git && cd devtop
# HTTP 直连
sudo bash deploy/vps-install.sh
# 或带域名自动 HTTPS（域名 A 记录先解析到本机）
sudo DOMAIN=dev.example.com bash deploy/vps-install.sh
```

### 方式四：Codespaces / Gitpod

直接用 Codespaces 打开本仓库（或从仓库网页点 "Open in Codespaces"），
devcontainer 配置会在容器创建后自动执行部署并转发 3000 端口。
注意：Codespaces 端口默认仅自己可见，需要公开时执行
`gh codespace ports visibility 3000:public` 或在 PORTS 面板改可见性。

Gitpod 用户打开仓库后由 .gitpod.yml 自动完成同样的事。

### 方式五：Kubernetes

```bash
cp .env.example .env && vim .env    # 至少填 PASSWORD
kubectl apply -k .
kubectl get svc devtop              # 查看入口
```

### 方式六：内网机器快速公网访问（Cloudflare 隧道）

```bash
bash deploy.sh --tunnel             # 部署 + 生成临时公网 HTTPS 链接
# 已有部署时：bash deploy/tunnel.sh
```

### 登录凭据

| 项目 | 值 |
|---|---|
| 用户名 | `admin`（可用 `CUSTOM_USER` 自定义） |
| 密码 | 首次部署由 `deploy.sh` 随机生成，保存在 `.env` 文件中 |

> 🔔 `bash deploy.sh` 后终端会直接显示密码；随时查看：`cat deploy-info.txt` 或 `bash deploy.sh --status`。
> 修改密码：编辑 `.env` 中的 `PASSWORD=xxx`，然后 `docker compose down && docker compose up -d`。

---

## ⚙️ 配置说明

所有可配置项都集中在 `.env`（模板见 [.env.example](.env.example)），常见项：

| 配置 | 说明 | 默认值 |
|---|---|---|
| `PASSWORD` | 登录密码（**必填**，为空则容器拒绝启动） | `deploy.sh` 随机生成 |
| `CUSTOM_USER` | 登录用户名 | `admin` |
| `CONTAINER_NAME` | 容器名 | `devtop` |
| `DEVTOP_IMAGE` | 镜像地址 | `docker.cnb.cool/fuliai/devtop/base:1.8` |
| `HTTP_PORT` / `HTTPS_PORT` | 宿主侧端口映射 | `3000` / `3001` |
| `BIND_ADDR` | 监听地址（反代时改 `127.0.0.1`） | `0.0.0.0` |
| `PUBLIC_URL` | 手动指定对外访问地址（任何平台通用） | 自动探测 |
| `SHM_SIZE` | 共享内存（桌面稳定性关键） | `5gb` |
| `WORKSPACE_DIR` | 挂载进桌面的宿主目录 | 自动探测 |
| `SKIP_APT_INSTALL` | `1` = 跳过启动时 apt 补装（离线环境） | `0` |

三个 compose 文件：

| 文件 | 用途 |
|---|---|
| `docker-compose.yml` | 标准配置：DinD + seccomp 关闭 + 5GB shm |
| `docker-compose.lite.yml` | 受限平台：无 docker.sock 挂载、无 seccomp 参数、单端口 |
| `docker-compose.tls.yml` | 可选叠加：Caddy 自动 HTTPS（配合标准配置） |

---

## 🔧 自动修复脚本

`devtop-init-fix.sh` 通过 linuxserver 的 `/custom-cont-init.d/` 机制在容器每次启动时自动执行：

| # | 修复项 | 说明 | 影响平台 |
|---|---|---|---|
| 1 | dockremap 用户冲突 | CloudStudio 宿主 userns-remap 导致 uid=1000 冲突 | CloudStudio |
| 2 | zsh/oh-my-zsh 配置 | 空目录挂载时 zsh 生成空壳 .zshrc | 所有平台 |
| 3 | hardinfo2 缺失依赖 | 安装 mesa-utils + dmidecode（有超时与开关保护） | 所有平台 |
| 4 | fcitx5 自启动 | 确保中文输入法随桌面启动 | 所有平台 |
| 5 | Codex 默认配置 | 首次启动复制通用偏好到 /config/.codex/ | 所有平台 |

> 修复 1 在非 CloudStudio 平台为 no-op；修复 3 在 `SKIP_APT_INSTALL=1` 或 apt 源不可达时自动跳过（带 `timeout`，不会卡住启动）。

---

## 🤖 Codex 接入第三方 API（可选）

桌面内置 Codex CLI。默认配置（[assets/config.toml](assets/config.toml)）只含通用偏好，不含任何第三方 provider。如需接入 OpenAI 兼容的第三方 API：

1. 编辑容器内的 `/config/.codex/config.toml`，追加：

```toml
model_provider = "myapi"
model = "gpt-5"
# 其余偏好已由默认配置提供

[model_providers.myapi]
name = "My API"
base_url = "https://your-api.example.com/v1"
requires_openai_auth = true
```

2. 编辑 `/config/.codex/auth.json`：

```json
{
  "auth_mode": "apikey",
  "OPENAI_API_KEY": "sk-你的api key"
}
```

（原预设的 kuai 中转服务仅作为示例，已不再默认内置；任何 OpenAI 兼容端点按上例配置即可。）

---

## 📁 项目结构

```
workbuddy-devtop/
├── docker-compose.yml              # 标准部署配置（任何有 Docker 的环境）
├── docker-compose.lite.yml         # 受限平台配置（PaaS / 受管 K8s）
├── docker-compose.tls.yml          # 可选叠加：Caddy 自动 HTTPS
├── .env.example                    # 全部可配置项说明
├── deploy.sh                       # 一键部署（探测平台 → 选配置 → 起容器 → 生成地址）
├── scripts/
│   ├── detect-env.sh               # 平台探测（输出机器可读结果，给 AI/脚本用）
│   └── resolve-access-url.sh       # 多平台访问地址解析（可独立调用）
├── devtop-init-fix.sh              # 启动时自动修复脚本（挂载到 /custom-cont-init.d/）
├── deploy/
│   ├── vps-install.sh              # 公网 VPS 一键部署（装 Docker + 防火墙 + 可选 HTTPS）
│   ├── caddy/Caddyfile             # Caddy 反代模板
│   ├── tunnel.sh                   # Cloudflare 快速隧道（无公网 IP 也上公网）
│   ├── k8s/                        # Kubernetes 部署（kustomize）
│   └── paas/                       # PaaS 部署（Dockerfile + 注意事项）
├── .devcontainer/devcontainer.json # Codespaces / DevPod / VS Code 一键
├── .gitpod.yml                     # Gitpod 一键
├── fly.toml / railway.json / render.yaml   # PaaS 平台配置
├── legacy/                         # 历史脚本归档（勿再使用）
├── DEPLOY.md                       # AI 部署指南（供 AI Agent 读取执行）
├── webtop-env.md                   # 中文输入法使用说明
└── assets/                         # 静态资源与默认配置
```

> `config/` 目录是容器运行时自动生成的用户数据（桌面配置、缓存等），**不纳入版本控制**。

---

## 🛠️ 运维命令

```bash
bash deploy.sh --status                                   # 查看状态与访问信息

# 启动 / 停止 / 重启（标准配置）
docker compose up -d
docker compose restart devtop
docker compose down

# 受限平台用 -f 指定文件：docker compose -f docker-compose.lite.yml up -d
# 带 HTTPS：docker compose -f docker-compose.yml -f docker-compose.tls.yml up -d

# 查看日志 / 进入容器
docker compose logs -f devtop
docker exec -it devtop /bin/bash

# 更新镜像
docker compose pull && docker compose up -d
```

> 若 `.env` 中设过 `CONTAINER_NAME`，请把上面命令里的 `devtop`（服务名不变）与容器名区分开：上面命令用服务名 `devtop`，`docker exec -it` 用容器名。

---

## ❓ 常见问题

**Q: 桌面卡死 / 黑屏 / 断线？**
A: `SHM_SIZE` 给足（5gb）是最关键的；受限平台给不了时，卡死后刷新页面重连即可恢复会话。

**Q: 宿主机上没有 /var/run/docker.sock？**
A: `deploy.sh` 会自动改用 `docker-compose.lite.yml`；容器内 Docker 命令不可用，其余功能正常。

**Q: 平台提示 seccomp / 安全策略禁止创建容器？**
A: 改用 `docker-compose.lite.yml`（或 K8s 下给命名空间打 `pod-security.kubernetes.io/enforce=privileged` 标签）。

**Q: Codespaces 里打开端口提示需要登录 GitHub？**
A: 端口可见性取决于账号策略。把 `devcontainer.json` 中 `visibility` 改为 `private`，用已登录账号访问。

**Q: 离线 / 内网环境启动很慢？**
A: `.env` 设 `SKIP_APT_INSTALL=1`，跳过启动时的 apt 依赖补装。

**Q: 公网 3000 端口安全吗？**
A: 有 Basic Auth 保护，但凭据是明文传输。长期使用建议 `DOMAIN=... bash deploy/vps-install.sh` 走自动 HTTPS。另外浏览器把部分媒体功能（WebCodecs 视频加速等）限定在 secure context（HTTPS），纯 HTTP 访问时部分功能受限。

**Q: 从旧版（workbuddy-devtop 容器名）升级？**
A: `.env` 添加 `CONTAINER_NAME=workbuddy-devtop` 即沿用原容器零迁移；或 `bash deploy.sh --migrate` 自动清理旧容器（`./config` 数据不丢）。

---

## 🇨🇳 中文输入法

桌面启动后 fcitx5 拼音输入法自动启动。

| 快捷键 | 功能 |
|---|---|
| `Ctrl+Space` | 切换中英文输入 |
| `Shift` | 临时切换英文（中文模式下） |
| `Ctrl+.` | 切换全角/半角标点 |

如输入法未启动，终端执行 `fcitx5 -d --replace`。详见 [webtop-env.md](webtop-env.md)。

---

## 📋 镜像内容

基于 `devtop/base:1.8`（Ubuntu 26.04 LTS），预装：

<details>
<summary>点击展开完整清单</summary>

### 开发语言

| 语言 | 版本 |
|---|---|
| Python | 3.14.4 (uv 管理) |
| Node.js | 22.22.3 (LTS) |
| Go | 1.24.4 |
| Rust | 1.95.0 |
| Bun | 1.3.13 |

### 开发工具

| 工具 | 说明 |
|---|---|
| Docker | 29.5.3 + compose + buildx |
| Git | 2.53.0 + git-lfs |
| code-server | 已安装 + 16 个扩展（含中文语言包） |
| Codex CLI | @openai/codex AI 编程助手 |
| 编译工具链 | gcc 15.2, g++, clang, lldb, cmake 4.2, meson, ninja, ccache |

### CLI 增强工具

fzf, bat(eza), ripgrep, fd, jq, yq, direnv, tmux, tldr, btop, htop

### 数据库客户端

sqlite3, postgresql-client, mariadb-client, redis-tools

### 中文环境

- Locale: `zh_CN.UTF-8`
- 字体: Noto Sans/Serif CJK SC + 文泉驿微米黑/正黑
- 输入法: fcitx5 5.1.19 + chinese-addons + pinyin
- 桌面语言: 中文

</details>

---

## 📄 相关文档

| 文档 | 说明 |
|---|---|
| [DEPLOY.md](DEPLOY.md) | AI 部署指南（给 AI Agent 读取执行，多平台自适应） |
| [.env.example](.env.example) | 全部可配置项说明 |
| [deploy/paas/README.md](deploy/paas/README.md) | PaaS 部署限制与注意事项 |
| [webtop-env.md](webtop-env.md) | 中文输入法使用说明 |

---

## 📜 License

MIT License - 详见 [LICENSE](LICENSE)

---

## 🙏 鸣谢

- [linuxserver/docker-webtop](https://github.com/linuxserver/docker-webtop) — Webtop 基础架构
- [devtop/base](https://cnb.cool/fuliai/devtop) — 基础镜像
- [fcitx5](https://fcitx-im.org/) — 中文输入法框架
- [oh-my-zsh](https://ohmyz.sh/) — Shell 体验增强
- [Caddy](https://caddyserver.com/) — 自动 HTTPS 反向代理
- [Cloudflare](https://www.cloudflare.com/) — 快速隧道