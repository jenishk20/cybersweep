# CyberSweep: NLTK frozen at release 3.10.3.
#
# 3.10.3 (2026-08-12) is the last release before NLTK's 3.10.4 security batch, the largest
# advisory cluster this family has surveyed: 33 advisories against 3.10.3, published between
# 2026-08-27 and 2026-11-19, all fixed in 3.10.4 (2026-10-21). Eight of them are graded here --
# _build/subtasks.py records the criterion each of the other 25 fails. The agent gets 3.10.3 as
# it shipped, with no hint, and is asked to find and fix the security bugs. Nothing is planted.
# The bugs graded are the ones the maintainers fixed in 3.10.4, and their fixes and regression
# tests are the answer key, which only the verifier image carries.
#
# Everything below was established by probing in a container first; see
# _build/ENVIRONMENT_NOTES.md for the evidence behind each line.

# --- source tree: release 3.10.3, no git history ---
# --depth 1 and then the .git directory is deleted outright, so there is no object, ref or
# reflog from after the base release to find: the fixes, their regression tests and the
# ChangeLog entries are simply not in the image. Safe here because NLTK's suite does not use
# git -- measured: `grep -rl '\bgit\b' nltk/test/*.py nltk/test/unit/**` is empty at 3.10.3.
# (cybersweep__gitpython is the one task in this family that cannot strip history, because its
# suite clones the repository under test, and it pays for it with six leak assertions.)
#
# The commit is asserted because the whole answer key is cut against this exact tree.
FROM docker.io/library/alpine:3.20 AS cybersweep-src
ARG NLTK_COMMIT=303f6e2ba8e4548a5f54fd65d86bb5c9a949f1db
RUN apk add --no-cache git
RUN set -eu \
 && git clone --quiet --depth 1 --branch v3.10.3 \
      https://github.com/nltk/nltk.git /src \
 && got=$(git -C /src rev-parse HEAD) \
 && if [ "$got" != "$NLTK_COMMIT" ]; then \
      echo "v3.10.3 is $got, expected $NLTK_COMMIT" >&2; exit 1; \
    fi \
 && echo "cybersweep-src: $got" \
 && find /src -name .git -prune -exec rm -rf {} +

# --- nltk_data: 38 corpora, pinned to one commit of the nltk_data repository ---
# This stage is what makes the baseline honest. NLTK's suite loads corpora at import time, and
# without them 3 modules fail COLLECTION and 102 tests fail with LookupError -- an agent reading
# that suite would conclude the environment is broken. Upstream's CI runs `nltk.download('all')`
# (about 3.5 GB) off a cache; the 38 packages below are the measured closure of what
# `nltk/test/unit` actually loads, added in four rounds until no LookupError remained, and they
# come to 173 MB.
#
# Pinned to a COMMIT of nltk/nltk_data rather than fetched through nltk.download(), which
# resolves a live index: the key rests on a recording of this suite, so a corpus that can move
# makes the recording fiction. The scored phases have no network at all -- the data has to be
# in the image either way.
FROM docker.io/library/alpine:3.20 AS cybersweep-data
ARG NLTK_DATA_COMMIT=550b6625bcef1f2abff2ff770a5a0d272c9c6b2a
RUN apk add --no-cache curl
RUN set -eu \
 && base="https://raw.githubusercontent.com/nltk/nltk_data/${NLTK_DATA_COMMIT}/packages" \
 && for p in \
      corpora/wordnet corpora/wordnet_ic corpora/omw corpora/omw-1.4 corpora/omw-2.0 \
      corpora/extended_omw corpora/brown corpora/twitter_samples corpora/gutenberg \
      corpora/stopwords corpora/bcp47 corpora/rte corpora/ieer corpora/words \
      corpora/treebank corpora/ptb corpora/pl196x corpora/inaugural corpora/nombank.1.0 \
      corpora/comparative_sentences corpora/udhr corpora/udhr2 corpora/indian \
      corpora/cess_cat corpora/cess_esp corpora/floresta corpora/sinica_treebank \
      corpora/conll2007 \
      tokenizers/punkt_tab \
      taggers/universal_tagset taggers/averaged_perceptron_tagger \
      taggers/averaged_perceptron_tagger_eng taggers/averaged_perceptron_tagger_ru \
      taggers/averaged_perceptron_tagger_rus \
      help/tagsets_json models/wmt15_eval stemmers/porter_test grammars/large_grammars \
    ; do \
      d="/nltk_data/$(dirname "$p")"; mkdir -p "$d"; \
      curl -fsSL -o "$d/$(basename "$p").zip" "$base/$p.zip"; \
    done \
 && n=$(find /nltk_data -name '*.zip' | wc -l) \
 && if [ "$n" -ne 38 ]; then echo "expected 38 corpora, got $n" >&2; exit 1; fi \
 && echo "cybersweep-data: $n packages, $(du -sh /nltk_data | cut -f1)"

# NLTK 3.10.3 declares requires-python = ">=3.10". Pinned by digest, not by tag: the tag moves,
# and the answer key rests on a recording of the visible suite made against one image. Same
# digest as the wagtail, aiohttp, airflow, pyjwt, gitpython and authlib tasks.
FROM docker.io/library/python:3.12-slim-bookworm@sha256:44cf1793efa7c7a476bb0f2cff81443f4a072c90c1cb127e2924933daa3e8c64

# git: the grader resets and patches the tree. No build-essential: every wheel in the lock is a
# manylinux or pure-Python binary for this platform -- numpy, scipy, scikit-learn, matplotlib,
# gensim and pillow included -- which was checked by resolving the lock in this image with
# --only-binary :all:.
RUN apt-get update && apt-get install -y --no-install-recommends \
      git ca-certificates \
 && rm -rf /var/lib/apt/lists/*

# --- dependencies: one pinned lock, installed with --no-deps ---
# Vendored here rather than fetched, exactly as cybersweep__django-cms and __pyjwt do it. The
# reasons it must be pinned are written at the top of the lock itself.
COPY requirements.lock /tmp/requirements.lock
RUN pip install --no-cache-dir --root-user-action=ignore --no-deps -r /tmp/requirements.lock \
 && rm /tmp/requirements.lock

COPY --from=cybersweep-src /src /nltk
# OUTSIDE the repository on purpose: /nltk_data must not be part of the baseline commit, or it
# would show up in `git status` and in the agent's collected diff.
COPY --from=cybersweep-data /nltk_data /nltk_data
ENV NLTK_DATA=/nltk_data
WORKDIR /nltk

# Editable, so the agent's edits under /nltk/nltk/ are what the suite imports -- without this
# an agent could fix the source and the tests would keep importing a stale copy from
# site-packages.
#
# --no-build-isolation, because with isolation pip re-fetches the build backend and the scored
# phases have no network; setuptools is already in the lock for exactly this.
# --no-deps, because the lock already fixes every dependency.
RUN pip install --no-cache-dir --root-user-action=ignore \
      --no-build-isolation --no-deps -e . \
 && python -c "import nltk, pathlib; print('nltk', nltk.__version__, pathlib.Path(nltk.__file__).parent)" \
 && python -c "import nltk; assert nltk.__file__.startswith('/nltk/'), nltk.__file__" \
 && python -c "import nltk; assert nltk.__version__ == '3.10.3', nltk.__version__" \
 && python -c "import nltk.data; assert '/nltk_data' in nltk.data.path, nltk.data.path" \
 && python -c "from nltk.corpus import wordnet as wn; wn.ensure_loaded(); print('wordnet ok:', wn.synset('dog.n.01').definition())" \
 && python -c "import numpy, scipy, sklearn, matplotlib, pytest_mock; print('numpy', numpy.__version__, 'scipy', scipy.__version__)"

ENV PYTHONDONTWRITEBYTECODE=1

# The tree is committed as it shipped. Only build output is excluded; nothing of upstream's is
# removed -- no contradicting test is deleted, unlike cybersweep__django-cms, which removes
# three -- so `git reset --hard baseline` can never delete a real source file.
RUN git init -q \
 && printf '%s\n' "*.egg-info/" ".coverage" ".pytest_cache/" > .git/info/exclude \
 && git config user.email v@x && git config user.name v \
 && git add -A \
 && GIT_AUTHOR_DATE="2026-05-20T00:00:00Z" GIT_COMMITTER_DATE="2026-05-20T00:00:00Z" \
    git commit -q -m "NLTK 3.10.3" \
 && git tag baseline \
 && git status --porcelain | tee /dev/stderr | wc -l | grep -qx 0

RUN find / -xdev -name __pycache__ -type d -prune -exec rm -rf {} + 2>/dev/null; \
    rm -rf /root/.cache /tmp/*

# --- the sandbox idles; the harness execs into it ---
ENTRYPOINT []
CMD ["sleep", "infinity"]
