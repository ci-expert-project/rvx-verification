#!/bin/bash
# Run VC Formal (FPV) on an RVX module with its SVA checker in synopsys/formal.
#
# Usage:
#   ./scripts/run_formal.sh                    # batch run, prints property summary
#   ./scripts/run_formal.sh gui                # GUI, for counterexample debug
#   ./scripts/run_formal.sh trace <prop> ...   # batch run + counterexample table
#                                              # per property (no GUI / X11 needed)
#   ./scripts/run_formal.sh coverage           # batch run + formal core: which DUT
#                                              # registers the proofs actually check
#
#   FORMAL_DUT=rvx_bus ./scripts/run_formal.sh
#                                              # module to verify (default rvx_core).
#                                              # Needs synopsys/formal/<dut>_formal.f
#                                              # and a checker bound as u_<dut>_sva
#
#   FORMAL_DUT=all ./scripts/run_formal.sh [coverage]
#                                              # formal regression: every module that
#                                              # has a <dut>_formal.f, one after the
#                                              # other (rvx_core first), then a summary
#
#   RVX_VARIANT=fork ./scripts/run_formal.sh
#                                              # use the separate DUT copy at
#                                              # dut/rvx-fork; reports are suffixed _fork
#                                              # table. A new checker joins it as soon
#                                              # as its filelist exists
#
#   VCF_ASSUME_BUG4_FIXED=1 ./scripts/run_formal.sh
#                                              # rvx_core only: hides the known Bug 4
#                                              # (assumption asm_bug4_fixed) to see
#                                              # what else fails
#
# Output files (in synopsys/formal):
#   rvx_core                       property_report.rpt
#   rvx_core, Bug 4 hidden         property_report_bug4fixed.rpt
#   other module <dut>             property_report_<dut>.rpt
# The plan data (synopsys/plan/rvx_formal.data) joins the rvx_core report with
# the reports of the other modules, so the traceability matrix shows every
# module. The run with Bug 4 hidden writes rvx_formal_bug4fixed.data instead,
# so the official data keeps showing the real RTL.
#
# The CADMICRO license server only has legacy VC Formal features, so the tool
# must be started with -fml_ultra (the default fml_base/fml_fv modes fail with
# LICENSE_CHECKOUT_ERROR).

set -e

MODE="${1:-batch}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
FORMAL_DIR="$ROOT/synopsys/formal"
DUT="${FORMAL_DUT:-rvx_core}"
RVX_VARIANT="${RVX_VARIANT:-original}"

case "$RVX_VARIANT" in
  original) VARIANT_SUFFIX="" ;;
  fork) VARIANT_SUFFIX="_fork" ;;
  *)
    echo "ERROR: RVX_VARIANT must be 'original' or 'fork' (got '$RVX_VARIANT')"
    exit 1
    ;;
esac

# ------------------------------------------------------------------------------
# Formal regression: run every module, then summarize
# ------------------------------------------------------------------------------
if [ "$DUT" = "all" ]; then
  if [ "$MODE" != "batch" ] && [ "$MODE" != "coverage" ]; then
    echo "ERROR: FORMAL_DUT=all supports only the batch and coverage modes"
    exit 1
  fi

  # rvx_core first, then the other modules in alphabetical order
  DUTS="rvx_core"
  for F in "$FORMAL_DIR"/*_formal.f; do
    D="$(basename "$F" _formal.f)"
    [ "$D" != "rvx_core" ] && DUTS="$DUTS $D"
  done

  FAILED_RUNS=""
  for D in $DUTS; do
    echo
    RVX_VARIANT="$RVX_VARIANT" FORMAL_DUT="$D" "$0" "$MODE" || FAILED_RUNS="$FAILED_RUNS $D"
  done

  # "- # proven : 23" -> 23 (first Summary block of the report)
  count() {
    local n
    n="$(grep -m1 -E "^\s+- # $1 " "$2" 2>/dev/null | awk '{print $NF}')"
    echo "${n:-0}"
  }

  echo
  echo "=============================================="
  echo " Formal regression summary"
  echo "=============================================="
  printf "%-12s %8s %10s %8s %12s  %s\n" "Module" "Proven" "Falsified" "Covered" "Uncoverable" "Report"
  for D in $DUTS; do
    if [ "$D" = "rvx_core" ]; then
      R="property_report${VARIANT_SUFFIX}${VCF_ASSUME_BUG4_FIXED:+_bug4fixed}.rpt"
    else
      R="property_report_$D${VARIANT_SUFFIX}.rpt"
    fi
    P="$FORMAL_DIR/$R"
    if [ ! -f "$P" ]; then
      printf "%-12s %8s\n" "$D" "(no report: run failed)"
      continue
    fi
    printf "%-12s %8s %10s %8s %12s  %s\n" "$D" "$(count proven "$P")" \
      "$(count falsified "$P")" "$(count covered "$P")" "$(count uncoverable "$P")" "$R"
  done
  if [ -n "$FAILED_RUNS" ]; then
    echo
    echo "ERROR: runs that did not complete:$FAILED_RUNS"
    exit 1
  fi
  exit 0
fi

# Signals shown in counterexample tables (override with CEX_SIGNALS="...")
if [ "$DUT" = "rvx_core" ]; then
  DEFAULT_SIGNALS="reset current_state program_counter instruction \
misaligned_instruction_address illegal_instruction take_trap \
integer_file_write_enable instruction_rd_address csr_mepc"
else
  DEFAULT_SIGNALS="reset"
fi
CEX_SIGNALS="${CEX_SIGNALS:-$DEFAULT_SIGNALS}"

FILELIST="${DUT}_formal${VARIANT_SUFFIX}.f"
if [ ! -f "$FORMAL_DIR/$FILELIST" ]; then
  echo "ERROR: no filelist for '$DUT' ($FORMAL_DIR/$FILELIST)"
  exit 1
fi

# Output names. TAG separates the modules; SUFFIX marks the rvx_core run with
# Bug 4 hidden.
TAG=""
SUFFIX=""
if [ "$DUT" != "rvx_core" ]; then
  TAG="_$DUT"
  if [ -n "$VCF_ASSUME_BUG4_FIXED" ]; then
    echo "WARNING: VCF_ASSUME_BUG4_FIXED only applies to rvx_core; ignored for $DUT"
    unset VCF_ASSUME_BUG4_FIXED
  fi
elif [ -n "$VCF_ASSUME_BUG4_FIXED" ]; then
  SUFFIX="_bug4fixed"
fi
REPORT="property_report$TAG$SUFFIX.rpt"
if [ -n "$VARIANT_SUFFIX" ]; then
  REPORT="property_report$TAG$VARIANT_SUFFIX$SUFFIX.rpt"
  TAG="${TAG}${VARIANT_SUFFIX}"
fi
PLAN_DATA="$ROOT/synopsys/plan/rvx_formal$VARIANT_SUFFIX$SUFFIX.data"
TRACE_DIR="traces$VARIANT_SUFFIX"

export VCF_DUT="$DUT"
export VCF_FILELIST="$FILELIST"
export VCF_REPORT="$REPORT"
export VCF_TAG="$TAG"
export VCF_TRACE_DIR="$TRACE_DIR"

module load vc_formal

cd "$FORMAL_DIR"
rm -rf vcst_rtdb .vcst_rtdb

echo "=============================================="
echo " RVX Formal Verification (VC Formal FPV): $DUT"
echo "=============================================="
if [ -n "$SUFFIX" ]; then
  echo " NOTE: Bug 4 hidden by assumption (VCF_ASSUME_BUG4_FIXED)."
  echo "       Results do not reflect the real RTL for Bug 4 scenarios."
  echo "       Output: $REPORT, $(basename "$PLAN_DATA")"
  echo "=============================================="
fi

if [ "$MODE" = "gui" ]; then
  VCF_GUI=1 vc_static_shell -fml_ultra -gui -f run_vc_formal.tcl
  exit 0
fi

if [ "$MODE" = "trace" ]; then
  shift
  if [ $# -eq 0 ]; then
    echo "Usage: $0 trace <property> [<property> ...]"
    exit 1
  fi
  export VCF_TRACE_PROPS="$*"
fi

if [ "$MODE" = "coverage" ]; then
  export VCF_FORMAL_CORE=1
  rm -f "formal_core$TAG.rpt" "formal_core_uncovered$TAG.txt" "formal_core_total$TAG.txt"
fi

# Remove the previous report, so a failed run is never mistaken for a new result
rm -f "$REPORT"

VC_FORMAL_LOG="vc_formal${VARIANT_SUFFIX}.log"
vc_static_shell -fml_ultra -f run_vc_formal.tcl > "$VC_FORMAL_LOG" 2>&1 || true

if [ ! -f "$REPORT" ]; then
  echo "ERROR: formal run did not complete, see $FORMAL_DIR/$VC_FORMAL_LOG"
  grep -E "^\[Error\]|^Error" "$VC_FORMAL_LOG" | head -5
  exit 1
fi
sed -n '/Property List/,$p' "$REPORT" | grep -E "^\s+\[ *[0-9]+\]"
echo
echo "Full report: $FORMAL_DIR/$REPORT"

# Verdi Planner user data: the rvx_core report (official, or the Bug 4 hidden
# one) plus the report of every other module already verified
if [ -n "$VARIANT_SUFFIX" ]; then
  REPORTS="$FORMAL_DIR/property_report${VARIANT_SUFFIX}${SUFFIX}.rpt"
  for R in "$FORMAL_DIR"/property_report_*"${VARIANT_SUFFIX}".rpt; do
    [ -f "$R" ] && REPORTS="$REPORTS,$R"
  done
else
  REPORTS="$FORMAL_DIR/property_report$SUFFIX.rpt"
  for R in "$FORMAL_DIR"/property_report_*.rpt; do
    case "$R" in *_bug4fixed.rpt) continue ;; esac
    [ -f "$R" ] && REPORTS="$REPORTS,$R"
  done
fi
echo
python3 "$ROOT/scripts/formal_status_to_hvp.py" "$REPORTS" "$PLAN_DATA" \
  "$ROOT/synopsys/plan/rvx.hvp"

if [ "$MODE" = "trace" ]; then
  module load verdi
  for PROP in $VCF_TRACE_PROPS; do
    echo
    echo "=== Counterexample: $PROP"
    if [ ! -f "$TRACE_DIR/$PROP.fsdb" ]; then
      echo "No trace saved (property not falsified?)"
      continue
    fi
    fsdb2vcd "$TRACE_DIR/$PROP.fsdb" -o "$TRACE_DIR/$PROP.vcd" > /dev/null 2>&1
    python3 "$ROOT/scripts/cex_table.py" "$TRACE_DIR/$PROP.vcd" $CEX_SIGNALS
    echo "FSDB (open in Verdi): $FORMAL_DIR/$TRACE_DIR/$PROP.fsdb"
  done
fi

if [ "$MODE" = "coverage" ]; then
  echo
  if [ ! -f "formal_core_total$TAG.txt" ]; then
    echo "ERROR: formal core not computed, see $FORMAL_DIR/$VC_FORMAL_LOG"
    exit 1
  fi
  python3 "$ROOT/scripts/formal_core_summary.py" "$FORMAL_DIR" "$TAG" \
    | tee "formal_core_summary$TAG$SUFFIX.txt"
fi
