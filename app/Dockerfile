FROM python:3.12-slim
RUN useradd -r -u 1001 -s /sbin/nologin appuser
WORKDIR /app
COPY app.py .
RUN pip install --no-cache-dir flask==3.0.3
USER appuser
EXPOSE 5000
CMD ["python", "app.py"]

# 说明：使用官方 python:3.12-slim 镜像，
# 其 pip 不受 Ubuntu 24.04 宿主机 PEP 668 限制，容器内可直接安装 Flask。