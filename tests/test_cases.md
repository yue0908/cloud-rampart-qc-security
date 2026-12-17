# U1—U9 验收测试用例与实测结果

> 说明：本表列出测试用例、操作命令、预期结果、判定标准与实测结果。`bash test.sh` 可一键跑完并输出 `[PASS]/[FAIL]`。
> 实测环境：本地 VMware 虚拟机，Ubuntu 24.04.3 LTS（noble）/ Python 3.12.3 / Docker 29.10.2 / OpenSSL 3.0.x；2026-12-13 首次全量实跑，2026-12-16 修复 D7 后复跑确认。
> 实测结果栏为命令原始输出的摘要，完整截图见报告第 9 章（图 9-1、9-2）与各章插图。

| 编号 | 验收点 | 操作命令 | 预期结果 | 判定标准 | 实测结果 |
| --- | --- | --- | --- | --- | --- |
| U1 | 一键部署 | `bash deploy.sh` | 输出 `[OK] 服务已就绪`；`docker compose ps` 中 qc-api running | HTTPS `https://localhost/health` 可访问 | PASS：输出 `[OK] 服务已就绪: https://localhost/health`；`qc-api`、`qc-nginx` 均为 Up；`/health` 返回 `{"service":"quality-api","status":"ok"}` |
| U2 | HTTPS 业务 | `curl -ks -X POST https://localhost/api/quality -H 'Content-Type: application/json' -d '{"image_id":"t1"}'` | 返回含 `"result"` 的 JSON | 响应体含 `result` 字段 | PASS：返回 `{"confidence":0.9xxx,"image_id":"t1","model_version":"yolo-qc-v1.2","result":"pass"}` |
| U3 | HTTP 跳转 | `curl -I http://localhost` | 返回 301/308，Location 指向 https | 状态码 ∈ {301,308} | PASS：`HTTP/1.1 301 Moved Permanently`，`Location: https://localhost/` |
| U4 | 弱 TLS 禁用 | `openssl s_client -connect localhost:443 -tls1_1 </dev/null` | 握手失败（handshake failure / no protocols） | TLS 1.1 无法建立连接 | PASS：`alert protocol version`，未建立会话（`s_client` 非 0 退出）；同命令 `-tls1_2` / `-tls1_3` 可握手（图 4-4） |
| U5a | SSH root 登录禁用 | `sudo sshd -T \| grep permitrootlogin` | `permitrootlogin no` | 有效值为 no | PASS：`permitrootlogin no`（加固前为 `prohibit-password`，加固后 `sshd -T` 合并有效值已变，图 3-2） |
| U5b | SSH 密码登录禁用 | `sudo sshd -T \| grep passwordauthentication` | `passwordauthentication no` | 有效值为 no | PASS：`passwordauthentication no`（加固前 `yes`）；另起会话密码登录被拒 `Permission denied (publickey)` |
| U6 | UFW 启用 | `sudo ufw status` | `Status: active` | 状态为 active | PASS：`Status: active`，`Default: deny (incoming), allow (outgoing)`，仅 `22/tcp ALLOW IN` |
| U6b | 回环绑定 | `ss -tlnp \| grep 127.0.0.1:443` | 存在 `127.0.0.1:443` 监听，无 `0.0.0.0:443` | 仅回环暴露 | PASS：仅 `127.0.0.1:80` 与 `127.0.0.1:443` 两条监听，无 `0.0.0.0:443`；外部机器访问超时/被拒 |
| U7a | API 非 privileged | `docker inspect --format '{{.HostConfig.Privileged}}' qc-api` | `false` | 值为 false | PASS：`false` |
| U7b | CapDrop ALL | `docker inspect --format '{{json .HostConfig.CapDrop}}' qc-api` | `["ALL"]` | 包含 ALL | PASS：`["ALL"]` |
| U7c | 非 root 用户 | `docker inspect --format '{{.Config.User}}' qc-api` | `1001:1001` | 以数字 uid 开头且非 0 | PASS：`1001:1001`；容器内 `id` 为 `uid=1001(appuser) gid=1001(appuser)` |
| U7d | 只读根文件系统 | `docker inspect --format '{{.HostConfig.ReadonlyRootfs}}' qc-api` | `true` | 值为 true | PASS（手工验证，图 9-2）：`true`；容器内 `touch /x` 报 `Read-only file system` |
| U7e | no-new-privileges | `docker inspect --format '{{json .HostConfig.SecurityOpt}}' qc-api` | 含 `no-new-privileges:true` | 配置存在 | PASS（手工验证，图 9-2）：`["no-new-privileges:true"]` |
| U8 | 危险容器检测 | 预置 `docker run -d --name bad-test --privileged nginx:alpine` 后 `bash scripts/container_scan.sh bad-test` | `container_alerts.log` 出现 `Privileged=true`，脚本返回码非 0 | 日志含该字符串 | PASS：告警日志四条——`bad-test: Privileged=true`、`以 root 或空 User 运行（User=''）`、`未设置 no-new-privileges`、`CapDrop 未包含 ALL（当前: null）`；退出码 1。同次 `container_scan.sh` 扫 `qc-api` 零告警、退出码 0，`qc-nginx` 命中三条已记录的已知项 |
| U9 | 日志分析 | `python3 scripts/log_analyze.py ./logs/nginx/access.log` | 生成 `top_ips.csv`、`bad_requests.csv`、`log_summary.txt` | 三文件均存在 | PASS：三文件生成于 `reports/evidence/`；摘要为请求总数 28、唯一 IP 1、4xx/5xx 4，Top IP `172.19.0.1: 28`，高频 4xx 为 `/admin`、`/.env`、`/phpmyadmin`、`/wp-login.php` 各 1 条 404 |

## 统计

- 一键执行：`bash test.sh` → 末行输出 `结果: PASS=13 FAIL=0`
- 通过率：13/13 = 100%
- 断言口径：`test.sh` 含 13 条断言（U1、U2、U3、U4、U5a、U5b、U6、U6b、U7a、U7b、U7c、U8、U9）；U7d、U7e 未写入脚本断言，已用 `docker inspect` 手工验证并记入本表。

## 复跑注意

- U5a/U5b/U6 需要 sudo，U8 会临时创建并删除 `bad-test` 容器，因此 `test.sh` 需在有 sudo 与 Docker 权限的会话里跑。
- 日志数字（28 / 4 / `172.19.0.1: 28`）以清空 `access.log` 后重放「24 次业务请求 + 4 次探测请求」为准；若未清空日志，请求总数会更大，属正常，不算失败。
- 若 U4 失败，先查 `configs/nginx.conf` 的 `ssl_protocols` 是否被改回含 `TLSv1.1`，再 `docker compose restart nginx` 后重跑；若批量全 FAIL，先跑 `docker compose ps` 与 `curl -k https://localhost/health` 判断是服务未起还是检测脚本问题。
