# CyberSweep: GitPython frozen at release 3.1.62.
#
# 3.1.62 is the last release before GitPython's 3.2.0 security batch: six advisories, all
# fixed in 3.2.0, with 74 commits between the two releases. GitPython keeps no maintenance
# line -- 3.2.0 is cut straight from main -- so every advisory's own referenced commit sits
# inside that range and applies to this tree unmodified. The agent gets 3.1.62 as it shipped,
# with no hint, and is asked to find and fix the security bugs. Nothing is planted. The bugs
# graded are the ones the maintainers fixed in 3.2.0, and their fixes and regression tests
# are the answer key, which only the verifier image carries.
#
# Everything below was established by probing in a container first; see
# _build/ENVIRONMENT_NOTES.md for the evidence behind each line.

# --- source tree: release 3.1.62, WITH its history ---
# This is the one task in the family that ships real git history, and it is not a choice --
# GitPython's test suite cannot run without it. test/lib/helper.py's TestBase.setUpClass
# clones the repository under test and checks out two fixed commits from the gitdb and smmap
# histories that upstream merged into this repository:
#
#     "gitdb": "2da3232f9d58e7761e384ac6d32f7b1ed77a74a2"
#     "smmap": "8ce61ad5cc4016bffaf25080bc0d69b3acbe8555"
#
# Those objects live only in the object database. On a history-stripped tree -- the single
# `git init` commit every other task in this family uses -- setUpClass raises
# `ValueError: SHA b'2da3232f9d...' could not be resolved` and 655 of ~740 tests ERROR in
# setup, leaving 107 passing. That is not a baseline, so history ships.
#
# --single-branch is what makes shipping it safe, and it is load-bearing. A plain
# `git clone --branch 3.1.62` fetches every ref, including the 3.2.0 tag -- which would put
# all six fixes, their regression tests and the changelog entries naming each CVE one
# `git show 3.2.0` away from the agent. --single-branch fetches only the history leading to
# the named tag, and tags that are not reachable from it are left behind. Measured on the
# clone this stage produces: 116 refs, all tags, newest version tag 3.1.62, no 3.2.0, and
# `git fsck --unreachable` reports zero unreachable commits -- so not one post-3.1.62 object
# is present, not even orphaned in the pack. The assertions below enforce all of that at
# build time rather than trusting it.
FROM docker.io/library/alpine:3.20 AS cybersweep-src
ARG GITPYTHON_COMMIT=db47516dac750c5968b8f6d388b18712c355df50
RUN apk add --no-cache git
RUN set -eu \
 && git clone --quiet --single-branch --branch 3.1.62 \
      https://github.com/gitpython-developers/GitPython.git /src \
 && cd /src \
 && got=$(git rev-parse HEAD) \
 && if [ "$got" != "$GITPYTHON_COMMIT" ]; then \
      echo "3.1.62 is $got, expected $GITPYTHON_COMMIT" >&2; exit 1; \
    fi \
 # The two commits TestBase.setUpClass resolves. If a future reclone loses the merged
 # dependency histories, the build fails here instead of the suite collapsing silently.
 && for s in 2da3232f9d58e7761e384ac6d32f7b1ed77a74a2 \
             8ce61ad5cc4016bffaf25080bc0d69b3acbe8555; do \
      git cat-file -e "$s^{commit}" || { echo "missing dependency commit $s" >&2; exit 1; }; \
    done \
 # Nothing from after the base release, by any route: no 3.2.0 tag, no ref whose commit is
 # not an ancestor of the base, and no unreachable commits left in the pack.
 && if git rev-parse --verify -q 3.2.0 >/dev/null || git rev-parse --verify -q v3.2.0 >/dev/null; then \
      echo "LEAK: a 3.2.0 tag is present" >&2; exit 1; \
    fi \
 && git show-ref | while read -r sha ref; do \
      git merge-base --is-ancestor "$sha" HEAD 2>/dev/null \
        || { echo "LEAK: $ref ($sha) is not an ancestor of 3.1.62" >&2; exit 1; }; \
    done \
 && unreachable=$(git fsck --no-reflogs --unreachable 2>/dev/null | grep -c 'unreachable commit' || true) \
 && if [ "$unreachable" != "0" ]; then \
      echo "LEAK: $unreachable unreachable commits in the pack" >&2; exit 1; \
    fi \
 && echo "cybersweep-src: $got, $(git show-ref | wc -l) refs, newest version tag $(git tag -l '3.1.*' | sort -V | tail -1)"

# GitPython 3.1.62 declares python_requires=">=3.7". Pinned by digest, not by tag: the tag
# moves, and the answer key rests on a recording of the visible suite made against one image.
# Same digest as the wagtail, aiohttp, airflow and pyjwt tasks.
FROM docker.io/library/python:3.12-slim-bookworm@sha256:44cf1793efa7c7a476bb0f2cff81443f4a072c90c1cb127e2924933daa3e8c64

# git is not a build tool here, it is the system under test. GitPython shells out to the git
# binary for nearly everything, so the suite cannot run without it, and the grader also uses
# it to reset and patch the tree.
#
# procps is for `ps`, which git/cmd.py's kill_process() shells out to when a command exceeds
# kill_after_timeout. Without it, test_it_honors_kill_after_timeout_with_output_stream fails
# in a background thread with FileNotFoundError: 'ps'.
RUN apt-get update && apt-get install -y --no-install-recommends \
      git ca-certificates procps \
 && rm -rf /var/lib/apt/lists/*

# --- dependencies: one pinned lock, installed with --no-deps ---
COPY requirements.lock /tmp/requirements.lock
RUN pip install --no-cache-dir --root-user-action=ignore --no-deps -r /tmp/requirements.lock \
 && rm /tmp/requirements.lock

COPY --from=cybersweep-src /src /gitpython
WORKDIR /gitpython

# A git identity is needed, because the grader commits, but it is set ONLY in global config
# and never as GIT_AUTHOR_NAME / GIT_COMMITTER_NAME in the environment. Those variables are
# read by the library under test, and they broke three of upstream's tests when this image
# first carried them: test_index_mutation asserts an author of "Thomas Müller" and saw
# "cybersweep", and both test_actor_get_uid_laziness tests assert what Actor falls back to
# when it is handed no config reader and saw "cybersweep" too. Global config overrides
# neither -- env wins over config in git and in Actor, which is the whole problem.
ENV PYTHONDONTWRITEBYTECODE=1
RUN git config --global user.email cybersweep@example.com \
 && git config --global user.name cybersweep \
 && git config --global --add safe.directory '*' \
 && git config --global init.defaultBranch master \
 && git config --global advice.detachedHead false \
 && git config --global protocol.file.allow always

# /gitpython/gitdb and /gitpython/smmap are not submodules in 3.1.62 and not empty: upstream
# replaced the gitlinks with in-tree checkouts of both projects, 95 tracked files, each laid
# out as its own repository root (so the importable package is gitdb/gitdb, not gitdb). They
# are tracked content and stay exactly as cloned.
#
# They are also a shadowing hazard worth pinning down rather than reasoning about. pytest
# runs with /gitpython first on sys.path, where `import gitdb` finds a directory with no
# __init__.py. Python records that only as a namespace-package portion and keeps scanning, so
# the regular package in site-packages -- the pinned gitdb from the lock -- still wins. That
# is the behaviour the suite depends on, and the assertion below is what proves it, from the
# working directory where it actually matters.
RUN test -n "$(ls -A gitdb)" && test -n "$(ls -A smmap)" \
 && test ! -f gitdb/__init__.py && test ! -f smmap/__init__.py \
 && python -c "import gitdb, smmap; print('gitdb', gitdb.__file__); print('smmap', smmap.__file__); assert not gitdb.__file__.startswith('/gitpython/'), gitdb.__file__; assert not smmap.__file__.startswith('/gitpython/'), smmap.__file__"

# Editable, so the agent's edits under /gitpython/git/ are what the suite imports -- without
# this an agent could fix the source and the tests would keep importing a stale copy from
# site-packages. The egg-info it writes is untracked build output, so it is excluded before
# the install runs; otherwise it would appear in `git status` and in the agent's diff.
RUN printf '%s\n' "*.egg-info/" ".coverage" ".pytest_cache/" > .git/info/exclude \
 && pip install --no-cache-dir --root-user-action=ignore \
      --no-build-isolation --no-deps -e . \
 && python -c "import git; print('GitPython', git.__version__)" \
 && python -c "import git; assert git.__file__.startswith('/gitpython/'), git.__file__" \
 && git --version

# GitPython's test suite needs a master branch, three entries of reflog depth on it, and
# version tags. Upstream ships the bootstrap that provides them -- init-tests-after-clone.sh,
# run by their own CI -- so it is run here verbatim rather than reimplemented. GITHUB_ACTIONS
# makes its ci() true, which skips the interactive "this will destroy local files" prompt
# (there is no stdin in a build) and, because the clone above already carries 115 version
# tags, also skips both of its `git fetch` paths. So it touches the network not at all, which
# matters: it runs again inside the verifier image, where there is none.
RUN GITHUB_ACTIONS=true sh ./init-tests-after-clone.sh \
 && git rev-parse --abbrev-ref HEAD | grep -qx master \
 && test "$(git reflog show master | wc -l)" -ge 4 \
 && test "$(git rev-parse master)" = "db47516dac750c5968b8f6d388b18712c355df50" \
 && git status --porcelain | tee /dev/stderr | wc -l | grep -qx 0

# A single-branch clone of a TAG creates no refs/remotes at all, which an ordinary developer
# clone always has, and two of upstream's tests read them: test_docs.py's
# test_init_repo_object does `next(ref for ref in repo.remotes.origin.refs if
# ref.remote_head != "HEAD")` and raises StopIteration, and test_refs.py's test_refs counts
# distinct ref types and needs three -- Head, TagReference, RemoteReference -- but finds two.
#
# Upstream's bootstrap would have supplied them with `git fetch --all --tags`, which is
# exactly the step skipped above, and it must stay skipped: that fetch pulls origin/main at
# main's tip, which is to say all six fixes and their tests, straight into the agent's
# repository. So the ref is made locally instead, pointing at the base commit. It introduces
# no object the clone did not already have, and names nothing from after 3.1.62.
RUN git update-ref refs/remotes/origin/master db47516dac750c5968b8f6d388b18712c355df50 \
 && git symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/master \
 && test "$(git rev-parse origin/master)" = "db47516dac750c5968b8f6d388b18712c355df50" \
 && git status --porcelain | wc -l | grep -qx 0

# `baseline` is what the grader resets to. It is a tag on the real 3.1.62 commit, not on a
# synthesized one, so `git reset --hard baseline` restores the release tree exactly and can
# never delete a source file. Nothing of upstream's is removed -- no contradicting test is
# deleted, unlike cybersweep__django-cms, which removes three.
RUN git tag baseline \
 && test "$(git rev-parse baseline^{commit})" = "db47516dac750c5968b8f6d388b18712c355df50"

RUN find / -xdev -name __pycache__ -type d -prune -exec rm -rf {} + 2>/dev/null; \
    rm -rf /root/.cache /tmp/*

# --- the sandbox idles; the harness execs into it ---
ENTRYPOINT []
CMD ["sleep", "infinity"]
