#!/bin/bash
# Recorded step 2/5 — the model placement output of a finished run.
# Reads local data only (records/, or results/ on the head node). Nothing is executed on a cluster.
#
#   ./show_2_optimize.sh                      the most recent run
#   ./show_2_optimize.sh <run name | path>    a specific run, e.g. 20261223_161828
source "$(dirname "${BASH_SOURCE[0]}")/scripts/lib.sh"
use_recorded_run "${1:-}"
show_step 2_optimize "STEP 2/5  Model placement (ShuntServe optimizer and vLLM baseline)"
