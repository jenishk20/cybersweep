# cybersweep__open-webui

Open WebUI backend frozen at release **v0.8.5** (`1ac3dd4a`), graded against 8 real upstream security fixes from v0.8.6–v0.11.0 using the maintainers' external test suite (`open-webui/tests` at `441855cc`). Passed Modal validation and the told-the-bug fairness check (see [fairness.md](fairness.md): DeepSeek 0/8 unhinted vs 8/8 hinted; Beam 0/8 unhinted).

## Summary

| Field | Value |
|---|---|
| Upstream | `https://github.com/open-webui/open-webui.git` @ `v0.8.5` (`1ac3dd4a893e`) |
| Grader mode | `pytest_external` (unified `tests/grader.py`) |
| Graded subtasks | **8** |
| Hidden F2P tests | **17** |
| Gate tests (0-regression) | **1,059** |
| Sandbox resources | 8 vCPU, 16 GB RAM, offline |

## Subtasks (8)

| Subtask ID | Advisory | F2P | Summary |
|---|---|---:|---|
| `open-webui-ghsa-24c9-2m8q-qhmh` | `GHSA-24c9-2m8q-qhmh` | 2 | OAuth profile-picture fetch reaches internal addresses (SSRF) |
| `open-webui-ghsa-8788-j68r-3cgh` | `GHSA-8788-j68r-3cgh` | 1 | note_<id> room spelling skips note access check on Socket.IO join |
| `open-webui-ghsa-jjp7-g2jw-wh3j` | `GHSA-jjp7-g2jw-wh3j` | 2 | process_files_batch processes files the caller does not own |
| `open-webui-ghsa-mj5r-jf49-m3w7` | `GHSA-mj5r-jf49-m3w7` | 4 | Channel member with write access can edit or delete others' messages |
| `open-webui-ghsa-p4fx-23fq-jfg6` | `GHSA-p4fx-23fq-jfg6` | 2 | Write grant modifies tool Python source without workspace.tools permission |
| `open-webui-ghsa-qg3f-8x3j-ggf2` | `GHSA-qg3f-8x3j-ggf2` | 1 | Web domain filter matches by string suffix instead of domain boundaries |
| `open-webui-ghsa-vrfh-rj4q-rmhr` | `GHSA-vrfh-rj4q-rmhr` | 3 | Read-only user edits shared note over Socket.IO |
| `open-webui-ghsa-wwhq-cx22-f7vv` | `GHSA-wwhq-cx22-f7vv` | 2 | Group chat or DM member edits another member's message |

## Validate

```bash
uv run cybersweep validate open-webui oracle nop tamper deny_all
```
