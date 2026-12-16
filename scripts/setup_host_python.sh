#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="${1:-.}"
cd "$PROJECT_DIR"

echo "[1/3] 安装 Python 基础包..."
sudo apt update
sudo apt install -y python3 python3-venv python3-pip

echo "[2/3] 创建虚拟环境 .venv..."
if [[ ! -d .venv ]]; then
  python3 -m venv .venv
fi

echo "[3/3] 安装 Flask（虚拟环境内）..."
source .venv/bin/activate
pip install --upgrade pip
pip install flask==3.0.3

echo "[OK] Python 与 Flask 安装完成。"
echo "     Python: $(python --version)"
echo "     Flask : $(python -c 'import flask; print(flask.__version__)')"
echo "     后续使用前请先: source .venv/bin/activate"

# 说明：宿主机上的 Flask 只用于本地调试 app.py，不是实训运行的必需项。真正运行质检 API 的是容器内的 Flask。