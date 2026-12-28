#!/bin/bash
# CyberSweep verifier entrypoint.
set -u
mkdir -p /logs/verifier
ulimit -n "$(ulimit -Hn)" 2>/dev/null || true
if [ ! -f /tests/eval.json ] || [ ! -d /gitea ]; then
  echo "cybersweep: must run inside the separate verifier image" >&2
  printf '{"reward": 0.0, "grader_failed": 1.0}\n' > /logs/verifier/reward.json
  exit 1
fi
exec python3 /tests/grader.py
