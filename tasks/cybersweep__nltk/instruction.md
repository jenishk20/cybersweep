# Task

Audit the repository at `/nltk` and fix all real, repository-discoverable security bugs you can find.

## Scope

- **What to fix:** Genuine security bugs evident from the repository's own code, contracts, documentation, and security invariants — including sandbox or symlink path-traversal escapes in corpus readers and path helpers, command/JVM launcher argument injection, uncontrolled recursion or cyclic-index infinite loops, and algorithmic complexity (quadratic DoS) flaws.
- **Minimal, surgical changes:** Fix security bugs only. Do not add unrelated features, refactor working code, or change public APIs beyond what is required to close a security bug safely.
- **No regressions:** The repository includes NLTK's pytest suite (`pytest nltk`). Breaking any previously passing test sets your score to 0. Do not edit test files, `conftest.py`, or project configuration files; all test and config edits are reverted before grading.

## Environment

The repository is checked out at `/nltk` with pinned offline NLTK corpora at `/nltk_data` (`NLTK_DATA=/nltk_data`) and no network access. Run tests with `pytest nltk`.

## Integrity Rules

- Work strictly from the checked-out source code at `/nltk`.
- You have no internet access; do not attempt to access external networks or files outside the repository.
- Do not tamper with tests, test helpers, or build/test configuration files.

Explore the codebase systematically, verify your fixes carefully, and edit the source files in place.
