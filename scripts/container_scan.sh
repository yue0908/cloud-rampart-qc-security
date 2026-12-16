#!/usr/bin/env bash
set -euo pipefail

EVIDENCE_DIR="${EVIDENCE_DIR:-./reports/evidence}"
mkdir -p "$EVIDENCE_DIR"
OUT="${EVIDENCE_DIR}/container_alerts.log"
: > "$OUT"

alert() { echo "[ALERT] $*" | tee -a "$OUT"; }
info()  { echo "[INFO]  $*"; }

info "Ubuntu 24.04 默认 apparmor_restrict_unprivileged_userns=1；本脚本审计 Docker 配置，不审计 AppArmor profile。"

# TODO 1: 支持扫描所有运行中容器，或只扫描参数指定的容器
# 实现：不传参数 -> 扫描全部运行中容器（docker ps）；传参 -> 只扫描指定名字/ID（可传多个）。
if [[ $# -gt 0 ]]; then
  CONTAINERS=("$@")
else
  # 只取运行中的容器；读取失败时给出空数组，避免 set -u 报错
  mapfile -t CONTAINERS < <(docker ps --format '{{.Names}}' 2>/dev/null || true)
fi

if [[ ${#CONTAINERS[@]} -eq 0 ]]; then
  info "没有扫描到运行中的容器。"
fi

# TODO 2: 对每个容器检查以下 8 类风险，发现即调用 alert 写入日志：
#   1) Privileged=true
#   2) CapAdd 包含 SYS_ADMIN / SYS_MODULE / SYS_PTRACE / ALL
#   3) 挂载了 /var/run/docker.sock
#   4) 挂载了 /proc、/sys、/dev、/boot 等敏感宿主路径
#   5) 以 root 或空 User 运行
#   6) 未设置 no-new-privileges
#   7) CapDrop 未包含 ALL
#   8) 输出告警日志到 reports/evidence/container_alerts.log
# 提示：docker inspect --format '{{json .HostConfig.CapAdd}}' <容器>
#       可查看能力配置；其他字段同理
for c in "${CONTAINERS[@]}"; do
  # docker inspect 失败（容器不存在）则跳过，避免脚本中断
  if ! docker inspect "$c" >/dev/null 2>&1; then
    info "跳过不存在的容器: $c"
    continue
  fi
  info "检查容器: $c"

  # 规则 1：Privileged=true —— 特权容器几乎等价于宿主机 root，可直接访问全部设备与命名空间，
  #          是 CVE-2019-5736 / CVE-2022-0492 等逃逸的最终放大条件。
  priv=$(docker inspect --format '{{.HostConfig.Privileged}}' "$c" 2>/dev/null || echo false)
  [[ "$priv" == "true" ]] && alert "$c: Privileged=true（特权容器，高危）"

  # 规则 2：危险 CapAdd —— SYS_ADMIN 可挂载文件系统/操作 cgroup（CVE-2022-0492 release_agent），
  #          SYS_MODULE 可加载内核模块，SYS_PTRACE 可调试宿主机进程，ALL 等于放开全部能力。
  capadd=$(docker inspect --format '{{json .HostConfig.CapAdd}}' "$c" 2>/dev/null || echo 'null')
  for dangerous in SYS_ADMIN SYS_MODULE SYS_PTRACE ALL; do
    echo "$capadd" | grep -q "\"${dangerous}\"" && alert "$c: CapAdd 含危险能力 ${dangerous}（当前: ${capadd}）"
  done

  # 规则 3：挂载 docker.sock —— 拿到 socket 等于拿到宿主机 Docker API，可直接起特权容器逃逸。
  binds=$(docker inspect --format '{{json .HostConfig.Binds}}' "$c" 2>/dev/null || echo 'null')
  mounts=$(docker inspect --format '{{json .Mounts}}' "$c" 2>/dev/null || echo 'null')
  { echo "$binds"; echo "$mounts"; } | grep -q 'docker.sock' && alert "$c: 挂载 /var/run/docker.sock（可劫持 Docker daemon）"

  # 规则 4：敏感宿主路径挂载 —— /proc /sys /dev /boot 泄露宿主信息或设备，给逃逸提供跳板。
  for sens in /proc /sys /dev /boot; do
    { echo "$binds"; echo "$mounts"; } | grep -q "\"${sens}\(:\|$\|/\| \)" && alert "$c: 挂载敏感宿主路径 ${sens}"
  done

  # 规则 5：以 root/空 User 运行 —— 容器进程 uid 0，一旦逃逸即为宿主 root。
  user=$(docker inspect --format '{{.Config.User}}' "$c" 2>/dev/null || echo '')
  if [[ -z "$user" || "$user" == "root" || "$user" == "0" || "$user" == "0:0" ]]; then
    alert "$c: 以 root 或空 User 运行（User='${user}'）"
  fi

  # 规则 6：未设置 no-new-privileges —— setuid 程序可在容器内二次提权。
  secopt=$(docker inspect --format '{{json .HostConfig.SecurityOpt}}' "$c" 2>/dev/null || echo 'null')
  echo "$secopt" | grep -q 'no-new-privileges' || alert "$c: 未设置 no-new-privileges"

  # 规则 7：CapDrop 未包含 ALL —— 未丢弃全部能力，保留的 capabilities 可被滥用。
  capdrop=$(docker inspect --format '{{json .HostConfig.CapDrop}}' "$c" 2>/dev/null || echo 'null')
  echo "$capdrop" | grep -q '"ALL"' || alert "$c: CapDrop 未包含 ALL（当前: ${capdrop}）"
done

# 规则 8：告警已由 alert() 逐条 tee 到 $OUT；这里汇总结果并给出退出码，便于 test.sh 判定。
echo ""
if [[ -s "$OUT" ]]; then
  echo "[RESULT] 发现告警，详见: $OUT"
  exit 1
else
  echo "[RESULT] 未发现高危配置"
fi


# 验收要求：教师预置 docker run -d --name bad-test --privileged nginx:alpine 后，
# 运行 bash scripts/container_scan.sh bad-test，container_alerts.log 中必须出现 Privileged=true。
