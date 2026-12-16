#!/usr/bin/env bash
set -euo pipefail
# TODO 1: 调用 scripts/gen_certs.sh 生成证书
# TODO 2: 执行 docker compose up -d --build
# TODO 3: 轮询 https://localhost/health，最多等待 60 秒

# deploy.sh 要求：一条命令完成“生成证书 → docker compose up -d --build → 轮询 /health 直到就绪”。骨架：

echo "[1/3] 生成证书..."
# 实现（对应 TODO 1）：证书落在 ./certs，deploy 前先生成，避免 Nginx 因缺证书启动失败。
bash scripts/gen_certs.sh ./certs

echo "[2/3] 构建并启动服务..."
# 先确保日志/证据目录存在，避免容器挂载时目录权限或路径问题
mkdir -p logs/nginx reports/evidence certs
# 实现（对应 TODO 2）：--build 强制重建镜像，保证 app/ 的改动生效。
docker compose up -d --build

echo "[3/3] 等待服务就绪..."
# 实现（对应 TODO 3）：-k 跳过自签证书校验，-s 静默，-f 让 4xx/5xx 返回非零；
# 最多轮询 60 次（每次 1 秒），超时打印容器状态并退出 1。
READY=0
for i in $(seq 1 60); do
  if curl -ksf https://localhost/health >/dev/null 2>&1; then
    READY=1
    break
  fi
  sleep 1
done

if [[ "$READY" -eq 1 ]]; then
  echo "[OK] 服务已就绪: https://localhost/health"
else
  echo "[FAIL] 60 秒内服务未就绪，请检查: docker compose logs" >&2
  docker compose ps >&2 || true
  exit 1
fi
