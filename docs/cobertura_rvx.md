# RVX Code Coverage Analysis

## 1. Objective

This document describes the code coverage analysis performed on the RVX RISC-V core using Synopsys VCS and URG.

The objective is to establish a coverage baseline for the existing functional regression, identify coverage gaps, and provide metrics to support future verification activities.

## 2. Verification Environment

The verification environment uses the following tools:

- **Simulator:** Synopsys VCS W-2024.09-SP2-3_Full64
- **Coverage analysis:** Synopsys URG W-2024.09-SP2-3
- **Coverage database format:** VDB
- **Top-level testbench:** `rvx_core_tb`

The coverage instrumentation was enabled for the following metrics:

- Line coverage
- Condition coverage
- Branch coverage
- Toggle coverage
- FSM coverage

### 2.1 Source Files

The main RTL and testbench files used in the analysis are:

```text
dut/rvx-fork/hardware/rvx_core.v
dut/rvx-fork/hardware/rvx_ram.v
synopsys/tb/rvx_core_tb.sv
```

## 3. Functional Regression Results

The regression contains 54 tests.

| Result | Tests | Percentage |
|---|---:|---:|
| PASS | 46 | 85.19% |
| XFAIL (expected) | 8 | 14.81% |
| FAIL | 0 | 0% |
| **Total** | **54** | **100%** |

The following eight tests are expected failures:

```text
misalign2-jalr-01
misalign-beq-01
misalign-bge-01
misalign-bgeu-01
misalign-blt-01
misalign-bltu-01
misalign-bne-01
misalign-jal-01
```

These failures are associated with misaligned branch and jump instruction addresses, a limitation documented in the current RVX implementation.

The functional classification is based on:

```text
sim/results/regression_report_fork.txt
```

## 4. Coverage Collection and Consolidation

Individual coverage databases were generated for the 54 regression tests.

The fresh databases, collected after the RTL fix, are stored in:

```text
synopsys/coverage/fork/recheck/database/
```

The design database is:

```text
synopsys/coverage/fork/recheck/design.vdb
```

The test selection file is:

```text
synopsys/coverage/fork/recheck/all_tests.txt
```

It must contain the 54 test names reported by URG, not the `.vdb` paths.
For these databases, each name is the database path without the `.vdb`
suffix, followed by `/test`. The VCS compile and simulation commands for the
fresh databases are:

```bash
mkdir -p synopsys/coverage/fork/recheck/{build,database,logs,dumps}

vcs -full64 \
  -f synopsys/filelist/rvx_core_fork.f \
  -v2005 -sverilog -timescale=1ns/1ps -debug_access+all -kdb \
  -cm line+cond+branch+tgl+fsm \
  -cm_dir synopsys/coverage/fork/recheck/design.vdb \
  -l synopsys/coverage/fork/recheck/build/compile.log \
  -o synopsys/coverage/fork/recheck/build/simv_cov_fork

for PROGRAM in dut/rvx-fork/hardware/tests/core/unit_tests/programs/*.hex; do
  TEST_NAME=$(basename "$PROGRAM" .hex)
  synopsys/coverage/fork/recheck/build/simv_cov_fork \
    -cm line+cond+branch+tgl+fsm \
    -cm_dir "synopsys/coverage/fork/recheck/database/$TEST_NAME.vdb" \
    "+TEST_NAME=$TEST_NAME" \
    +DUT_ROOT=dut/rvx-fork \
    +DUMP_DIR=synopsys/coverage/fork/recheck/dumps \
    -l "synopsys/coverage/fork/recheck/logs/$TEST_NAME.log"
done

urg -full64 \
  -show availabletests \
  -dir synopsys/coverage/fork/recheck/design.vdb \
       synopsys/coverage/fork/recheck/database/*.vdb \
  | sed -n '/^synopsys\/coverage\/fork\/recheck\/database\//p' \
  > synopsys/coverage/fork/recheck/all_tests.txt
```

The `design.vdb` database supplies design metadata. The test selection
includes all 54 test databases, including `add-01.vdb`.

The final URG report was generated with:

```bash
urg -full64 \
  -dir synopsys/coverage/fork/recheck/design.vdb \
       synopsys/coverage/fork/recheck/database/*.vdb \
  -tests synopsys/coverage/fork/recheck/all_tests.txt \
  -plan synopsys/plan/rvx.hvp \
  -userdata synopsys/plan/rvx_formal_fork.data \
  -report synopsys/coverage/fork/recheck/report \
  -metric line+cond+branch+tgl+fsm \
  -format both \
  -log synopsys/coverage/fork/recheck/merge.log
```

## 5. Coverage Results

The consolidated coverage report contains 54 tests.

| Coverage Metric | Coverage |
|---|---:|
| Line | 82.94% |
| Condition | 73.99% |
| Branch | 76.21% |
| Toggle | 65.72% |
| FSM | 62.50% |
| **URG Overall Score** | **72.27** |

The overall score is the aggregate score reported by URG and should not be interpreted as the arithmetic mean of the individual metrics. This report was generated on 2026-12-26 after recompiling the updated RTL and rerunning all 54 tests. The text snapshot is [urg-dashboard-fork.txt](reports/urg-dashboard-fork.txt); see also [pr7-validation-baseline.md](reports/pr7-validation-baseline.md).

## 6. Analysis and Interpretation

The results indicate that line coverage is the highest metric, reaching 82.94%.

Condition and branch coverage reached 73.99% and 76.21%, respectively, indicating that additional verification scenarios may be required to exercise untested decision paths.

Toggle coverage reached 65.72%, suggesting that some signal transitions were not exercised during the regression.

FSM coverage reached 62.50%, indicating opportunities to improve state-transition coverage.

These results provide a baseline for identifying verification gaps and planning additional tests.

## 7. Scope and Limitations

The coverage report was generated for the top-level hierarchy `rvx_core_tb`.

Therefore, the reported metrics include the instantiated design and testbench hierarchy, including:

- `rvx_core`
- `rvx_ram`
- `rvx_core_tb`

The overall score of 72.27 is not an isolated measurement of `rvx_core`.

The analysis is limited to the existing 54-test regression and the coverage metrics enabled during compilation and simulation. It does not establish exhaustive functional verification of the RVX implementation.

## 8. Generated Artifacts

The recorded baseline report is available under:

```text
synopsys/coverage/fork/recheck/report/
```

Main report files:

```text
dashboard.html
dashboard.txt
hierarchy.html
modlist.html
tests.html
```

The merge log is available at:

```text
synopsys/coverage/fork/recheck/merge.log
```

Individual VDB databases and generated reports are retained locally for further analysis.

Generated databases, simulation outputs, logs, and executable files are not part of this documentation commit.

## 9. Baseline Summary

The RVX code coverage analysis established the following baseline:

- 54 regression tests analyzed.
- 46 tests passed and 8 expected failures were classified as XFAIL; no unexpected failures.
- URG overall coverage score: 72.27.
- Highest metric: Line coverage (82.94%).
- Lowest metric: FSM coverage (62.50%).

These results provide a reference for future improvements to the RVX verification environment and regression suite.
