#!/usr/bin/env python3
"""智能制造质检 API — 模拟返回质检结果。"""
import os, random, time
from flask import Flask, jsonify, request

app = Flask(__name__)

@app.route("/health")
def health():
    return jsonify({"status": "ok", "service": "quality-api"})

@app.route("/api/quality", methods=["POST"])
def quality():
    time.sleep(random.uniform(0.01, 0.08))
    payload = request.get_json(silent=True) or {}
    result = "pass" if random.random() > 0.10 else "review"
    return jsonify({
        "image_id": payload.get("image_id", "unknown"),
        "result": result,
        "confidence": round(random.uniform(0.80, 0.99), 4),
        "model_version": "yolo-qc-v1.2",
    })

if __name__ == "__main__":
    app.run(host="0.0.0.0", port=int(os.environ.get("PORT", "5000")))
    