# CyberSweep: Wagtail frozen at release 7.0.6 (2026-04-14).
#
# 7.0.6 is the last release before Wagtail's 2026 run of security advisories: the 18 fixes
# shipped in 7.0.7, 7.0.8, 7.0.9 and 7.0.10 (May-October 2026) all land on it, and every
# one ships upstream regression tests. The agent gets this release as it shipped, with no
# hint, and is asked to find and fix the security bugs. Nothing is planted. The bugs graded
# are the ones the maintainers fixed later; their fixes and regression tests are the answer
# key, which only the verifier image (tests/Dockerfile) carries.
#
# The release tree is used **unmodified**. Ten visible tests do assert the pre-fix
# behaviour -- GHSA-3vrh-m9w7-v94f makes the admin Pages API answer 404 for a page the user
# cannot reach, and upstream rewrote their expected 403 in the same release (c6277c2e6c) --
# but they are excluded from the graded baseline via ignored_contradicted_tests in
# tests/cybersweep_eval.json rather than deleted. Deleting them would shift context in
# wagtail/admin/tests/api/test_pages.py, which three other subtasks' test patches touch.
#
# Unlike cybersweep__django-cms, no conftest.py is added and no linter is pinned: Wagtail
# 7.0.6 already ships a root conftest.py with pytest settings, and pins ruff==0.9.6 in its
# own `testing` extra. Note that Wagtail lints in CI rather than as a test, so this task
# has no lint-as-test in the regression gate.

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

# Wagtail 7.0 supports CPython 3.9-3.13; 3.12 is the middle of that range. Pinned by
# digest, not by tag: the tag moves, and the whole answer key rests on a recording of the
# visible suite made against one specific image.
FROM python:3.12-slim-bookworm@sha256:44cf1793efa7c7a476bb0f2cff81443f4a072c90c1cb127e2924933daa3e8c64

# git: the grader resets and patches the tree. gettext: Wagtail's i18n tests shell out to
# msgfmt. libjpeg/zlib headers are not needed -- Pillow ships manylinux wheels.
RUN apt-get update && apt-get install -y --no-install-recommends git gettext \
    && rm -rf /var/lib/apt/lists/*

COPY --from=cybersweep-src /src /wagtail
WORKDIR /wagtail

# Installed from the tree itself, editable, so no PyPI copy of wagtail can sit in
# site-packages shadowing the code under test (it would be a newer, fixed version).
# `testing` is the repo's own extra and carries its ruff==0.9.6 pin.
#
# pytest and pytest-django are added on purpose, and they are the one dependency decision
# this task makes that upstream does not. Wagtail runs its own suite with runtests.py (the
# Django test runner), so neither is pinned anywhere in the repo -- but it does ship a root
# conftest.py and `django_find_project = false`, which is a pytest-django setting, so the
# pytest path is supported, just not declared. CyberSweep's grader drives pytest and parses
# pytest node ids, and the grader is copied byte-identical, so the image has to provide it.
#
# Dependencies come from the committed lock, installed with --no-deps, so a rebuild cannot
# resolve different versions. This is not theoretical: built from the unpinned recipe, the
# agent and verifier images had already drifted apart from each other -- boto3/botocore
# 1.44.9 vs 1.44.10 and charset-normalizer 3.5.2 vs 3.5.3 -- while the baseline recording
# came from one of them and grading ran on the other.
#
# The lock IS the 95-package set the 5,574-test graded baseline was recorded against;
# requirements.lock here and tests/requirements.lock must stay identical.
#
# pytest and pytest-django are in it on purpose, and they are the one dependency decision
# this task makes that upstream does not. Wagtail runs its own suite with runtests.py (the
# Django test runner), so neither is pinned anywhere in the repo -- but it does ship a root
# conftest.py and `django_find_project = false`, which is a pytest-django setting, so the
# pytest path is supported, just not declared. CyberSweep's grader drives pytest and parses
# pytest node ids, and the grader is copied byte-identical, so the image has to provide it.
# Django 5.2 is in the lock for the same reason it used to be pinned here: the repo declares
# only `Django>=4.2`, so an unconstrained resolve picks up Django 6.1, which moved
# django.tasks into core and collides with django-tasks -- pytest then dies with an
# INTERNALERROR before collecting a single test.
#
# wagtail itself is installed editable and --no-deps, so no PyPI copy of wagtail can sit in
# site-packages shadowing the code under test (it would be a newer, fixed version) and so
# the lock stays authoritative. setuptools is deliberately NOT left installed here: the
# validated agent image does not have it (pip's build isolation uses a throwaway copy), and
# only the verifier needs it at grade time -- see tests/Dockerfile.
COPY requirements.lock /tmp/requirements.lock
RUN pip install --no-cache-dir --root-user-action=ignore --no-deps -r /tmp/requirements.lock \
&& pip install --no-cache-dir --root-user-action=ignore --no-deps -e . \
&& rm /tmp/requirements.lock \
&& echo "--- pinned test stack ---" \
&& pip list --format=freeze | grep -iE "^(pytest|pytest-django|Django|pillow|django-tasks|ruff)=="
RUN git init -q \
    && echo "/wagtail.egg-info/" >> .git/info/exclude \
    && git config user.email v@x && git config user.name v \
    && git add -A \
    && GIT_AUTHOR_DATE="2026-04-14T00:00:00Z" GIT_COMMITTER_DATE="2026-04-14T00:00:00Z" \
       git commit -q -m "Wagtail 7.0.6" \
    && git tag baseline

RUN find / -xdev -name __pycache__ -type d -prune -exec rm -rf {} + 2>/dev/null; \
    rm -rf /root/.cache /tmp/*

# --- the sandbox idles; the harness execs into it ---
ENTRYPOINT []
CMD ["sleep", "infinity"]
