# AI 部署指南 — DevTop

> **本文件供 AI Agent 读取执行。** 当用户要求部署 devtop（云端中文桌面 / webtop 桌面 / workbuddy-devtop）时，按本文件步骤操作。
> 部署过程中所有思考与回复使用中文，回复简明扼要。

---

## ⛔ 部署红线（最高优先级，严格执行）

以下要求必须遵守；与本文档其余任何建议冲突时，**以本节为准**。

1. **只能使用远程云端 Linux 沙箱**，禁止使用用户本地电脑。
2. **先克隆项目，完整阅读仓库中的本文件（DEPLOY.md）**，再开始任何操作。
3. **严格按本文件执行部署，不擅自修改部署架构**（不改镜像、不改 compose 结构、不引入本文档外的组件）。
4. **检查 Docker、Docker Compose、内存和磁盘**（见第 0 步的门槛值）。
5. 执行项目部署脚本（`bash deploy.sh`），解决必要的依赖问题（缺 Docker 时仅允许用 `deploy/vps-install.sh` 在**云端**安装）。
6. 启动服务并检查：容器状态、健康检查、3000 端口监听。
7. 检查服务能否通过公网或云端提供的访问地址打开，并向用户报告实测状态码。
8. 生成并安全保存登录密码，不要公开泄露：
   - 密码只呈现给当前用户本人；**不得**写入公开仓库、公开 issue、公开聊天室或任何第三方服务
   - `deploy.sh` 已自动生成随机密码并存入 `.env`（权限 600）与 `deploy-info.txt`，不要改用简单密码
9. **不要把 Docker Socket 或任何管理接口暴露到公网**：
   - 只公开桌面端口（3000，或 HTTPS 反代的 443）；**严禁**放行 2375 / 2376（Docker API）等管理端口
   - 容器内挂载 `/var/run/docker.sock` 是共享沙箱内 Docker 的功能（DooD），**不要**在宿主上额外开放 docker.sock 的 TCP 监听
   - 云端平台的"端口可见性/公开访问"设置只对桌面端口开启
10. 部署结束时提供完整报告：**部署状态、访问地址、登录方式、运行状态、遇到的问题**（模板见文末）。

> **停止条件**：如果云端沙箱**不支持 Docker** 或**不具备持久化能力**（无 Volume / 数据盘），
> 请**停止部署并说明原因**，不要转移到本地部署，也不要擅自改用其他架构。

---

## 第 0 步：环境检查（必做）

在仓库目录下运行：

```bash
bash scripts/detect-env.sh --human
```

（若你不在仓库目录：先 `git clone https://github.com/wangdefafaovo/devtop.git && cd devtop`。
目录已存在则进入目录 `git pull`。）

该脚本会输出平台判定、Docker/Compose/kubectl 能力、**CPU / 内存 / 磁盘**与资源是否达标。

**资源门槛（对应红线第 4 条）**：

| 项目 | 最低 | 推荐 |
|---|---|---|
| Docker + Compose | 必须可用（或 kubectl 可用） | — |
| 内存 | 4 GB | 8 GB |
| 磁盘可用 | 10 GB | 20 GB+ |
| 持久化 | `/config` 所在存储重启后保留 | 平台 Volume / 数据盘 |

未达标 → 按「停止条件」处理：停止并说明原因，不移交本地部署。

根据输出按映射表分派：

| 探测结果（PLATFORM） | 部署方式 |
|---|---|
| cloudstudio | [A. WorkBuddy / CloudStudio 沙箱](#a-workbuddy--cloudstudio-沙箱) |
| codespaces / gitpod | [B. Codespaces / Gitpod](#b-codespaces--gitpod) |
| kubernetes（且 kubectl 可用） | [C. Kubernetes（含 Sealos / 托管集群）](#c-kubernetes含-sealos--托管集群) |
| railway / render / fly / zeabur / koyeb | [D. PaaS](#d-paas) |
| 平台未知但 HAS_DOCKER=1 | [E. 通用云端 Docker 环境（VPS / 云主机）](#e-通用云端-docker-环境vps--云主机) |
| HAS_DOCKER=0 且无 kubectl | [F. 无 Docker 环境（停止）](#f-无-docker-环境停止) |

> 拿不准时一律走方案 E（`bash deploy.sh` 本身会自适应选择配置并生成地址）。

---

## A. WorkBuddy / CloudStudio 沙箱

```bash
cd /workspace
git clone https://github.com/wangdefafaovo/devtop.git 2>/dev/null || true
cd devtop && git pull -q 2>/dev/null || true
bash deploy.sh
```

脚本会自动识别沙箱环境变量（`X_IDE_SPACE_KEY`）并生成 webview 访问链接。
沙箱休眠后唤醒：重新打开给出的地址，等约 30 秒即可恢复。

验证（对应红线第 6、7 条）：

```bash
docker compose ps                                     # 容器应为 running
bash scripts/resolve-access-url.sh 3000               # 取得访问地址
```

## B. Codespaces / Gitpod

这类环境通常在打开仓库时已由 `.devcontainer/devcontainer.json` / `.gitpod.yml` 自动完成部署：

```bash
bash deploy.sh
```

若未自动执行，手动执行一次即可（脚本幂等）。
访问地址由 `scripts/resolve-access-url.sh` 按平台变量生成（如 `https://<name>-3000.app.github.dev`）。
若端口提示需要登录平台账号，提示用户在 PORTS/Ports 面板调整可见性（只调整 3000）。

## C. Kubernetes（含 Sealos / 托管集群）

```bash
# 1. 准备密码（若 .env 不存在）
cp .env.example .env
# 在 .env 中把 PASSWORD= 一行填上随机密码（可用: openssl rand -base64 18）

# 2. 部署
kubectl apply -k .

# 3. 等待就绪并取入口
kubectl rollout status deployment/devtop --timeout=180s
kubectl get svc devtop -o wide

# 4. 访问地址示例
#    NodePort:   http://<任意节点IP>:<自动分配的 30xxx 端口>
#    托管集群:   平台网关 / LoadBalancer 地址的 3000 端口
```

> 注意：Sealos 用户优先用平台的 App Launchpad（应用部署）直接部署
> `docker.cnb.cool/fuliai/devtop/base:1.8` 镜像；Zeabur 用「Docker 镜像」部署路径，
> 两个平台都支持时也可直接走本文件的 E 方案（bash deploy.sh）。
> Pod 创建失败报 seccomp 相关错误时：`kubectl label ns <命名空间> pod-security.kubernetes.io/enforce=privileged` 后重试。

## D. PaaS

这类平台 AI 无法代替用户在控制台配置（需面板设环境变量等）。给用户以下提示：

1. 按 [deploy/paas/README.md](deploy/paas/README.md) 中对应平台一节操作
2. 平台面板必配环境变量：`PASSWORD`（必填）、`CUSTOM_USER=admin`、`TZ=Asia/Shanghai`
3. 部署后把平台的公开域名（如 `https://xxx.up.railway.app`）告诉用户即为访问地址
4. **如实告知用户该平台的限制**（无持久 /config、无 Docker-in-Docker、shm 受限，见该文档对照表）；
   若无持久化能力 → 按「停止条件」处理

## E. 通用云端 Docker 环境（VPS / 云主机）

```bash
cd <仓库目录>
bash deploy.sh
```

脚本自动完成：生成密码 → 探测 docker.sock 选择配置 → 启动 → 健康检查 → 生成访问地址。
输出以脚本最后打印的访问地址与凭据为准。

特殊情况：
- 有域名且要自动 HTTPS：`.env` 设 `DOMAIN` 后 `bash deploy.sh --tls`
- 无公网 IP 想要公网访问：`bash deploy.sh --tunnel`
- 云端机器连 Docker 都没有：`sudo bash deploy/vps-install.sh`（或 `sudo DOMAIN=域名 bash deploy/vps-install.sh`）

**验证服务可达（红线第 6、7 条）**：

```bash
docker compose ps                                               # 状态 running
curl -s -o /dev/null -w '%{http_code}\n' -m 10 http://127.0.0.1:3000   # 容器侧端口：预期 401/200
ACCESS_URL="$(bash scripts/resolve-access-url.sh 3000 2>/dev/null | tail -1)"
curl -s -o /dev/null -w '%{http_code}\n' -m 10 "$ACCESS_URL"    # 公开地址：预期 401（Basic Auth 生效）
```

> 若在沙箱内访问自己的公网地址不通（hairpin 回环限制），改用平台提供的"预览/端口转发"入口打开验证，并在报告中说明。

## F. 无 Docker 环境（停止）

如果 `detect-env.sh` 显示 `HAS_DOCKER=0`、`HAS_KUBECTL=0`，或平台不具备持久化能力：

1. **停止部署**，不要尝试在用户本地电脑上部署，也不要引导用户改用本地部署
2. 向用户说明原因：本环境缺少什么（Docker / Compose / 持久卷 / 资源不足）
3. 仅作说明、由用户自行决定是否更换环境，可选的云端路径：
   - 支持 Docker 的云端沙箱（WorkBuddy / CloudStudio / GitHub Codespaces）
   - 一台有公网 IP 的 VPS（用仓库内的 `deploy/vps-install.sh` 在**该 VPS 上**部署）

---

## 通用排错

| 现象 | 处理 |
|---|---|
| `compose 配置校验失败` 或 `PASSWORD:?` 报错 | 密码未设置：运行 `bash deploy.sh`（会自动生成） |
| 健康检查超时但容器在运行 | 首次启动要装依赖，等 1-2 分钟；`docker compose logs -f devtop` 看进度 |
| 端口 3000 被旧容器占用 | 提示用户：沿用旧容器名（.env 加 `CONTAINER_NAME=workbuddy-devtop`）或 `bash deploy.sh --migrate` |
| 平台提示 seccomp 被禁止 | 改 `bash deploy.sh --lite`（K8s 见上方 C 节） |
| 打不开地址但容器正常 | 云平台安全组放行 3000/tcp（**只放行桌面端口**）；沙箱环境确认端口绑定是 `0.0.0.0` |
| 拉取镜像超时 | 重试；或在 `.env` 用 `DEVTOP_IMAGE` 指向可访问的镜像源 |

---

## 部署完成后向用户展示（报告模板）

按红线第 10 条，逐项给出：

```
✅ 部署状态：成功 / 失败（失败须说明原因与已尝试的操作）

🔗 访问地址：<地址>（实测 HTTP 状态码：<401/200>，401 表示密码保护已生效）
   备用地址：<若隧道/多入口，一并列出>

🔑 登录方式：用户名 <admin> ＋ 密码（见下，请勿外传）
   <密码>
   凭据已保存于沙箱内 .env / deploy-info.txt（权限 600），随时可查：bash deploy.sh --status

📊 运行状态：
   - 容器：<名称> <running/healthy>
   - 端口：3000 监听正常；管理端口与 docker.sock 未对外暴露
   - 健康检查：通过 / 超时（原因）
   - 持久化：</config 所在卷，重启是否保留>

⚠️ 遇到的问题：<无 / 逐条列出问题与处理结果>

💡 提示：首次打开桌面约需 10-20 秒；沙箱休眠后重新打开上述地址等待约 30 秒即可恢复。
```

> 密码随机生成且只保存在沙箱内 `.env`，不要写进任何会提交或公开的文件/渠道。
