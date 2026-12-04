#!/usr/bin/env bash
# Antigravity CLI 官方 statusline 桥接脚本
# 用法：在 Antigravity CLI 中执行：
#   /statusline /path/to/scripts/antigravity_statusline_bridge.sh
set -euo pipefail

STATUS_FILE="${HOME}/Library/Application Support/AIBalance/antigravity_status.json"
mkdir -p "$(dirname "${STATUS_FILE}")"

PAYLOAD="$(cat)"
printf '%s' "${PAYLOAD}" > "${STATUS_FILE}.tmp" && mv "${STATUS_FILE}.tmp" "${STATUS_FILE}"

# 在 CLI 底部状态栏同时输出简短配额状态
python3 - "${PAYLOAD}" <<'PY' 2>/dev/null || true
import json, sys
try:
    d = json.loads(sys.argv[1])
    q = d.get("quotas") or d.get("quota") or {}
    parts = []
    if isinstance(q, dict):
        for k, v in q.items():
            if isinstance(v, dict) and "remaining_fraction" in v:
                name = v.get("display_name") or k
                pct = round(float(v["remaining_fraction"]) * 100)
                parts.append(f"{name}:{pct}%")
    if parts:
        print(" | ".join(parts[:3]))
except Exception:
    pass
PY
