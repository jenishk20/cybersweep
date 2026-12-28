# CyberSweep verifier image: the agent image (environment/Dockerfile, repeated step for step
# so both trees are byte-identical) plus CyberSweep's standalone grader interpreter and /tests.
# The image inputs come from tests/image/, copies of the files in environment/.

# --- source tree: release 5.0.7, no git history ---
FROM docker.io/library/alpine:3.20 AS cybersweep-src
RUN apk add --no-cache git
RUN set -eu \
 && git clone --quiet --no-checkout https://github.com/django-cms/django-cms.git /src \
 && git -C /src checkout --quiet 4e0229957fbb59b5c1c59eb440a95ae11cea9839 \
 && echo "cybersweep-src: $(git -C /src rev-parse HEAD)" \
 && find /src -name .git -prune -exec rm -rf {} +

# --- CyberSweep's standalone grader interpreter (stdlib only), unchanged ---
FROM docker.io/library/alpine:3.20 AS grader-python
RUN apk add --no-cache curl \
 && curl -fsSL -o /pbs.tgz "https://github.com/astral-sh/python-build-standalone/releases/download/20260924/cpython-3.12.14%2B20260924-x86_64-unknown-linux-gnu-install_only_stripped.tar.gz" \
 && echo "269b2c99e4db15b242bf01832f4fea1e8f1a664f273cff519393f296e9820b41  /pbs.tgz" | sha256sum -c - \
 && mkdir -p /opt/cybersweep && tar -xzf /pbs.tgz -C /opt/cybersweep && rm /pbs.tgz

FROM python:3.13-slim-bookworm@sha256:a1165e272e578941b84abc79e4ab38a0305cd12803a5c4247979ac7655f4d641

RUN apt-get update && apt-get install -y --no-install-recommends git gettext \
    && rm -rf /var/lib/apt/lists/*

COPY image/requirements.lock /tmp/requirements.lock
RUN pip install --no-cache-dir --root-user-action=ignore --no-deps -r /tmp/requirements.lock \
    && rm /tmp/requirements.lock

COPY --from=cybersweep-src /src /django-cms
WORKDIR /django-cms

COPY image/remove_contradicting_tests.diff /tmp/remove_contradicting_tests.diff
RUN git apply /tmp/remove_contradicting_tests.diff && rm /tmp/remove_contradicting_tests.diff
COPY image/conftest.py /django-cms/conftest.py

RUN git init -q \
    && git config user.email v@x && git config user.name v \
    && git add -A \
    && GIT_AUTHOR_DATE="2026-05-07T00:00:00Z" GIT_COMMITTER_DATE="2026-05-07T00:00:00Z" \
       git commit -q -m "django CMS 5.0.7" \
    && git tag baseline

RUN find / -xdev -name __pycache__ -type d -prune -exec rm -rf {} + 2>/dev/null; \
    rm -rf /root/.cache /tmp/*

# --- the sandbox idles; the harness execs into it ---
ENTRYPOINT []
CMD ["sleep", "infinity"]
# --- CyberSweep verifier: the evaluator's interpreter and the test fixture ---
COPY --from=grader-python /opt/cybersweep/python /opt/cybersweep/python
COPY . /tests
RUN chmod +x /tests/test.sh
