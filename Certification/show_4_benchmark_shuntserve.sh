#!/bin/bash
# Recorded step 4/5 — the ShuntServe benchmark output of a finished run.
# Reads local data only (records/, or results/ on the head node). Nothing is executed on a cluster.
#
#   ./show_4_benchmark_shuntserve.sh                      the most recent run
#   ./show_4_benchmark_shuntserve.sh <run name | path>    a specific run, e.g. 20261223_161828
source "$(dirname "${BASH_SOURCE[0]}")/scripts/lib.sh"
use_recorded_run "${1:-}"
show_step 4_benchmark_shuntserve "STEP 4/5  Benchmark — ShuntServe (heterogeneous pipelines)"
