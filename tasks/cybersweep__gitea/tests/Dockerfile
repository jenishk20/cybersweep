# CyberSweep verifier image: the agent image (environment/Dockerfile, repeated step for step so
# both trees are byte-identical), plus this directory (the grader and the hidden tests).

# --- source tree: release v28.0.0, no git history ---
FROM docker.io/library/alpine:3.20 AS cybersweep-src
RUN apk add --no-cache git
RUN set -eu \
 && git init -q /src \
 && git -C /src fetch --quiet --depth 1 https://github.com/go-gitea/gitea.git 15b8a5805adf57c5189602008d38cccfd3c795e0 \
 && git -C /src checkout --quiet FETCH_HEAD \
 && echo "cybersweep-src: $(git -C /src rev-parse HEAD)" \
 && rm -rf /src/.git

# The Go release go.mod names (toolchain go1.27.1), so nothing is downloaded at run time. Debian
# trixie, not bookworm: Gitea v28 needs git >= 2.42 (sha256 repos, merge-tree --stdin), and
# bookworm's git 2.39 fails 8 of its unit tests.
FROM docker.io/library/golang:1.27.1-trixie

# The tools Gitea's tests call (git, git-lfs, gpg, ssh) and python3 for scripting.
RUN apt-get update && apt-get install -y --no-install-recommends \
      git git-lfs gnupg openssh-client python3 procps \
    && rm -rf /var/lib/apt/lists/*

# Gitea refuses to run as root, and its test setup clears the override, so its tests run as an
# ordinary user, as they do in the maintainers' CI. Root can still use git on that user's tree.
RUN useradd -m -u 1000 tester && git config --system --add safe.directory '*'

ENV GOTOOLCHAIN=local GOCACHE=/opt/gocache CGO_ENABLED=0 GITEA_TEST_DATABASE=sqlite

COPY --from=cybersweep-src /src /gitea
WORKDIR /gitea

# The tree as a git repo with one commit, tagged `baseline`: the agent's patch is
# `git diff baseline`. `-f` keeps the two files upstream tracks despite .gitignore. Fixed dates
# keep the commit id stable.
RUN git init -q \
    && git config user.email v@x && git config user.name v \
    && git add -A -f \
    && GIT_AUTHOR_DATE="2026-09-29T20:01:48Z" GIT_COMMITTER_DATE="2026-09-29T20:01:48Z" \
       git commit -q -m "Gitea v28.0.0" \
    && git tag baseline

# Modules and build caches, filled so builds and tests start warm and need no network: the
# server binary (the tests' git hooks call it) and every test package compiled. Then opened to
# every user, since the tests run as `tester` and the agent as root.
RUN go mod download \
 && go build -o gitea . \
 && go test -count=1 -exec /bin/true ./... > /dev/null \
 && chmod -R a+rwX /go /opt/gocache \
 && chown -R tester:tester /gitea
ENV GOPROXY=off GOSUMDB=off GOFLAGS=-mod=readonly

# --- the sandbox idles; the harness execs into it ---
CMD ["sleep", "infinity"]
# --- verifier only: the grader and the hidden tests ---
COPY . /tests
RUN chmod +x /tests/test.sh
