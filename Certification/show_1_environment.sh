#!/bin/bash
# Recorded step 1/5 — the environment check output of a finished run.
# Reads local data only (records/, or results/ on the head node). Nothing is executed on a cluster.
#
#   ./show_1_environment.sh                      the most recent run
#   ./show_1_environment.sh <run name | path>    a specific run, e.g. 20261223_161828
source "$(dirname "${BASH_SOURCE[0]}")/scripts/lib.sh"
use_recorded_run "${1:-}"
show_step 1_check_environment "STEP 1/5  Environment check"
