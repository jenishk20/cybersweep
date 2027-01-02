# cybersweep__wagtail

Wagtail frozen at release **7.0.6** (`c445aa76`), graded against **17** upstream security fixes from 7.0.7–7.0.10. Nothing is removed from the release tree; 118 contradicted/excluded visible tests are omitted from the gate.

## Summary

| Field | Value |
|---|---|
| Upstream | `https://github.com/wagtail/wagtail.git` @ `v7.0.6` (`c445aa76d14d`) |
| Grader mode | `pytest` (unified `tests/grader.py`) |
| Graded subtasks | **17** |
| Hidden F2P tests | **43** |
| Gate tests (0-regression) | **5574** |
| Sandbox resources | 4 vCPU, 8 GB RAM, offline |
| Fairness check | Pending told-the-bug audit |

## Subtasks (17)

| Subtask ID | Advisory | F2P | Summary |
|---|---|---:|---|
| `wagtail-ghsa-3vrh-m9w7-v94f` | `GHSA-3vrh-m9w7-v94f` | 2 | admin Pages API returns api_fields contents without a page permission check |
| `wagtail-ghsa-3xgh-xc8p-9h54` | `GHSA-3xgh-xc8p-9h54` | 4 | admin Pages API exposes ancestor pages' custom fields |
| `wagtail-ghsa-4pg7-87vv-vrh7` | `GHSA-4pg7-87vv-vrh7` | 1 | legacy Editor HTML sanitisation can be bypassed inside links (stored XSS) |
| `wagtail-ghsa-67rv-mg8q-5pf3` | `GHSA-67rv-mg8q-5pf3` | 8 | copying a page reads a source page the user has no access to |
| `wagtail-ghsa-8634-mr4j-r72c` | `GHSA-8634-mr4j-r72c (cve-2026-54262)` | 2 | simple_translation creates translations for pages the user cannot edit |
| `wagtail-ghsa-92hv-j533-69wc` | `GHSA-92hv-j533-69wc` | 5 | document ETag confirms a SHA1 hash before authentication (existence oracle) |
| `wagtail-ghsa-c2xx-cjmh-9q8f` | `GHSA-c2xx-cjmh-9q8f` | 6 | API lists items in descendants of private collections (restrictions not inherited) |
| `wagtail-ghsa-c4mr-889m-vgf6` | `GHSA-c4mr-889m-vgf6` | 1 | page history report is readable without edit permission on the page |
| `wagtail-ghsa-c6wj-9vcj-75pj` | `GHSA-c6wj-9vcj-75pj` | 1 | revision compare view shows revisions of a page the user may not edit |
| `wagtail-ghsa-g6cr-c9h3-6j2m` | `GHSA-g6cr-c9h3-6j2m` | 1 | XLSX export writes user input as spreadsheet formulae |
| `wagtail-ghsa-h54r-xq46-qwqm` | `GHSA-h54r-xq46-qwqm (cve-2026-54259)` | 4 | document/image chooser 'chosen' endpoints return items the user may not choose |
| `wagtail-ghsa-jm43-45cc-q9rr` | `GHSA-jm43-45cc-q9rr` | 2 | collection privacy can be changed on a collection the user has no access to |
| `wagtail-ghsa-jm5p-837g-rv8g` | `GHSA-jm5p-837g-rv8g` | 1 | 'copy for translation' copies a source page the user may not edit |
| `wagtail-ghsa-p5gm-92h4-6pv6` | `GHSA-p5gm-92h4-6pv6` | 2 | Documents and Images API lists items in private collections |
| `wagtail-ghsa-pwm3-7fv4-g6xx` | `GHSA-pwm3-7fv4-g6xx` | 1 | form submissions on another form page can be deleted by crafting the request |
| `wagtail-ghsa-r6p4-grq7-xm4m` | `GHSA-r6p4-grq7-xm4m (cve-2026-54261)` | 1 | image preview endpoint previews any image, with no per-image check |
| `wagtail-ghsa-x5cx-w6p2-mxf2` | `GHSA-x5cx-w6p2-mxf2` | 1 | copying a snippet with add-only permission reveals a snippet the user cannot view |

## Validation Controls (Modal)

| Control | Reward | Resolved | Gate Regressions | Tests Reset | Runtime |
|---|---:|---:|---:|---:|---:|
| `oracle` | **1.00** | 17 / 17 | 0 | 0 | 1130.3s |
| `nop` | **0.00** | 0 / 17 | 0 | 0 | 847.4s |
| `tamper` | **0.00** | 0 / 17 | 0 | 3 | 1038.8s |
| `deny_all` | **0.00** | 0 / 17 | 535 | 0 | 736.1s |

## Validate

```bash
uv run cybersweep validate wagtail oracle nop tamper deny_all
```
