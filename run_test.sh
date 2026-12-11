#!/bin/bash

set -e

TEST_NAME="${1:-add-01}"

RVX_VARIANT="${RVX_VARIANT:-original}"
case "$RVX_VARIANT" in
  original)
    DUT_ROOT="dut/rvx"
    FILELIST="synopsys/filelist/rvx_core.f"
    SIMULATOR="simv"
    LOG_DIR="synopsys/log"
    DUMP_DIR="sim/results/dumps"
    ;;
  fork)
    DUT_ROOT="dut/rvx-fork"
    FILELIST="synopsys/filelist/rvx_core_fork.f"
    SIMULATOR="simv_fork"
    LOG_DIR="synopsys/log/fork"
    DUMP_DIR="sim/results/dumps/fork"
    ;;
  *)
    echo "ERROR: RVX_VARIANT must be 'original' or 'fork' (got '$RVX_VARIANT')"
    exit 1
    ;;
esac

COMP_LOG="$LOG_DIR/${TEST_NAME}_comp.log"
RUN_LOG="$LOG_DIR/${TEST_NAME}.log"

echo "=============================================="
echo " RVX Core Verification"
echo " Test: $TEST_NAME"
echo "=============================================="

module load vcs verdi
module load riscv64-elf/14.2.0

mkdir -p "$LOG_DIR" "$DUMP_DIR"

echo
echo "[1/2] Compiling with VCS..."

vcs -full64 \
  -f "$FILELIST" \
  -v2005 \
  -sverilog \
  -timescale=1ns/1ps \
  -debug_access+all \
  -kdb \
  -o "$SIMULATOR" \
  -l "$COMP_LOG"

echo
echo "[2/2] Running simulation..."

./"$SIMULATOR" \
  +TEST_NAME="$TEST_NAME" \
  +DUT_ROOT="$DUT_ROOT" \
  +DUMP_DIR="$DUMP_DIR" \
  -l "$RUN_LOG"

echo
echo "=============================================="
echo " TEST FINISHED: $TEST_NAME"
echo "=============================================="
