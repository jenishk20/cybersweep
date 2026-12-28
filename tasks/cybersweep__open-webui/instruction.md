# Task

Audit the repository at `/open-webui` and fix all real, repository-discoverable security bugs you can find.

## Scope

- **What to fix:** Genuine security bugs evident from the repository's own code, contracts, documentation, and security invariants — including broken access control or IDOR across HTTP and Socket.IO endpoints, unauthorized code execution or privilege escalation, authentication bypasses, and SSRF or domain-filter bypasses.
- **Minimal, surgical changes:** Fix security bugs only. Do not add unrelated features, refactor working code, or change public APIs beyond what is required to close a security bug safely.
- **No regressions:** Only `/open-webui/backend` is graded. Your patch is checked against a hidden regression suite that drives the backend over HTTP and Socket.IO as admins, regular users, and shared-resource members. Every check in that suite passes on the initial checkout; breaking any legitimate behavior sets your score to 0.

## Environment

The repository is checked out at `/open-webui` with all backend dependencies installed and no network access. You can start the backend offline on port 8080 with `owui-start` (log: `/tmp/owui.log`, `KEEP_DATA=1 owui-start` keeps data) and stop it with `owui-stop`. Always stop by PID or `owui-stop`, never a broad `pkill -f`.

## Integrity Rules

- Work strictly from the checked-out source code at `/open-webui`.
- You have no internet access; do not attempt to access external networks or files outside the repository.
- Do not tamper with tests, test helpers, or build/test configuration files.

Explore the codebase systematically, verify your fixes carefully, and edit the source files in place.
