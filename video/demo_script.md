# 5 分钟演示视频脚本与讲解词（智能制造质检业务云安全最小防护闭环）

> 录制建议：Ubuntu 24.04 虚拟机控制台，终端字号放大，浏览器与终端分屏。全程真实操作，不念稿式朗读，按下方时间点推进。括号内为屏幕操作提示，正文为可照读的讲解词。

## 实际录制计划

| 项 | 安排 |
| --- | --- |
| 录制环境 | 本地 VMware 的 Ubuntu 24.04.3 虚拟机（D7 修复后状态），终端字号 ≥ 18，先 `clear` 再敲命令 |
| 录制工具 | EV 录屏（桌面已装），1280×720 / 30fps，麦克风单声道，录前测试 5 秒音量 |
| 讲解分工 | 0:00—1:30 24-胡欣月（背景 + 部署）；1:30—2:30 20-张鹏程（主机加固）；2:30—3:30 39-徐羞凤（容器扫描）；3:30—5:00 01-张思悦（日志证据 + 局限） |
| 拍摄顺序 | 先录 2:30—4:30 的两段终端实操，再录 0:00—1:30 与 4:30—5:00 的 PPT 讲解，最后补 `bash test.sh` 全 PASS 一屏 |
| 画面与数字必须对齐 | `PASS=13 FAIL=0`；日志摘要 请求总数 28 / 唯一 IP 1 / 4xx-5xx 4 / Top IP `172.19.0.1: 28`；bad-test 四条告警含 `Privileged=true`，退出码 1 |
| 录前准备 | 先 `sudo truncate -s 0 logs/nginx/access.log`，把 24 次业务 + 4 次探测写成 `/tmp/gen24.sh`、`/tmp/gen404.sh` 两个短脚本，录时直接 `bash` |
| 时长控制 | 每段讲词约 110—130 字/30 秒，全片压在 5:00 以内；NG 只重录该时间段，不做整段重来 |
| 后期与命名 | 剪映（桌面已装）拼段、加 3 处字幕（PASS=13 / Privileged=true / 172.19.0.1: 28），导出 `云计算251-Cloud Rampart-演示视频.mp4`，1080p 以下码率 4—6 Mbps |
| 交付前自查 | 播放检查：无黑屏长于 2 秒、无密码/终端私钥出现、`certs/` 内容不入镜；文件大小 < 200MB（提交平台限制） |

---

## 0:00—0:30  业务背景与威胁模型

【屏幕：答辩 PPT 第 4 页架构图】

讲解词：
“大家好，我们小组做的是智能制造质检业务的云安全最小防护闭环。业务链是：质检图片请求先进 Nginx 做 HTTPS 加密接入，再反向代理到后端的 Flask 质检 API 容器，访问写日志，主机侧做加固，同时对容器做安全配置扫描，最后产出告警和测试报告。我们聚焦三个真实威胁：第一，明文 HTTP 和弱 TLS 会被中间人嗅探、降级；第二，特权容器和危险 capabilities 能通向容器逃逸，典型如 CVE-2022-0492；第三，没有日志就没有可审计证据。目标是让业务能跑起来，同时把这三个防护点做成可复现的证据。”

---

## 0:30—1:30  一键部署与 HTTPS

【屏幕：终端执行 bash deploy.sh；随后浏览器打开 https://localhost/health】

讲解词：
“首先一键部署。执行 deploy.sh，它做三件事：生成自签 CA 和服务器证书、docker compose 起服务、轮询 health 直到就绪。可以看到输出 `[OK] 服务已就绪`。浏览器访问 health 返回 JSON，说明 HTTPS 业务通了。再看 HTTP，访问 http://localhost 返回 301 跳转到 https——这样明文入口被堵住。用 curl 调质检 API，也返回了含 result 的 JSON。注意我们的 80 和 443 只绑定在 127.0.0.1，外部网络访问不到，这是为了配合 UFW——因为 Docker 的端口映射走 DNAT，绕过 UFW 的 INPUT 链，所以我们从端口绑定这一层收敛暴露面。”

---

## 1:30—2:30  主机加固前后对比

【屏幕：先展示加固前 sshd -T，再 sudo bash scripts/host_hardening.sh，然后再 sshd -T 和 ufw status】

讲解词：
“主机加固脚本做三类事。第一，SSH：写入 sshd_config.d/10-hardening.conf，禁止 root 登录、禁用密码登录、限制认证次数、关闭 X11 和 TCP 转发。这里文件名用了 10- 前缀，因为 Ubuntu 24.04 云镜像有 50-cloud-init.conf，数字更小才会先生效。验证不能只看文件，要用 sshd -T 看合并后的有效值——加固前 passwordauthentication 是 yes，加固后是 no。第二，UFW：默认拒绝入站、放行 SSH、启用防火墙，status 显示 active。第三，检查空密码账户、修正 shadow 和 sshd_config 权限。脚本是幂等的，重复执行不报错。”

---

## 2:30—3:30  容器安全配置与危险容器扫描

【屏幕：docker inspect qc-api 展示 User/CapDrop/ReadonlyRootfs；运行 container_scan.sh；启动 bad-test 后再次扫描并 cat 告警日志】

讲解词：
“容器侧我们做了最小权限：qc-api 用 uid 1001 非 root 运行，cap_drop ALL 丢弃全部 capabilities，根文件系统只读、只有 /tmp 可写，并设置 no-new-privileges 阻止 setuid 提权。cap_drop ALL 的意义是阻断 CAP_SYS_ADMIN 挂载 cgroup 写 release_agent 这类逃逸路径，也就是 CVE-2022-0492；非 root 和只读根文件系统则是纵深防御的另外两层。扫描脚本有 8 条规则，覆盖 privileged、危险 CapAdd、docker.sock 挂载、敏感宿主路径、root 运行、no-new-privileges、CapDrop。正常巡检里 qc-api 零告警；qc-nginx 用的是官方镜像，会报 root 运行、可提权、能力未收三条，我们把它作为已知项记在报告 8.8，不算漏配。现在起一个 --privileged 的 bad-test 容器再扫描，日志里会明确出现 `Privileged=true` 以及另外三条告警，脚本返回 1——检测能力得到验证。”

---

## 3:30—4:30  日志分析与证据文件

【屏幕：for 循环制造 24 次访问，运行 log_analyze.py，cat 生成的三个文件】

讲解词：
“日志分析脚本只用 Python 标准库，解析 Nginx combined 格式的 access.log，统计请求总数、唯一 IP、Top 10 访问 IP，以及高频的 4xx/5xx 异常路径。我们先把日志清空，制造 24 次正常业务请求，再用扫描器 UA 访问 /admin、/wp-login.php、/phpmyadmin、/.env 四个不存在的路径，各产生一条 404。运行脚本后，摘要显示请求总数 28、唯一 IP 1、4xx-5xx 4，Top IP 是 `172.19.0.1` 共 28 次——这是 docker-proxy 转发后以网桥网关作为源地址，不是 127.0.0.1；reports/evidence 下生成了 top_ips.csv、bad_requests.csv 和 log_summary.txt。Top IP 能帮我们发现异常高频访问者，异常路径统计能提示针对管理后台的扫描行为。这些 CSV 和告警日志、测试表一起，构成可审计的交付证据。”

---

## 4:30—5:00  局限与改进

【屏幕：PPT 最后一页“局限与改进”】

讲解词：
“最后是局限和改进。本次实训只做配置层面的检测，没有做真实的容器逃逸利用，也没有实时 IDS 和镜像漏洞扫描；扫描脚本基于 docker inspect 的静态配置审计，不能发现运行时的异常行为。证书是自签 CA，仅用于实训环境。如果继续做，下一步我们会接入 Trivy 做镜像漏洞扫描，用 auditd + Falco 做运行时行为检测，并把 TLS 换成内网 CA 签发的证书、加入证书轮换机制。我们的演示就到这里，谢谢。”

---

## 附：一键验收展示（可插入 4:00 前后）

【屏幕：`bash test.sh`，展示 PASS/FAIL 汇总；对应 PPT 第 10 页“13/0”】

“最后跑一遍 `test.sh` 一键验收，U1 到 U9 加上 U6b、U7a/b/c 共 13 条断言全部通过，结果 `PASS=13 FAIL=0`，证明三个防护点都真实生效。”
