#!/usr/bin/env bash
set -euo pipefail

# 安装docker，推荐参考官方的手动安装方式步骤流程

echo "[1/4] 安装前置依赖..."
sudo apt update
sudo apt install -y ca-certificates curl gnupg

echo "[2/4] 配置 Docker APT 源（阿里云镜像）..."
sudo install -m 0755 -d /etc/apt/keyrings
curl -fsSL https://mirrors.aliyun.com/docker-ce/linux/ubuntu/gpg \
  | sudo gpg --dearmor -o /etc/apt/keyrings/docker.gpg
sudo chmod a+r /etc/apt/keyrings/docker.gpg

# 把 keyring 路径写进 docker.list（signed-by 指向刚导入的 keyring）
. /etc/os-release
echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.gpg] \
https://mirrors.aliyun.com/docker-ce/linux/ubuntu ${VERSION_CODENAME} stable" \
  | sudo tee /etc/apt/sources.list.d/docker.list > /dev/null
sudo apt update

echo "[3/4] 安装 Docker Engine 与 Compose 插件..."
sudo apt install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin

echo "[4/4] 将当前用户加入 docker 组..."
sudo usermod -aG docker "$USER"

echo "[OK] Docker 安装完成。"
echo "     请重新登录或执行 newgrp docker 使组权限生效。"
echo "     验证: docker run hello-world && docker compose version"