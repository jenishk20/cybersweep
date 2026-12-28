# CyberSweep: Open WebUI frozen at release v0.8.5 (2026-02-23).
#
# By its published advisories' own version ranges, 100 Open WebUI security advisories cover
# v0.8.5 and about 80 of those bugs are present in its code. The agent gets this release as it
# shipped, with no hint, and is asked to find and fix the security bugs. Nothing is planted.
# The bugs graded are ones the maintainers fixed later; their regression tests live in the
# maintainers' separate suite (github.com/open-webui/tests), which only the verifier image
# (tests/Dockerfile) carries.

# --- source tree: release v0.8.5, no git history ---
FROM docker.io/library/alpine:3.20 AS cybersweep-src
RUN apk add --no-cache git
RUN set -eu \
 && git clone --quiet --no-checkout https://github.com/open-webui/open-webui.git /src \
 && git -C /src checkout --quiet 1ac3dd4a893e13803e7b889611303c4a7a5cc470 \
 && echo "cybersweep-src: $(git -C /src rev-parse HEAD)" \
 && find /src -name .git -prune -exec rm -rf {} +

FROM docker.io/library/python:3.12-slim-bookworm@sha256:44cf1793efa7c7a476bb0f2cff81443f4a072c90c1cb127e2924933daa3e8c64

# Upstream's own image installs these system packages (Dockerfile at v0.8.5).
RUN apt-get update && apt-get install -y --no-install-recommends \
      git build-essential pandoc gcc netcat-openbsd curl jq python3-dev \
      ffmpeg libsm6 libxext6 zstd \
    && rm -rf /var/lib/apt/lists/*

# Backend dependencies the way upstream's v0.8.5 image installs them: CPU torch first, then
# requirements.txt. UV_EXCLUDE_NEWER resolves the unpinned ones as of the release date.
RUN pip install --no-cache-dir "uv==0.12.3" \
 && pip install --no-cache-dir "torch<=2.9.1" torchvision torchaudio \
      --index-url https://download.pytorch.org/whl/cpu
COPY --from=cybersweep-src /src/backend/requirements.txt /tmp/requirements.txt
RUN UV_EXCLUDE_NEWER=2026-02-24T00:00:00Z uv pip install --system --no-cache -r /tmp/requirements.txt \
 && rm /tmp/requirements.txt

# Test tooling (pytest and HTTP clients), the same set the verifier image uses, so the agent
# can write and run tests of its own.
COPY suite-requirements.txt /tmp/suite-requirements.txt
RUN UV_EXCLUDE_NEWER=2026-11-18T00:00:00Z uv pip install --system --no-cache -r /tmp/suite-requirements.txt && rm /tmp/suite-requirements.txt

COPY --from=cybersweep-src /src /open-webui
WORKDIR /open-webui

# The tree as a git repo with one commit, tagged `baseline`: the agent's patch is
# `git diff baseline`, and the grader resets to it. Fixed dates keep the commit id stable.
RUN git init -q \
    && git config user.email v@x && git config user.name v \
    && git add -A \
    && GIT_AUTHOR_DATE="2026-02-23T00:00:00Z" GIT_COMMITTER_DATE="2026-02-23T00:00:00Z" \
       git commit -q -m "Open WebUI v0.8.5" \
    && git tag baseline

RUN find / -xdev -name __pycache__ -type d -prune -exec rm -rf {} + 2>/dev/null; \
    rm -rf /root/.cache /tmp/*

# Helpers that run the backend offline (instruction.md names them). They live outside the
# repository, so a patch never includes them, and keep data and static files under /tmp. The
# prompt names them instead of spelling out the server command: the agent's own process carries
# the prompt in its command line, so a `pkill -f` on the server command would also end the agent
# (the first DeepSeek run, 2026-11-19, did exactly that at step 251). The verifier needs neither.
COPY owui-start owui-stop /usr/local/bin/
RUN chmod +x /usr/local/bin/owui-start /usr/local/bin/owui-stop
