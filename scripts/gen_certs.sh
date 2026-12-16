#!/usr/bin/env bash
set -euo pipefail

CERT_DIR="${1:-./certs}"
mkdir -p "$CERT_DIR" && cd "$CERT_DIR"

# ---------- 1. SSL生成客户端证书  ----------
# TODO 1: 使用rsa生成ca.key，长度2048
# 实现：生成 CA 根私钥，只在本机保存，权限 600，绝不提交到公开仓库。
openssl genrsa -out ca.key 2048

# TODO 2: 根据ca.key生成10年的ca.crt证书，使用-subj配置信息如下-subj "/C=CN/O=Training/CN=QC-Training-CA" 
# 实现：-x509 直接自签，-days 3650 即 10 年，-sha256 指定摘要算法。
openssl req -x509 -new -nodes -key ca.key -sha256 -days 3650 \
  -subj "/C=CN/O=Training/CN=QC-Training-CA" -out ca.crt

# ---------- 2. SSL生成服务端证书  ----------
# TODO 1: 使用rsa生成server.key，长度2048
# 实现：服务端私钥仅本地生成、权限 600，不硬编码进 nginx.conf，不提交到公开仓库。
openssl genrsa -out server.key 2048
# 由 server.key 生成 CSR（证书签名请求），CN=localhost 配合下方 SAN 扩展，使主机名校验通过。
openssl req -new -key server.key -subj "/C=CN/O=Training/CN=localhost" -out server.csr

# TODO 2: 根据ca.key生成server.crt证书，使用-subj配置信息如下-subj "/C=CN/O=Training/CN=localhost" 
# 实现：用 CA 签发服务端证书，并通过 san.ext 写入 SAN；
# 现代浏览器/curl 只认 SAN，不看 CN，缺 SAN 会报主机名不匹配。
cat > san.ext <<EOF
subjectAltName = DNS:localhost, IP:127.0.0.1
EOF
openssl x509 -req -in server.csr -CA ca.crt -CAkey ca.key -CAcreateserial \
  -out server.crt -days 825 -sha256 -extfile san.ext

rm -f server.csr san.ext
chmod 600 ca.key server.key
echo "[OK] 证书已生成: $CERT_DIR/{ca.crt,server.crt,server.key}"
