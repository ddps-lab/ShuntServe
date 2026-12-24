#!/bin/bash
# Show the result of a finished run in the same format as 5_report.sh, computed again from its measurements.
# Reads local data only (records/, or results/ on the head node). Nothing is written to the run directory.
#
#   ./show_result.sh                      the most recent run
#   ./show_result.sh <run name | path>    a specific run, e.g. 20261223_161828
source "$(dirname "${BASH_SOURCE[0]}")/scripts/lib.sh"
use_recorded_run "${1:-}"

title="STEP 5/5  Report"
step_header "$title"
"$PY" -u "$CERT_DIR/scripts/report.py" --run-dir "$RUN_DIR" --print-only 2>&1
rc=${PIPESTATUS[0]}
if [ "$rc" -ne 0 ]; then
    echo
    echo "FAILED: $title (exit code $rc). Log: $RUN_DIR/logs/5_report.log"
fi
exit "$rc"
