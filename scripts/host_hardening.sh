#!/usr/bin/env bash
set -euo pipefail

CONFIG_FILE="${CONFIG_FILE:-./config.env}"
[[ -f "$CONFIG_FILE" ]] && source "$CONFIG_FILE"

MAX_AUTH_TRIES="${MAX_AUTH_TRIES:-3}"
UFW_PORTS="${UFW_PORTS:-22}"

log()  { echo "[$(date '+%F %T')] $*"; }
fail() { echo "[FAIL] $*" >&2; exit 1; }

[[ $EUID -eq 0 ]] || fail "请使用 sudo 运行"

# ---------- 1. SSH 加固 ----------
# TODO 1: 在 /etc/ssh/sshd_config.d/ 下写入加固配置
#         要求：禁止 root 登录、禁用密码登录、禁用空密码、
#         限制 MaxAuthTries、禁用 X11 和 TCP 转发
#         注意：文件名数值必须小于 50-cloud-init.conf，否则可能被覆盖
#
# 实现说明（防什么威胁）：
#  - PermitRootLogin no：禁止 root 直接登录，缩小暴力破解的账号面；root 是攻击者的首选目标。
#  - PasswordAuthentication no：禁用密码登录，只接受公钥，彻底抵御在线口令爆破/撞库。
#  - PermitEmptyPasswords no：禁止空口令账户远程登录。
#  - MaxAuthTries 3：限制单次连接的认证尝试次数，进一步抑制爆破。
#  - X11Forwarding / AllowTcpForwarding no：关闭 X11 与 TCP 转发，防止被用作跳板/端口转发隧道。
# 关键坑：Ubuntu 24.04 云镜像在 /etc/ssh/sshd_config.d/50-cloud-init.conf 里可能覆盖
# 密码登录设置；由于 sshd 采用"先读到的值生效"，文件名必须小于 50- 前缀，故用 10-hardening.conf。
SSHD_DROPIN="/etc/ssh/sshd_config.d/10-hardening.conf"
log "写入 SSH 加固配置: $SSHD_DROPIN"
cat > "$SSHD_DROPIN" <<EOF
# Managed by host_hardening.sh — do not edit manually
PermitRootLogin no
PasswordAuthentication no
PermitEmptyPasswords no
MaxAuthTries ${MAX_AUTH_TRIES}
X11Forwarding no
AllowTcpForwarding no
AllowAgentForwarding no
EOF
chmod 644 "$SSHD_DROPIN"

# TODO 2: 用 sshd -t 检查语法，用 sshd -T 验证有效值
# sshd -t 只做语法检查；sshd -T 输出的才是合并 drop-in 后的最终有效值，
# 验证必须看 sshd -T，不能只看文件内容。
sshd -t || fail "sshd 配置语法检查失败"
log "SSH 有效值验证:"
sshd -T | grep -Ei '^(permitrootlogin|passwordauthentication|permitemptypasswords|maxauthtries|x11forwarding|allowtcpforwarding)' || fail "无法读取 sshd 有效配置"

# TODO 3: 重载 ssh 服务
# 24.04 由 ssh.socket 激活，本实训不改端口，只让认证策略生效，reload/restart 服务即可。
if systemctl is-active --quiet ssh.socket 2>/dev/null; then
  systemctl restart ssh.socket 2>/dev/null || true
fi
systemctl reload ssh 2>/dev/null || systemctl restart ssh 2>/dev/null || service ssh restart 2>/dev/null || true
log "SSH 服务已重载。"

# ---------- 2. UFW ----------
# TODO 4: 默认拒绝入站、允许出站
# 收缩主机暴露面，抵御未授权端口扫描与横向探测。
ufw default deny incoming >/dev/null
ufw default allow outgoing >/dev/null

# TODO 5: 仅放行 config.env 中 UFW_PORTS 指定的端口
for p in ${UFW_PORTS}; do
  ufw allow "${p}/tcp" comment 'managed-by-hardening' >/dev/null || true
done

# TODO 6: 启用 UFW
# --force 跳过交互确认；重复执行不会报错，满足幂等要求。
ufw --force enable >/dev/null
log "UFW 状态:"
ufw status
ufw status | grep -q 'Status: active' || fail "UFW 未启用"

# 提示：Docker 发布端口不经过 UFW INPUT 链，不要指望 UFW 限制 Docker 端口
# 原因：Docker 的端口映射在 nat PREROUTING 阶段就通过 DNAT 改写目的地址，包不经过 INPUT 链。
# 本实训因此把 Nginx 的 80/443 只绑定到 127.0.0.1，由 DNAT 的目的地址限制来收敛暴露面。

# ---------- 3. 账户与权限 ----------
# TODO 7: 检查 /etc/shadow 中的空密码账户并输出警告
# 空密码账户可被无口令登录，是重大隐患。awk 第 2 字段为空即空密码（锁定账户为 !/*，不报警）。
EMPTY_PW=$(awk -F: '($2==""){print $1}' /etc/shadow)
if [[ -n "$EMPTY_PW" ]]; then
  log "[WARN] 发现空密码账户: $EMPTY_PW（建议 passwd -l 锁定）"
else
  log "未发现空密码账户。"
fi

# TODO 8: 修正 /etc/ssh/sshd_config 和 /etc/shadow 的权限
# shadow 仅 root 可读（600，属组 shadow）；sshd_config 仅 root 可写（600）。
# 权限过宽会让普通用户读到口令哈希、或改写 sshd 配置植入后门。
chown root:shadow /etc/shadow 2>/dev/null || true
chmod 600 /etc/shadow 2>/dev/null || true
chown root:root /etc/ssh/sshd_config 2>/dev/null || true
chmod 600 /etc/ssh/sshd_config 2>/dev/null || true
log "已修正 /etc/shadow 与 /etc/ssh/sshd_config 权限。"

log "主机加固完成。"


# ------------ 说明 ----------------------#
# 以上为完整实现（骨架要求 1–8）。
# 验收要求：连续执行两次不报错（幂等）；
# sudo sshd -T 显示 permitrootlogin no、passwordauthentication no；sudo ufw status 显示 Status: active。
