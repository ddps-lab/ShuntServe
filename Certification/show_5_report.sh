#!/bin/bash
# Recorded step 5/5 — the report output of a finished run.
# Reads local data only (records/, or results/ on the head node). Nothing is executed on a cluster.
#
#   ./show_5_report.sh                      the most recent run
#   ./show_5_report.sh <run name | path>    a specific run, e.g. 20261223_161828
source "$(dirname "${BASH_SOURCE[0]}")/scripts/lib.sh"
use_recorded_run "${1:-}"
show_step 5_report "STEP 5/5  Report"
