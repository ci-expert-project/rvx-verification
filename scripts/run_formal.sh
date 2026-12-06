#!/bin/bash
# Run VC Formal (FPV) on rvx_core with the SVA checker in synopsys/formal.
#
# Usage:
#   ./scripts/run_formal.sh                    # batch run, prints property summary
#   ./scripts/run_formal.sh gui                # GUI, for counterexample debug
#   ./scripts/run_formal.sh trace <prop> ...   # batch run + counterexample table
#                                              # per property (no GUI / X11 needed)
#   ./scripts/run_formal.sh coverage           # batch run + formal core: which DUT
#                                              # registers the proofs actually check
#
#   VCF_ASSUME_BUG4_FIXED=1 ./scripts/run_formal.sh
#                                              # hides the known Bug 4 (assumption
#                                              # asm_bug4_fixed) to see what else fails.
#                                              # Results go to separate files
#                                              # (property_report_bug4fixed.rpt,
#                                              # rvx_formal_bug4fixed.data) so the
#                                              # official report and plan data keep
#                                              # showing the real RTL
#
# The CADMICRO license server only has legacy VC Formal features, so the tool
# must be started with -fml_ultra (the default fml_base/fml_fv modes fail with
# LICENSE_CHECKOUT_ERROR).

set -e

MODE="${1:-batch}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
FORMAL_DIR="$ROOT/synopsys/formal"

# Signals shown in counterexample tables (override with CEX_SIGNALS="...")
CEX_SIGNALS="${CEX_SIGNALS:-reset current_state program_counter instruction \
misaligned_instruction_address illegal_instruction take_trap \
integer_file_write_enable instruction_rd_address csr_mepc}"

module load vc_formal

cd "$FORMAL_DIR"
rm -rf vcst_rtdb .vcst_rtdb

# Output files. With VCF_ASSUME_BUG4_FIXED the results use the _bug4fixed
# suffix, so the official report and plan data are never overwritten by a run
# with Bug 4 hidden.
SUFFIX=""
if [ -n "$VCF_ASSUME_BUG4_FIXED" ]; then
  SUFFIX="_bug4fixed"
fi
REPORT="property_report$SUFFIX.rpt"
PLAN_DATA="$ROOT/synopsys/plan/rvx_formal$SUFFIX.data"

echo "=============================================="
echo " RVX Core Formal Verification (VC Formal FPV)"
echo "=============================================="
if [ -n "$VCF_ASSUME_BUG4_FIXED" ]; then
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
  rm -f formal_core.rpt formal_core_uncovered.txt formal_core_total.txt
fi

# run_vc_formal.tcl always writes property_report.rpt. Keep the official one
# aside during a _bug4fixed run, and remove any stale report so a failed run
# is never mistaken for a new result.
if [ -n "$SUFFIX" ] && [ -f property_report.rpt ]; then
  mv property_report.rpt property_report.rpt.official
fi
rm -f property_report.rpt "$REPORT"

vc_static_shell -fml_ultra -f run_vc_formal.tcl > vc_formal.log 2>&1 || true

if [ -n "$SUFFIX" ]; then
  [ -f property_report.rpt ] && mv property_report.rpt "$REPORT"
  [ -f property_report.rpt.official ] && mv property_report.rpt.official property_report.rpt
fi

if [ ! -f "$REPORT" ]; then
  echo "ERROR: formal run did not complete, see $FORMAL_DIR/vc_formal.log"
  grep -E "^\[Error\]|^Error" vc_formal.log | head -5
  exit 1
fi
sed -n '/Property List/,$p' "$REPORT" | grep -E "^\s+\[ *[0-9]+\]"
echo
echo "Full report: $FORMAL_DIR/$REPORT"

# Verdi Planner user data (status of each property for synopsys/plan/rvx.hvp)
echo
python3 "$ROOT/scripts/formal_status_to_hvp.py" "$FORMAL_DIR/$REPORT" "$PLAN_DATA" \
  "$ROOT/synopsys/plan/rvx.hvp"

if [ "$MODE" = "trace" ]; then
  module load verdi
  for PROP in $VCF_TRACE_PROPS; do
    echo
    echo "=== Counterexample: $PROP"
    if [ ! -f "traces/$PROP.fsdb" ]; then
      echo "No trace saved (property not falsified?)"
      continue
    fi
    fsdb2vcd "traces/$PROP.fsdb" -o "traces/$PROP.vcd" > /dev/null 2>&1
    python3 "$ROOT/scripts/cex_table.py" "traces/$PROP.vcd" $CEX_SIGNALS
    echo "FSDB (open in Verdi): $FORMAL_DIR/traces/$PROP.fsdb"
  done
fi

if [ "$MODE" = "coverage" ]; then
  echo
  if [ ! -f formal_core_total.txt ]; then
    echo "ERROR: formal core not computed, see $FORMAL_DIR/vc_formal.log"
    exit 1
  fi
  python3 "$ROOT/scripts/formal_core_summary.py" "$FORMAL_DIR" | tee "formal_core_summary$SUFFIX.txt"
fi
