#!/bin/bash
# Recorded step 3/5 — the baseline (vLLM) benchmark output of a finished run.
# Reads local data only (records/, or results/ on the head node). Nothing is executed on a cluster.
#
#   ./show_3_benchmark_vllm.sh                      the most recent run
#   ./show_3_benchmark_vllm.sh <run name | path>    a specific run, e.g. 20261223_161828
source "$(dirname "${BASH_SOURCE[0]}")/scripts/lib.sh"
use_recorded_run "${1:-}"
show_step 3_benchmark_vllm "STEP 3/5  Benchmark — baseline (vLLM, homogeneous pipelines)"
