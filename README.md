# 智能制造质检业务云安全最小防护闭环

一条可复现的云安全防护闭环：业务链（Nginx HTTPS 反向代理 → Flask 质检 API）+ 三个防护点（主机加固 / 加密接入 / 容器安全配置与检测）+ 自动化证据（日志分析、告警日志、U1—U9 验收脚本）。

> 安全边界：仅在本地虚拟机 / 授权实训环境运行；禁止真实容器逃逸利用；禁止扫描非授权目标；禁止提交真实密钥。`certs/` 下的私钥不提交到公开仓库。

## 一、快速开始（助教 10 分钟内部署，Ubuntu 24.04 全新虚拟机）

```bash
# 0) 前置：能联网、有 sudo；建议在虚拟机控制台本地操作（主机加固会禁用密码 SSH 登录）
cd ~/project
chmod +x scripts/*.sh deploy.sh test.sh

# 1) 安装 Docker Engine + Compose 插件，并把当前用户加入 docker 组
bash scripts/setup_docker.sh
newgrp docker                       # 或重新登录，否则 docker ps 报 permission denied
docker run hello-world              # 输出 Hello from Docker! 即成功

# 2)（可选）宿主机 Python 环境，仅本地调试 app.py 用，非必需
bash scripts/setup_host_python.sh .

# 3) 创建必要目录（首次运行必须）
mkdir -p logs/nginx reports/evidence certs tests video

# 4) 一键部署：生成证书 → compose up -d --build → 轮询 /health
bash deploy.sh
# 预期：[OK] 服务已就绪: https://localhost/health

# 5) 主机加固（重要：执行前确认已配 SSH 公钥或在虚拟机控制台本地操作！）
sudo bash scripts/host_hardening.sh

# 6) 容器安全扫描
bash scripts/container_scan.sh                 # 正常容器巡检
docker run -d --name bad-test --privileged nginx:alpine
bash scripts/container_scan.sh bad-test        # 验证告警；返回码非 0
cat reports/evidence/container_alerts.log
docker rm -f bad-test

# 7) 日志分析（先制造一些访问）
for i in $(seq 1 24); do
  curl -ks -X POST https://localhost/api/quality -H 'Content-Type: application/json' \
    -d "{\"image_id\":\"img-$i\"}" >/dev/null
done
python3 scripts/log_analyze.py ./logs/nginx/access.log

# 8) 一键验收（U1—U9）
bash test.sh
# 预期：结果: PASS=N FAIL=0

# 9) 停止与清理（保留 certs/logs/reports 作为证据）
docker compose down
```

## 二、目录说明

| 路径 | 作用 |
| --- | --- |
| `app/` | Flask 质检 API（Dockerfile / app.py，教师提供） |
| `configs/nginx.conf` | HTTPS 反向代理、TLS 1.2/1.3、安全响应头 |
| `certs/` | 自签 CA 与服务器证书（不提交私钥） |
| `docker-compose.yml` | 服务编排 + 容器安全配置 |
| `scripts/` | 加固 / 扫描 / 日志分析 / 环境安装脚本 |
| `logs/nginx/` | Nginx 日志挂载点 |
| `reports/evidence/` | 告警日志与测试证据输出 |
| `tests/test_cases.md` | U1—U9 实测结果表 |
| `video/demo_script.md` | 5 分钟演示脚本与讲解词 |

## 三、三个防护点与威胁对应（速览）

| 防护点 | 关键配置 | 防什么威胁 / 攻击面 |
| --- | --- | --- |
| 主机加固 | `sshd_config.d/10-hardening.conf`；UFW 默认拒绝入站 | 口令爆破、root 直接登录、端口暴露、跳板转发 |
| 加密接入 | TLS 1.2/1.3 + ECDHE；HSTS；仅绑定 127.0.0.1 | 中间人嗅探、SSL Stripping 降级、Docker DNAT 绕过 UFW |
| 容器安全 | `user:1001`、`cap_drop:ALL`、`read_only`、`no-new-privileges` | CVE-2022-0492 / CVE-2019-5736 类提权逃逸、webshell 落地 |

## 四、Ubuntu 24.04 三个关键差异

1. **SSH 端口**由 `ssh.socket` 决定，`sshd_config` 的 `Port` 是 dead config；本实训保持 22 端口，只改认证策略。加固文件用 `10-hardening.conf`（数值小于 `50-cloud-init.conf`），否则密码登录可能仍有效；验证一律用 `sudo sshd -T`。
2. **UFW 管不住 Docker 发布端口**：Docker 通过 nat PREROUTING 的 DNAT 改写目的地址，包不经过 UFW INPUT 链。故把 Nginx 80/443 绑定到 `127.0.0.1` 收敛暴露面，UFW 只管理 SSH。
3. **宿主机 Python 受 PEP 668 保护**：不要在宿主机 `pip install flask`；Flask 依赖只在容器内安装，宿主机日志分析脚本仅用标准库。Ubuntu 24.04 只有 `python3`，没有 `python`。

## 五、常见故障排查

| 现象 | 原因 | 处理 |
| --- | --- | --- |
| `docker ps` 报 permission denied | docker 组未生效 | `newgrp docker` 或重新登录 |
| `docker-compose` 命令不存在 | 未装插件版 | 使用 `docker compose`（无连字符） |
| 改了 PasswordAuthentication no 仍可密码登录 | drop-in 被 50-cloud-init.conf 覆盖 | 加固文件用更小数值前缀，`sshd -T` 确认 |
| ufw 显示 443 未开放但外部仍可访问 | Docker DNAT 绕过 UFW INPUT 链 | 检查 compose 是否绑定 127.0.0.1 |
| 宿主机 `pip install flask` 报 externally-managed-environment | PEP 668 保护 | 不要在宿主机安装，依赖在 Dockerfile 内安装 |
| `python app.py` 报 command not found | 24.04 无 `python` 命令 | 用 `python3 app.py`（容器内 CMD 不受影响） |
| `openssl s_client -tls1_1` 仍能握手 | `ssl_protocols` 含 TLSv1.1 | 检查 nginx.conf，只保留 TLSv1.2 / TLSv1.3 |
| container_scan.sh 对 bad-test 无告警 | 脚本未实现 Privileged 检查 | 用 `docker inspect --format '{{.HostConfig.Privileged}}'` 判断 |
| 容器都 Up、`nginx -t` 通过，但 `curl` 返回 `000`（约 20 秒后 RST） | Docker 网桥丢失 IPv4 网关（`ip -4 addr` 无 `br-` 地址） | `docker compose down` → `sudo systemctl restart docker` → `docker compose up -d`，用 `ip -br addr` 确认 `br-xxxx` 已有 `172.x.0.1/16` |

## 六、现场抽测应对

- 若被注释掉 `cap_drop: ALL`：运行 `bash scripts/container_scan.sh`，日志会输出 `CapDrop 未包含 ALL`，脚本退出码 1；解释其对应 CAP_SYS_ADMIN / CVE-2022-0492 逃逸风险。恢复配置后 `docker compose up -d` 即回到零告警。
- 若 `ssl_protocols` 被加回 TLSv1.1：运行 `bash test.sh`，U4 会 `[FAIL]`（其余 12 项照常 PASS），定位到 `configs/nginx.conf` 的 `ssl_protocols` 行。
- 若改 `user` 为 `root` 或删除 `no-new-privileges`：分别命中 U7c 或 U7e 的手工验证项，扫描脚本也会报「以 root 或空 User 运行」「未设置 no-new-privileges」。

## 七、回滚与恢复（改坏了怎么退回去）

| 改动 | 回滚命令 | 回滚后如何确认 |
| --- | --- | --- |
| 主机加固 | `sudo rm -f /etc/ssh/sshd_config.d/10-hardening.conf && sudo systemctl restart ssh.socket && sudo systemctl reload ssh`；防火墙 `sudo ufw disable` | `sudo sshd -T \| grep -E '^(permitrootlogin\|passwordauthentication\|maxauthtries)'` 回到加固前值 |
| compose / nginx 配置 | `git checkout -- docker-compose.yml configs/nginx.conf`（或从 `.bak` 恢复）→ `docker compose up -d --build` | `bash test.sh` 末行 `PASS=13 FAIL=0` |
| 部署残留 | `docker compose down --remove-orphans`（删容器与 frontend/backend 两张网络）；`certs/`、`logs/`、`reports/` 保留作证据 | `docker compose ps` 无残留容器；`docker network ls` 无 `project_frontend/backend` |
| 整个环境 | 恢复 VMware 快照（步骤 0 先打快照） | 恢复后 `logs/nginx/access.log` 会回到快照时刻，需重放流量补证据 |

> 回滚 SSH 加固后密码登录会恢复，必须在虚拟机控制台或已确认公钥可用时操作，否则会把自己锁在门外。

## 八、提交物与加分项（GitHub）

| 提交物 | 位置 | 说明 |
| --- | --- | --- |
| 完整项目 | `project/` | 8 个必做文件全部补全；上传前确认 LF 行尾（`.gitattributes` 已锁 `eol=lf`） |
| 实测用例表 | `tests/test_cases.md` | U1—U9 + U7d/U7e 实测结果已填写 |
| 原始日志与证据 | `logs/nginx/access.log`、`reports/evidence/*` | 原始日志、`container_alerts.log`、`top_ips.csv`、`bad_requests.csv`、`log_summary.txt` |
| 演示视频 | `video/demo_script.md`（脚本） | 按脚本录制 5 分钟，命名 `云计算251-Cloud Rampart-演示视频.mp4` |

推送 GitHub（加分项，仓库不要包含私钥与证据）：

```bash
cd project
git init && git add . && git commit -m "feat: 云安全最小防护闭环（部署/加固/TLS/容器扫描/日志分析/验收）"
git remote add origin https://github.com/yue0908/cloud-rampart-qc-security.git
git branch -M main && git push -u origin main
```

`.gitignore` 已排除 `certs/`、`logs/`、`reports/`、`.venv/`、`__pycache__/`；推送前自查 `git status --short` 不应出现证书与日志，`grep -rn "BEGIN.*PRIVATE KEY" . --exclude-dir=.git` 应无输出。
