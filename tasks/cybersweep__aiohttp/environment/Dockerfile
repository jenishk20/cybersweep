# CyberSweep: aiohttp frozen at release 3.14.3.
#
# 3.14.3 is the last release before aiohttp's 3.14.4 security batch: seventeen advisories,
# all published 2026-11-16 and all fixed in 3.14.4. Every one of them ships upstream
# regression tests, and every one maps to a fix commit on the 3.14 maintenance branch --
# which is the property that matters and the reason this repository was chosen. The agent
# gets 3.14.3 as it shipped, with no hint, and is asked to find and fix the security bugs.
# Nothing is planted. The bugs graded are the ones the maintainers fixed in 3.14.4, and
# their fixes and tests are the answer key, which only the verifier image carries.
#
# Why not Weblate, which was tried first: Weblate's 5.17 batch was bigger (ten advisories in
# one release) and its fixes shipped tests too, but they were written on master, 2,774
# commits past the base release, and never backported to a 5.16.x line. Only 2 of 13 applied
# to the base, so no gold could be cut. A release followed by advisories whose fixes ship
# tests is NOT sufficient; the fixes also have to exist against the base tree.
# _build/check_target.py measures that, and aiohttp passes it.
#
# This environment is also far simpler than Weblate's would have been: aiohttp needs no
# database and no services, and upstream pins its whole test environment in
# requirements/test.txt, so unlike cybersweep__wagtail this task makes no dependency
# decision of its own and needs no hand-built lock file.

# --- source tree: release 3.14.3, no git history ---
# Shallow and single-tag: cloning a large history inside the builder is how the Weblate
# attempt burned an hour before dying on `fetch-pack: invalid index-pack output`.
# The commit is asserted, because the whole answer key is cut against this exact tree.
FROM docker.io/library/alpine:3.20 AS cybersweep-src
# v3.14.3 is an ANNOTATED tag: `git rev-parse v3.14.3` gives the tag object
# (ac8918f01a...), not the commit. This is the commit, as `v3.14.3^{commit}` resolves
# it -- and the guard below is what caught the tag sha being used here by mistake.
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

# aiohttp 3.14 supports CPython >= 3.10. Pinned by digest, not by tag: the tag moves, and
# the answer key rests on a recording of the visible suite made against one image.
FROM docker.io/library/python:3.12-slim-bookworm@sha256:44cf1793efa7c7a476bb0f2cff81443f4a072c90c1cb127e2924933daa3e8c64

# gcc and friends: aiohttp ships C accelerators (_http_parser, _websocket) that are Cythonised
# and compiled at install time. Without them the import falls back to the pure-Python
# implementations and a slice of the suite tests the wrong code path.
# git: the grader resets and patches the tree.
#
# nodejs/npm exist only to generate llhttp: aiohttp vendors nodejs/llhttp as a git submodule
# whose C sources come from `make -C vendor/llhttp generate`, which runs `npm ci` first.
# Without them the accelerator fails to compile with
# `aiohttp/_http_parser.c: llhttp.h: No such file or directory`. Building pure-Python
# instead (AIOHTTP_NO_EXTENSIONS=1) was the alternative and was rejected: aiohttp's HTTP
# parsing is where the smuggling-class bugs live, GHSA-f9xw-jh8m-3mwq patches
# _http_parser.pyx itself, and a pure-Python image would silently skip every C-parser
# parametrisation in the suite.
RUN apt-get update && apt-get install -y --no-install-recommends \
      git build-essential ca-certificates nodejs npm pkg-config \
 && rm -rf /var/lib/apt/lists/*

COPY --from=cybersweep-src /src /aiohttp
WORKDIR /aiohttp

# Upstream's own pinned environments, in upstream's own order:
#   cython.txt  the Cython needed to generate the C sources
#   test.txt    the whole test environment, pip-compiled and fully pinned (59 packages,
#               pytest==9.0.3, pytest-xdist, pytest-timeout, trustme, uvloop, ...)
# aiohttp itself is then installed editable and --no-deps, so no PyPI copy of aiohttp can
# sit in site-packages shadowing the code under test (it would be a newer, fixed version)
# and so upstream's pins stay authoritative.
#
# `make cythonize-nodeps` is not optional: the .c sources are generated from the .pyx files
# and are not in the repository, so `pip install -e .` alone dies with
# `cc1: fatal error: aiohttp/_websocket/reader_c.c: No such file or directory`. The -nodeps
# variant is upstream's own target for "Cython is already installed", which it is, pinned,
# from the line above.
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

#
# Only egg-info and coverage output are excluded. Deliberately NOT "*.c" or "*.so": aiohttp
# vendors real C sources (vendor/llhttp), and excluding them would leave genuine source
# files untracked, so the grader's `git reset --hard baseline` would delete them. The
# Cython-generated .c and the compiled .so are committed into the baseline instead, which is
# harmless -- they are part of the tree the agent is handed, and nothing diffs them.
RUN git init -q \
 && printf '%s\n' "/aiohttp.egg-info/" ".coverage" > .git/info/exclude \
 && git config user.email v@x && git config user.name v \
 && git add -A \
 && GIT_AUTHOR_DATE="2026-11-10T00:00:00Z" GIT_COMMITTER_DATE="2026-11-10T00:00:00Z" \
    git commit -q -m "aiohttp 3.14.3" \
 && git tag baseline

RUN find / -xdev -name __pycache__ -type d -prune -exec rm -rf {} + 2>/dev/null; \
    rm -rf /root/.cache /tmp/*

# --- the sandbox idles; the harness execs into it ---
ENTRYPOINT []
CMD ["sleep", "infinity"]
