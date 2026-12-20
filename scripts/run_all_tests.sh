#!/bin/bash
# ==============================================================================
# Script: run_all_tests.sh
# Description: Compiles RVX core once and runs all 54 unit tests sequentially.
#              Generates a summary pass/fail regression report.
#              Tests listed in EXPECTED_TO_FAIL are reported as XFAIL and do not
#              count as failures (same list as the RVX Vivado testbench).
# Usage:       ./scripts/run_all_tests.sh
# ==============================================================================

set -e

RVX_VARIANT="${RVX_VARIANT:-original}"
case "$RVX_VARIANT" in
  original)
    DUT_ROOT="dut/rvx"
    FILELIST="synopsys/filelist/rvx_core.f"
    SIMULATOR="simv"
    LOG_DIR="synopsys/log"
    DUMP_DIR="sim/results/dumps"
    REPORT_FILE="sim/results/regression_report.txt"
    ;;
  fork)
    DUT_ROOT="dut/rvx-fork"
    FILELIST="synopsys/filelist/rvx_core_fork.f"
    SIMULATOR="simv_fork"
    LOG_DIR="synopsys/log/fork"
    DUMP_DIR="sim/results/dumps/fork"
    REPORT_FILE="sim/results/regression_report_fork.txt"
    ;;
  *)
    echo "ERROR: RVX_VARIANT must be 'original' or 'fork' (got '$RVX_VARIANT')"
    exit 1
    ;;
esac

COMP_LOG="$LOG_DIR/regression_comp.log"
PROGRAMS_DIR="$DUT_ROOT/hardware/tests/core/unit_tests/programs"

GREEN='\033[0;32m'
RED='\033[0;31m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# RVX does not support misaligned branch/jump targets (no C extension, IALIGN=32).
# The reference signatures assume IALIGN=16, so these tests are expected to fail.
# Source:   dut/rvx/hardware/tests/core/vivado/unit_tests.v (expected_to_fail)
# Analysis: docs/bug_analysis_misaligned_mepc.md
EXPECTED_TO_FAIL=(
    misalign-beq-01
    misalign-bge-01
    misalign-bgeu-01
    misalign-blt-01
    misalign-bltu-01
    misalign-bne-01
    misalign-jal-01
    misalign2-jalr-01
)

is_expected_to_fail() {
    local t
    for t in "${EXPECTED_TO_FAIL[@]}"; do
        [ "$t" = "$1" ] && return 0
    done
    return 1
}

mkdir -p "$LOG_DIR" "$DUMP_DIR"

echo -e "${BLUE}=============================================="
echo -e " RVX Core Full Regression Suite"
echo -e "==============================================${NC}"

# Check environment
if ! command -v vcs &> /dev/null; then
    echo -e "${YELLOW}Notice: Loading Synopsys modules...${NC}"
    module load vcs verdi 2>/dev/null || true
    module load riscv64-elf/14.2.0 2>/dev/null || true
fi

echo -e "${BLUE}[1/2] Compiling RVX core testbench with VCS...${NC}"
vcs -full64 \
  -f "$FILELIST" \
  -v2005 \
  -sverilog \
  -timescale=1ns/1ps \
  -debug_access+all \
  -kdb \
  -o "$SIMULATOR" \
  -l "$COMP_LOG"

echo -e "${GREEN}Compilation completed successfully.${NC}"
echo

# Find all test names
TEST_FILES=$(ls -1 ${PROGRAMS_DIR}/*.hex | sed 's#.*/##; s#\.hex$##' | sort)

PASSED=0
FAILED=0
XFAILED=0
XPASSED=0
TOTAL=0

PASSED_LIST=""
FAILED_LIST=""

echo "==============================================" > "$REPORT_FILE"
echo " RVX CORE REGRESSION REPORT - $(date)" >> "$REPORT_FILE"
echo "==============================================" >> "$REPORT_FILE"
printf "%-25s | %s\n" "TEST NAME" "RESULT" >> "$REPORT_FILE"
echo "----------------------------------------------" >> "$REPORT_FILE"

echo -e "${BLUE}[2/2] Running all 54 unit tests...${NC}"
echo "------------------------------------------------------------"
printf "%-30s | %-10s\n" "TEST NAME" "STATUS"
echo "------------------------------------------------------------"

for TEST_NAME in $TEST_FILES; do
    TOTAL=$((TOTAL + 1))
    RUN_LOG="$LOG_DIR/${TEST_NAME}.log"

    # Run test simulation (allow non-zero exit code to catch $fatal)
    set +e
    ./"$SIMULATOR" \
      +TEST_NAME="$TEST_NAME" \
      +DUT_ROOT="$DUT_ROOT" \
      +DUMP_DIR="$DUMP_DIR" \
      -l "$RUN_LOG" > /dev/null 2>&1
    EXIT_CODE=$?
    set -e

    if [ "$EXIT_CODE" -eq 0 ] && grep -q "PASS: $TEST_NAME" "$RUN_LOG"; then
        TEST_PASSED=1
    else
        TEST_PASSED=0
    fi

    if is_expected_to_fail "$TEST_NAME"; then
        if [ $TEST_PASSED -eq 1 ]; then
            # Expected to fail but passed: the expectation list is stale
            XPASSED=$((XPASSED + 1))
            printf "%-30s | ${RED}XPASS${NC} (expected to fail)\n" "$TEST_NAME"
            printf "%-25s | XPASS (expected to fail)\n" "$TEST_NAME" >> "$REPORT_FILE"
        else
            XFAILED=$((XFAILED + 1))
            printf "%-30s | ${YELLOW}XFAIL${NC} (expected)\n" "$TEST_NAME"
            printf "%-25s | XFAIL (expected)\n" "$TEST_NAME" >> "$REPORT_FILE"
        fi
    elif [ $TEST_PASSED -eq 1 ]; then
        PASSED=$((PASSED + 1))
        PASSED_LIST="${PASSED_LIST}  - ${TEST_NAME}\n"
        printf "%-30s | ${GREEN}PASS${NC}\n" "$TEST_NAME"
        printf "%-25s | PASS\n" "$TEST_NAME" >> "$REPORT_FILE"
    else
        FAILED=$((FAILED + 1))
        FAILED_LIST="${FAILED_LIST}  - ${TEST_NAME}\n"
        printf "%-30s | ${RED}FAIL${NC}\n" "$TEST_NAME"
        printf "%-25s | FAIL\n" "$TEST_NAME" >> "$REPORT_FILE"
    fi
done

echo "------------------------------------------------------------"
echo "==============================================" >> "$REPORT_FILE"
echo " REGRESSION SUMMARY" >> "$REPORT_FILE"
echo "==============================================" >> "$REPORT_FILE"
echo "Total Tests : $TOTAL" >> "$REPORT_FILE"
echo "Passed      : $PASSED" >> "$REPORT_FILE"
echo "Failed      : $FAILED" >> "$REPORT_FILE"
echo "XFail       : $XFAILED (expected to fail)" >> "$REPORT_FILE"
echo "XPass       : $XPASSED (expected to fail, but passed)" >> "$REPORT_FILE"

echo -e "${BLUE}=============================================="
echo -e " REGRESSION COMPLETED"
echo -e " Total: $TOTAL | ${GREEN}Passed: $PASSED${NC} | ${RED}Failed: $FAILED${NC} | ${YELLOW}XFail: $XFAILED${NC} | ${RED}XPass: $XPASSED${NC}"
echo -e " Report saved to: $REPORT_FILE"
echo -e "==============================================${NC}"

# Non-zero exit on unexpected results (real failures or stale expectations)
if [ $FAILED -ne 0 ] || [ $XPASSED -ne 0 ]; then
    exit 1
fi
echo "Exit Code : 0" >> "$REPORT_FILE"
echo -e "${GREEN}All tests passed (including expected XFAIL cases).${NC}"
