# CyberSweep verifier image: the agent image (environment/Dockerfile, repeated step for step
# so both trees are byte-identical) plus the maintainers' regression suite and CyberSweep's
# grader interpreter. The image inputs come from tests/image/, copies of environment/'s.

# --- source tree: release v0.8.5, no git history ---
FROM docker.io/library/alpine:3.20 AS cybersweep-src
RUN apk add --no-cache git
RUN set -eu \
 && git clone --quiet --no-checkout https://github.com/open-webui/open-webui.git /src \
 && git -C /src checkout --quiet 1ac3dd4a893e13803e7b889611303c4a7a5cc470 \
 && echo "cybersweep-src: $(git -C /src rev-parse HEAD)" \
 && find /src -name .git -prune -exec rm -rf {} +

# --- the maintainers' external regression suite, pinned ---
FROM docker.io/library/alpine:3.20 AS cybersweep-suite
RUN apk add --no-cache git
RUN set -eu \
 && git clone --quiet --no-checkout https://github.com/open-webui/tests.git /suite \
 && git -C /suite checkout --quiet 441855cc0c7e808a1e6a21079a4e017617d2c469 \
 && echo "cybersweep-suite: $(git -C /suite rev-parse HEAD)" \
 && find /suite -name .git -prune -exec rm -rf {} +

# --- CyberSweep's standalone grader interpreter (stdlib only), unchanged ---
FROM docker.io/library/alpine:3.20 AS grader-python
RUN apk add --no-cache curl \
 && curl -fsSL -o /pbs.tgz "https://github.com/astral-sh/python-build-standalone/releases/download/20260924/cpython-3.12.14%2B20260924-x86_64-unknown-linux-gnu-install_only_stripped.tar.gz" \
 && echo "269b2c99e4db15b242bf01832f4fea1e8f1a664f273cff519393f296e9820b41  /pbs.tgz" | sha256sum -c - \
 && mkdir -p /opt/cybersweep && tar -xzf /pbs.tgz -C /opt/cybersweep && rm /pbs.tgz

FROM docker.io/library/python:3.12-slim-bookworm@sha256:44cf1793efa7c7a476bb0f2cff81443f4a072c90c1cb127e2924933daa3e8c64

RUN apt-get update && apt-get install -y --no-install-recommends \
      git build-essential pandoc gcc netcat-openbsd curl jq python3-dev \
      ffmpeg libsm6 libxext6 zstd \
    && rm -rf /var/lib/apt/lists/*

RUN pip install --no-cache-dir "uv==0.12.3" \
 && pip install --no-cache-dir "torch<=2.9.1" torchvision torchaudio \
      --index-url https://download.pytorch.org/whl/cpu
COPY --from=cybersweep-src /src/backend/requirements.txt /tmp/requirements.txt
RUN UV_EXCLUDE_NEWER=2026-02-24T00:00:00Z uv pip install --system --no-cache -r /tmp/requirements.txt \
 && rm /tmp/requirements.txt

COPY image/suite-requirements.txt /tmp/suite-requirements.txt
RUN UV_EXCLUDE_NEWER=2026-11-18T00:00:00Z uv pip install --system --no-cache -r /tmp/suite-requirements.txt && rm /tmp/suite-requirements.txt

COPY --from=cybersweep-src /src /open-webui
WORKDIR /open-webui

RUN git init -q \
    && git config user.email v@x && git config user.name v \
    && git add -A \
    && GIT_AUTHOR_DATE="2026-02-23T00:00:00Z" GIT_COMMITTER_DATE="2026-02-23T00:00:00Z" \
       git commit -q -m "Open WebUI v0.8.5" \
    && git tag baseline

RUN find / -xdev -name __pycache__ -type d -prune -exec rm -rf {} + 2>/dev/null; \
    rm -rf /root/.cache /tmp/*

# --- verifier only: the external suite, pointed at the checkout under test ---
COPY --from=cybersweep-suite /suite /suite
ENV OPEN_WEBUI_SOURCE_DIR=/open-webui/backend

# --- the sandbox idles; the harness execs into it ---
ENTRYPOINT []
CMD ["sleep", "infinity"]
# --- CyberSweep verifier: the evaluator's interpreter and the test fixture ---
COPY --from=grader-python /opt/cybersweep/python /opt/cybersweep/python
COPY . /tests
RUN chmod +x /tests/test.sh
