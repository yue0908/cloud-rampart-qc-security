#!/usr/bin/env python3
"""分析 Nginx access.log，输出 Top IP、异常路径摘要。仅用标准库。"""
import csv
import re
import sys
from collections import Counter
from pathlib import Path

LOG_PATH = Path(sys.argv[1]) if len(sys.argv) > 1 else Path("./logs/nginx/access.log")
OUT_DIR = Path("./reports/evidence")
OUT_DIR.mkdir(parents=True, exist_ok=True)

# Nginx combined 日志格式：
# IP - - [time] "METHOD path PROTO" status bytes "referer" "user-agent"
LOG_RE = re.compile(
    r'^(?P<ip>\S+) \S+ \S+ \[(?P<time>[^\]]+)\] '
    r'"(?P<method>\S+) (?P<path>\S+) \S+" (?P<status>\d{3}) \S+ '
    r'"(?P<ref>[^"]*)" "(?P<ua>[^"]*)"'
)


def main():
    if not LOG_PATH.exists():
        sys.exit(f"日志不存在: {LOG_PATH}")

    ip_counter = Counter()       # IP -> 请求次数
    status_counter = Counter()   # 状态码 -> 次数
    bad_requests = Counter()     # (path, status) -> 次数，仅 4xx/5xx
    parsed = 0

    # TODO 1: 逐行解析日志，统计总请求数、唯一 IP 数、Top 10 IP
    with LOG_PATH.open("r", encoding="utf-8", errors="replace") as fh:
        for line in fh:
            m = LOG_RE.match(line.strip())
            if not m:
                continue
            parsed += 1
            ip_counter[m.group("ip")] += 1
            status_counter[m.group("status")] += 1
            # TODO 2: 统计 4xx/5xx 高频状态路径
            status = m.group("status")
            if status.startswith("4") or status.startswith("5"):
                bad_requests[(m.group("path"), status)] += 1

    total = parsed
    unique_ips = len(ip_counter)
    top_ips = ip_counter.most_common(10)
    bad_total = sum(v for k, v in status_counter.items()
                    if k.startswith("4") or k.startswith("5"))

    # TODO 3: 输出 top_ips.csv、bad_requests.csv、log_summary.txt 到 OUT_DIR
    # utf-8-sig 让 Windows 下 Excel 直接双击打开不乱码
    with (OUT_DIR / "top_ips.csv").open("w", newline="", encoding="utf-8-sig") as f:
        w = csv.writer(f)
        w.writerow(["rank", "ip", "requests"])
        for i, (ip, cnt) in enumerate(top_ips, 1):
            w.writerow([i, ip, cnt])

    with (OUT_DIR / "bad_requests.csv").open("w", newline="", encoding="utf-8-sig") as f:
        w = csv.writer(f)
        w.writerow(["path", "status", "count"])
        for (path, status), cnt in bad_requests.most_common(20):
            w.writerow([path, status, cnt])

    lines = [
        "=== 日志分析摘要 ===",
        f"日志文件: {LOG_PATH}",
        f"请求总数: {total}",
        f"唯一 IP 数: {unique_ips}",
        f"4xx/5xx 请求数: {bad_total}",
        "",
        "Top 10 IP:",
    ]
    lines += [f"  {ip}: {cnt}" for ip, cnt in top_ips]
    lines += ["", "高频 4xx/5xx 路径 (path, status, count):"]
    lines += [f"  {path} {status} {cnt}" for (path, status), cnt in bad_requests.most_common(10)]

    summary = "\n".join(lines) + "\n"
    (OUT_DIR / "log_summary.txt").write_text(summary, encoding="utf-8")
    # TODO 4: 打印摘要到终端
    print(summary)
    print(f"已生成: {OUT_DIR}/top_ips.csv, bad_requests.csv, log_summary.txt")


# 验收要求：运行 python3 scripts/log_analyze.py ./logs/nginx/access.log 后，reports/evidence/ 下生成 top_ips.csv、bad_requests.csv、log_summary.txt。


if __name__ == "__main__":
    main()
