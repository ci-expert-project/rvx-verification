# PR #7 validation results

These are the reports available from the original fork run on 2026-12-14.
They document the numbers in the PR description, but predate the load/store
commit interrupt fix in this revision and are not evidence of a new run.

## VC Formal

| Module | Proven | Covered |
| --- | ---: | ---: |
| `rvx_core` | 51 | 11 |
| `rvx_bus` | 7 | 7 |
| `rvx_gpio` | 7 | 4 |
| `rvx_mtimer` | 13 | 5 |
| `rvx_ram` | 6 | 4 |
| `rvx_spi` | 10 | 6 |
| `rvx_uart` | 12 | 4 |
| `rvx` | 14 | 0 |
| **Total** | **120** | **41** |

The per-module reports have zero falsified, uncoverable, vacuous, or
inconclusive properties. Their proof counts sum to 120. The merged HVP
dashboard reports 122 proven and 41 covered. The HVP counts property-to-
requirement associations: `ast_irq_mcause_code` and `ast_ram_data_integrity`
are each linked to two requirements, accounting for the two additional
proven entries.

## VC Formal rerun after the fix (2026-12-26)

| Module | Proven | Covered | Falsified | Uncoverable |
| --- | ---: | ---: | ---: | ---: |
| `rvx_core` | 53 | 15 | 0 | 0 |
| `rvx_bus` | 7 | 7 | 0 | 0 |
| `rvx_gpio` | 7 | 4 | 0 | 0 |
| `rvx_mtimer` | 13 | 5 | 0 | 0 |
| `rvx_ram` | 6 | 4 | 0 | 0 |
| `rvx_spi` | 10 | 6 | 0 | 0 |
| `rvx_uart` | 12 | 4 | 0 | 0 |
| `rvx` | 14 | 0 | 0 | 0 |
| **Total** | **122** | **45** | **0** | **0** |

The new load-commit, store-commit, `mhpmcounter3`, and `mhpmevent3` covers were
all reached. All formal properties are linked to requirements. The unique per-module
reports sum to 122 proven and 45 covered; the HVP dashboard reports 124
proven and 45 covered because it counts the same two reused properties once
per requirement association. Falsified, uncoverable, vacuous, and
inconclusive are zero.

## Core regression and URG rerun (2026-12-26)

- Regression rerun: 54 tests; 46 PASS, 8 expected XFAIL, 0 FAIL, 0 XPASS.
- URG: 54 tests; 72.27% overall coverage.
- Line: 82.94%; condition: 73.99%; branch: 76.21%; toggle: 65.72%;
  FSM: 62.50%.

The URG database was recompiled from the updated RTL and recollected across
the 54-test regression. Its generated VDBs and report are under
`synopsys/coverage/fork/recheck/`.

The recorded regression is `sim/results/regression_report_fork.txt`. The
sanitized text snapshot of the fresh URG dashboard included with the PR is
`docs/reports/urg-dashboard-fork.txt`; the original generated dashboard is
under `synopsys/coverage/fork/recheck/report/dashboard.txt`.
