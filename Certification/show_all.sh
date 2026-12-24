#!/bin/bash
# Show the output of a finished run, steps 1 to 5 in order (the counterpart of run_all.sh).
# Reads local data only (records/, or results/ on the head node). Nothing is executed on a cluster.
#
#   ./show_all.sh                      the most recent run
#   ./show_all.sh <run name | path>    a specific run, e.g. 20261223_161828
source "$(dirname "${BASH_SOURCE[0]}")/scripts/lib.sh"
use_recorded_run "${1:-}"
for script in show_1_environment show_2_optimize show_3_benchmark_vllm show_4_benchmark_shuntserve show_5_report; do
    "$CERT_DIR/$script.sh" "$RUN_DIR" || exit $?
done
