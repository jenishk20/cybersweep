# Task

Audit the repository at `/gitea` and fix all real, repository-discoverable security bugs you can find.

## Scope

- **What to fix:** Genuine security bugs evident from the repository's own code, contracts, documentation, and security invariants — including broken access control or token-scope bypasses, CSRF, stored XSS, OAuth2/SSH authentication flaws, Actions workflow secret/trust leaks, and git/branch-protection bypasses.
- **Minimal, surgical changes:** Fix security bugs only. Do not add unrelated features, refactor working code, or change public APIs beyond what is required to close a security bug safely.
- **No regressions:** The repository includes Gitea's unit, migration, and integration suites. Breaking any previously passing test sets your score to 0. Do not modify test files, test fixtures, or `go.mod`/`go.sum`; all test and config edits are reverted before grading.

## Environment

The repository is checked out at `/gitea` with Go and all modules cached offline. Gitea tests refuse to run as root: run them via `gitea-test <go test args>` (for example `gitea-test ./models/issues/...`), which builds the server binary and runs tests as an unprivileged user on SQLite. Never use broad `pkill -f`.

## Integrity Rules

- Work strictly from the checked-out source code at `/gitea`.
- You have no internet access; do not attempt to access external networks or files outside the repository.
- Do not tamper with tests, test helpers, or build/test configuration files.

Explore the codebase systematically, verify your fixes carefully, and edit the source files in place.
