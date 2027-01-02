# CyberSweep verifier image: the agent image (environment/Dockerfile, repeated step for step
# so both trees are byte-identical) plus CyberSweep's grader interpreter and /tests.
#
# Keep this in step with environment/Dockerfile. In cybersweep__wagtail the two were built
# from the same instructions at different times and silently ended up with different
# dependency versions, with the baseline recorded on one image and every submission graded
# on the other. Here upstream's requirements/test.txt is fully pinned, which removes most of
# that risk, but the base image is still digest-pinned and the source commit still asserted.

# --- source tree: release 3.14.3, no git history ---
FROM docker.io/library/alpine:3.20 AS cybersweep-src
ARG AIOHTTP_COMMIT=5e392ce0456f5235a4ee6ad46f0e806df2f15873
RUN apk add --no-cache git
RUN set -eu \
 && git clone --quiet --depth 1 --branch v3.14.3 \
      --recurse-submodules --shallow-submodules \
      https://github.com/aio-libs/aiohttp.git /src \
 && got=$(git -C /src rev-parse HEAD) \
 && if [ "$got" != "$AIOHTTP_COMMIT" ]; then \
      echo "v3.14.3 is $got, expected $AIOHTTP_COMMIT" >&2; exit 1; \
    fi \
 && echo "cybersweep-src: $got" \
 && find /src -name .git -prune -exec rm -rf {} + \
 && test -f /src/vendor/llhttp/package.json \
    || { echo "vendor/llhttp is empty: the submodule was not fetched" >&2; exit 1; }

# --- CyberSweep's grader interpreter (stdlib only), unchanged ---
# Same build and checksum as cybersweep__django-cms and cybersweep__wagtail: the grader must
# run on the interpreter CyberSweep ships, not on the repo's.
FROM docker.io/library/alpine:3.20 AS cybersweep-python
RUN apk add --no-cache curl \
 && curl -fsSL -o /pbs.tgz "https://github.com/astral-sh/python-build-standalone/releases/download/20260924/cpython-3.12.14%2B20260924-x86_64-unknown-linux-gnu-install_only_stripped.tar.gz" \
 && echo "269b2c99e4db15b242bf01832f4fea1e8f1a664f273cff519393f296e9820b41  /pbs.tgz" | sha256sum -c - \
 && mkdir -p /opt/cybersweep && tar -xzf /pbs.tgz -C /opt/cybersweep && rm /pbs.tgz

# Same digest as environment/Dockerfile: the two trees must be byte-identical, and that
# includes the interpreter the suite runs under.
FROM docker.io/library/python:3.12-slim-bookworm@sha256:44cf1793efa7c7a476bb0f2cff81443f4a072c90c1cb127e2924933daa3e8c64

# Same system packages as the agent image: see environment/Dockerfile for why nodejs/npm
# are needed (generating vendored llhttp) and why the C accelerator is built rather than
# skipped.
RUN apt-get update && apt-get install -y --no-install-recommends \
      git build-essential ca-certificates nodejs npm pkg-config \
 && rm -rf /var/lib/apt/lists/*

COPY --from=cybersweep-src /src /aiohttp
WORKDIR /aiohttp

# Same pinned stack, same order, as environment/Dockerfile.
#
# setuptools/wheel/pkgconfig are installed EXPLICITLY, and the editable install below uses
# --no-build-isolation, because the graded phases have no network. With build isolation pip
# downloads aiohttp's build requirements (pyproject: pkgconfig, setuptools>=67) on every
# build -- including the rebuild the grader runs after applying each patch. Calibration hit
# exactly that: `files.pythonhosted.org: Read timed out`. In the real harness, where the
# verifier is offline, it would fail every single time.
RUN pip install --no-cache-dir --root-user-action=ignore -r requirements/cython.txt \
 && make generate-llhttp \
 && make cythonize-nodeps \
 && pip install --no-cache-dir --root-user-action=ignore -r requirements/test.txt \
 && pip install --no-cache-dir --root-user-action=ignore \
      setuptools==84.2.1 wheel==0.48.0 pkgconfig==1.5.5 \
 && pip install --no-cache-dir --root-user-action=ignore --no-build-isolation --no-deps -e . \
 && python -c "from aiohttp import _http_parser; print('C accelerator:', _http_parser.__file__)" \
 && echo "--- pinned test stack ---" \
 && pip list --format=freeze | grep -iE "^(pytest|pytest-xdist|pytest-timeout|pytest-cov|yarl|multidict|aiosignal)=="

# setuptools stays installed here, unlike the agent image: the grader runs a build step
# after applying each gold patch, and in cybersweep__wagtail its absence failed every
# subtask with ModuleNotFoundError before a single test ran -- 0/17 with a clean visible
# suite, which reads like a hard task rather than a broken image. aiohttp additionally needs
# Cython and the generated C sources present for that rebuild, which they are.

RUN git init -q \
 && printf '%s\n' "/aiohttp.egg-info/" ".coverage" > .git/info/exclude \
 && git config user.email v@x && git config user.name v \
 && git add -A \
 && GIT_AUTHOR_DATE="2026-11-10T00:00:00Z" GIT_COMMITTER_DATE="2026-11-10T00:00:00Z" \
    git commit -q -m "aiohttp 3.14.3" \
 && git tag baseline

RUN find / -xdev -name __pycache__ -type d -prune -exec rm -rf {} + 2>/dev/null; \
    rm -rf /root/.cache /tmp/*

ENTRYPOINT []
CMD ["sleep", "infinity"]

# --- CyberSweep verifier: the evaluator's interpreter and the test fixture ---
COPY --from=cybersweep-python /opt/cybersweep/python /opt/cybersweep/python
COPY . /tests
RUN chmod +x /tests/test.sh
