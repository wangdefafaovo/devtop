# devtop — PaaS 部署镜像（Railway / Render / Fly.io / Koyeb / Northflank 等
# "由 Dockerfile 构建"的平台使用）
#
# ⚠️ 平台限制（无法绕过，请先阅读 deploy/paas/README.md 再部署）：
#   1. 多数平台免费档没有持久磁盘 → /config 重启即丢（桌面配置/已装软件不保留）
#   2. 没有宿主 /var/run/docker.sock → 容器内 Docker 不可用
#   3. 无法设置 seccomp:unconfined 与 5GB shm → 桌面偶发异常的概率更高
#   桌面本身可正常使用，但体验不如 VPS / K8s 方案。
#
# 平台侧必配环境变量：
#   PASSWORD（必填）、CUSTOM_USER（默认 admin）、TZ、LC_ALL
#
FROM docker.cnb.cool/fuliai/devtop/base:1.8

EXPOSE 3000