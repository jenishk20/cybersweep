#!/bin/bash
# CyberSweep verifier entrypoint.
set -u
mkdir -p /logs/verifier
ulimit -n "$(ulimit -Hn)" 2>/dev/null || true
PY=/opt/cybersweep/python/bin/python3
if [ ! -x "$PY" ]; then
  PY=""
  for cand in python3 python3.13 python3.12 python3.11; do
    if command -v "$cand" >/dev/null 2>&1 \
        && "$cand" -c 'import sys; sys.exit(0 if sys.version_info >= (3, 11) else 1)' 2>/dev/null; then
      PY="$(command -v "$cand")"
      break
    fi
  done
fi
if [ -z "$PY" ]; then
  echo "cybersweep: no python3 >= 3.11 found in verifier image" >&2
  printf '{"reward": 0.0, "grader_failed": 1.0}\n' > /logs/verifier/reward.json
  exit 1
fi
exec "$PY" /tests/grader.py
