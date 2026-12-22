#!/usr/bin/env bash

# test.sh 要求：一条命令跑完验收用例 U1—U9，输出 [PASS]/[FAIL] 和最终统计。至少覆盖：

# 编号	验收点	预期
# U1	一键部署	qc-api 容器 running
# U2	HTTPS 业务	curl -ks -X POST https://localhost/api/quality 返回含 result 的 JSON
# U3	HTTP 跳转	curl -I http://localhost 返回 301/308
# U4	弱 TLS 禁用	openssl s_client -tls1_1 握手失败
# U5	SSH 有效值	sudo sshd -T 显示 permitrootlogin no、passwordauthentication no
# U6	UFW 启用	sudo ufw status 显示 Status: active
# U6b	回环绑定	ss -tln 显示 127.0.0.1:443 且无 0.0.0.0:443
# U7	API 容器安全	docker inspect qc-api：非 privileged、CapDrop ALL、非 root
# U8	危险容器检测	预置 bad-test 后运行扫描脚本，日志出现 Privileged=true
# U9	日志分析	生成 top_ips.csv
# 提示：U5/U6 需要 sudo；U8 可以临时创建 bad-test 容器后删除，也可以要求教师预置。学生需自行决定并写进 README。



# 实现说明：不用 set -e，否则单条用例失败会中断整轮验收；
# 用 ok()/ng() 分别累加 PASS/FAIL，末行输出统计并以 FAIL 数作为退出码。
set -uo pipefail
PASS=0; FAIL=0
ok() { echo "[PASS] $*"; PASS=$((PASS+1)); }
ng() { echo "[FAIL] $*"; FAIL=$((FAIL+1)); }

# U1 一键部署：qc-api 容器 running（先整体捕获输出再 grep，避免 pipefail 下 SIGPIPE 误判）
ps_out=$(docker compose ps --status running 2>/dev/null || true)
grep -q 'qc-api' <<<"$ps_out" \
  && ok "U1 API 运行" || ng "U1 API 未运行"

# U2 HTTPS 业务：返回含 result 的 JSON
curl -ksf -X POST https://localhost/api/quality -H 'Content-Type: application/json' \
  -d '{"image_id":"t1"}' 2>/dev/null | grep -q '"result"' \
  && ok "U2 HTTPS 业务" || ng "U2 HTTPS 失败"

# U3 HTTP 跳转：301/308
code=$(curl -kso /dev/null -w '%{http_code}' http://localhost/ 2>/dev/null)
[[ "$code" =~ ^30[178]$ ]] && ok "U3 HTTP→HTTPS ($code)" || ng "U3 状态码=$code"

# U4 弱 TLS 禁用：tls1_1 握手失败
tls11=$(openssl s_client -connect localhost:443 -tls1_1 </dev/null 2>&1 || true)
echo "$tls11" | grep -qi 'handshake failure\|no protocols\|unsupported protocol\|alert protocol version' \
  && ok "U4 TLS 1.1 禁用" || ng "U4 TLS 1.1 仍可用"

# U5 SSH 有效值（必须看 sshd -T 合并后的值，不看文件内容）
# 先整体捕获输出再 grep：grep -q 命中即退出会让仍在写入的 sshd 收到 SIGPIPE，
# 在 set -o pipefail 下被误判为失败（Ubuntu 24.04 sudo 默认 use_pty 时易触发）。
sshd_t=$(sudo sshd -T 2>/dev/null || true)
grep -q '^permitrootlogin no' <<<"$sshd_t" \
  && ok "U5a root 登录禁用" || ng "U5a 未禁用 root 登录"
grep -q '^passwordauthentication no' <<<"$sshd_t" \
  && ok "U5b 密码登录禁用" || ng "U5b 未禁用密码登录"

# U6 UFW 启用
ufw_t=$(sudo ufw status 2>/dev/null || true)
grep -q 'Status: active' <<<"$ufw_t" \
  && ok "U6 UFW 启用" || ng "U6 UFW 未启用"

# U6b 443 仅绑定回环
if ss -tln 2>/dev/null | grep -q '127.0.0.1:443'; then
  if ss -tln 2>/dev/null | grep -q '0.0.0.0:443'; then
    ng "U6b 443 同时暴露 0.0.0.0"
  else
    ok "U6b 443 仅绑定回环"
  fi
else
  ng "U6b 443 未绑定回环"
fi

# U7 API 容器安全（同样先捕获输出再 grep，避免 pipefail 下 SIGPIPE 误判）
priv=$(docker inspect --format '{{.HostConfig.Privileged}}' qc-api 2>/dev/null || true)
grep -q 'false' <<<"$priv" \
  && ok "U7a 非 privileged" || ng "U7a privileged 异常"
capdrop=$(docker inspect --format '{{json .HostConfig.CapDrop}}' qc-api 2>/dev/null || true)
grep -q '"ALL"' <<<"$capdrop" \
  && ok "U7b CapDrop ALL" || ng "U7b CapDrop 缺少 ALL"
userid=$(docker inspect --format '{{.Config.User}}' qc-api 2>/dev/null || true)
grep -qE '^[0-9]+' <<<"$userid" \
  && ok "U7c 非 root 用户" || ng "U7c User 为空或 root"

# U8 危险容器检测（临时创建 bad-test，先抓输出再 grep，避免 pipefail 干扰）
docker rm -f bad-test >/dev/null 2>&1 || true
docker run -d --name bad-test --privileged nginx:alpine >/dev/null 2>&1 || true
scan_out=$(bash scripts/container_scan.sh bad-test 2>/dev/null || true)
echo "$scan_out" | grep -q 'Privileged=true' \
  && ok "U8 检测到 privileged 告警" || ng "U8 未检测到告警"
docker rm -f bad-test >/dev/null 2>&1 || true

# U9 日志分析
python3 scripts/log_analyze.py ./logs/nginx/access.log >/dev/null 2>&1 \
  && [[ -f reports/evidence/top_ips.csv ]] \
  && ok "U9 日志分析输出 CSV" || ng "U9 日志分析失败"

echo ""; echo "结果: PASS=$PASS FAIL=$FAIL"
[[ "$FAIL" -eq 0 ]]
