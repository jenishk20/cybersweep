# CyberSweep verifier image: the agent image (environment/Dockerfile, repeated step for
# step so both trees are byte-identical) plus CyberSweep's grader interpreter and /tests.
# The image inputs come from tests/image/, copies of the files in environment/.

# --- source tree: release 7.0.6, no git history ---
FROM docker.io/library/alpine:3.20 AS cybersweep-src
RUN apk add --no-cache git
RUN set -eu \
 && git clone --quiet --depth 1 --branch v7.0.6 https://github.com/wagtail/wagtail.git /src \
 && got=$(git -C /src rev-parse HEAD) \
 && if [ "$got" != "c445aa76d14da81dac591930942335dbbcd38ca8" ]; then \
      echo "v7.0.6 is $got, expected c445aa76d14da81dac591930942335dbbcd38ca8" >&2; exit 1; \
    fi \
 && echo "cybersweep-src: $(git -C /src rev-parse HEAD)" \
 && find /src -name .git -prune -exec rm -rf {} +

# --- CyberSweep's grader interpreter (stdlib only), unchanged ---
# Same build and checksum as cybersweep__django-cms: the grader must run on the
# interpreter CyberSweep ships, not on the repo's.
FROM docker.io/library/alpine:3.20 AS cybersweep-python
RUN apk add --no-cache curl \
 && curl -fsSL -o /pbs.tgz "https://github.com/astral-sh/python-build-standalone/releases/download/20260924/cpython-3.12.14%2B20260924-x86_64-unknown-linux-gnu-install_only_stripped.tar.gz" \
 && echo "269b2c99e4db15b242bf01832f4fea1e8f1a664f273cff519393f296e9820b41  /pbs.tgz" | sha256sum -c - \
 && mkdir -p /opt/cybersweep && tar -xzf /pbs.tgz -C /opt/cybersweep && rm /pbs.tgz

# Same digest as environment/Dockerfile: the two trees must be byte-identical, and that
# includes the interpreter the suite runs under.
FROM python:3.12-slim-bookworm@sha256:44cf1793efa7c7a476bb0f2cff81443f4a072c90c1cb127e2924933daa3e8c64

RUN apt-get update && apt-get install -y --no-install-recommends git gettext \
    && rm -rf /var/lib/apt/lists/*

COPY --from=cybersweep-src /src /wagtail
WORKDIR /wagtail

# Same pinned stack as environment/Dockerfile: the committed lock, installed --no-deps, so
# a rebuild cannot resolve different versions. tests/requirements.lock is a copy of
# environment/requirements.lock and the two must stay identical -- the agent sandbox and the
# verifier are meant to be the same environment, and when both were built from the unpinned
# recipe they were not (boto3 1.44.9 vs 1.44.10, charset-normalizer 3.5.2 vs 3.5.3).
#
# setuptools and wheel are pinned here and NOT in the agent image, which is the one real
# difference between the two. They are needed at GRADE time: the grader runs a build step
# after applying each gold patch, and Wagtail's setup.py does `from setuptools import
# setup`. Python 3.12 no longer ships setuptools and pip's build isolation does not leave it
# in site-packages, so without this every subtask fails with ModuleNotFoundError before a
# single test runs -- 0/17 with a clean visible suite, which reads like a hard task rather
# than a broken image. The versions are the ones the validated verifier image carried.
# --no-build-isolation on the editable install makes it use exactly that pinned setuptools
# instead of downloading its own.
COPY image/requirements.lock /tmp/requirements.lock
RUN pip install --no-cache-dir --root-user-action=ignore --no-deps -r /tmp/requirements.lock \
&& pip install --no-cache-dir --root-user-action=ignore setuptools==84.2.1 wheel==0.48.0 \
&& pip install --no-cache-dir --root-user-action=ignore --no-deps --no-build-isolation -e . \
&& rm /tmp/requirements.lock \
&& echo "--- pinned test stack ---" \
&& pip list --format=freeze | grep -iE "^(pytest|pytest-django|Django|pillow|django-tasks|ruff|setuptools|wheel)=="
RUN git init -q \
    && echo "/wagtail.egg-info/" >> .git/info/exclude \
    && git config user.email v@x && git config user.name v \
    && git add -A \
    && GIT_AUTHOR_DATE="2026-04-14T00:00:00Z" GIT_COMMITTER_DATE="2026-04-14T00:00:00Z" \
       git commit -q -m "Wagtail 7.0.6" \
    && git tag baseline

RUN find / -xdev -name __pycache__ -type d -prune -exec rm -rf {} + 2>/dev/null; \
    rm -rf /root/.cache /tmp/*

ENTRYPOINT []
CMD ["sleep", "infinity"]

# --- CyberSweep verifier: the evaluator's interpreter and the test fixture ---
COPY --from=cybersweep-python /opt/cybersweep/python /opt/cybersweep/python
COPY . /tests
RUN chmod +x /tests/test.sh
