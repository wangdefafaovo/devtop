# devtop on PaaS — 限制与注意事项

Railway / Render / Fly.io / Koyeb / Northflank 等「容器即服务」平台都能跑起
devtop 桌面，但这类平台的约束决定了它与 VPS/K8s 方案的差距。部署前请读完本页。

## 平台能力对照

| 能力 | VPS | K8s | Codespaces/Gitpod | Railway | Render | Fly.io |
|------|-----|-----|-------------------|---------|--------|--------|
| /config 持久化 | ✓ bind mount | ✓ PVC | ✓ 卷内 | ✓ Volume(付费) | ✓ disk(付费) | ✓ volumes |
| Docker-in-Docker | ✓ docker.sock | ✗（需特配） | ✓ dind feature | ✗ | ✗ | ✗ |
| seccomp:unconfined | ✓ | 看 Pod 安全策略 | ✓ | ✗ 不暴露 | ✗ | ✗ |
| 5GB shm | ✓ | ✓ emptyDir | ✓ 内层容器 | ✗ | ✗ | ✗ |
| 自动 HTTPS | Caddy | 看网关 | 平台自带 | 平台自带 | 平台自带 | 平台自带 |

## 通用注意事项

1. **密码必须设置**：在平台的环境变量面板配置 `PASSWORD`（否则容器拒绝启动）。
2. **apt 补装默认跳过**：PaaS 的 build 环境可能无法访问 apt 源，
   因此 Dockerfile 涉及的容器默认 `SKIP_APT_INSTALL=1`。
   代价是 hardinfo2 会弹「未正确打包」警告，不影响使用。
3. **桌面异常**：多数平台不支持关闭 seccomp、也无法给足共享内存，
   KasmVNC 在长时间会话后偶发卡死/断线的概率高于 vps/k8s 方案。
   断开后重连即可恢复会话。
4. **随时可能被休眠**：部分平台免费档会休眠空闲实例，导致桌面会话丢失。
   Fly.io 配置里已用 `min_machines_running` 关闭。

## 各平台部署要点

### Railway
- 控制台 → New Project → Deploy from Dockerfile → 选择本仓库
  （或有自己的成品镜像时直接「Deploy from Image」: `docker.cnb.cool/fuliai/devtop/base:1.8`）
- 环境变量:
  - `PASSWORD`（必填）、`CUSTOM_USER=admin`、`TZ=Asia/Shanghai`
  - **`RAILWAY_SHM_SIZE_BYTES=5368709120`**（把 /dev/shm 从默认 64MB 提到 5GB —— 桌面稳定性关键，Railway 官方支持该变量）
- Volume: 挂载到 `/config`（持久化）
- 访问: Railway 面板 → Networking → Generate Domain
- 该平台 WebSocket 长连接不限时长，适合 KasmVNC

### Render
- Blueprint 方式：控制台 → New → Blueprint → 连接本仓库 → Apply
  （render.yaml 已配置好，PASSWORD 自动生成）
- 记得关掉「Instance Autorestart 以外的休眠」；免费档无 disk，用付费档才持久化
- 访问: Render 面板 → 服务上方域名链接

### Fly.io
- 见仓库根目录 fly.toml 顶部注释的部署步骤
- `fly volumes create` 后再 `fly deploy`，顺序不能反
- ⚠️ Fly.io 不运行 Docker 容器（Docker 镜像只是打包格式，应用直接以 VM 里的进程运行），
  所以 Docker-in-Docker、seccomp 这类 docker 语义在 Fly 上不适用；/dev/shm 大小无法配置，
  桌面长时间会话稳定性弱于 VPS/K8s 方案。

### Koyeb
- 控制台 → Create Service → Docker Image `docker.cnb.cool/fuliai/devtop/base:1.8`
- 端口暴露 3000；健康检查 path `/`；环境变量同上
- Volume 挂载 `/config` 可持久化

## 建议

能用 VPS / 云主机优先 VPS（性价比与自由度最高）；有 K8s 环境优先 K8s；
PaaS 适合「只是想试用一下桌面」的场景，不建议作为长期工作环境。