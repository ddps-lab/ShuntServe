# Shared by the step scripts and the prepare/ scripts (sourced, not executed).
#
# Evaluation steps write into one run directory, results/<start time>/.
# Step 1 starts a new run directory; later steps continue in the most recent one.
# Preparation scripts (prepare/) write into results/prepare/ and never touch a run directory.

set -uo pipefail

CERT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
RESULTS_DIR="$CERT_DIR/results"
CONFIG_FILE="${CERT_CONFIG:-$CERT_DIR/config.json}"
PY="${PYTHON:-python3}"

# A new run directory keeps a copy of the config it was started with, so its report
# can be produced again later with the same evaluation conditions.
start_new_run() {
    if [ ! -f "$CONFIG_FILE" ]; then
        echo "$CONFIG_FILE not found. Copy config.json.example to config.json and fill it in (see the README)."
        exit 2
    fi
    RUN_DIR="$RESULTS_DIR/$(date +%Y%m%d_%H%M%S)"
    mkdir -p "$RUN_DIR/logs"
    cp "$CONFIG_FILE" "$RUN_DIR/config.json"
    ln -sfn "$(basename "$RUN_DIR")" "$RESULTS_DIR/latest"
}

use_latest_run() {
    if [ ! -d "$RESULTS_DIR/latest" ]; then
        echo "No run directory yet. Start with ./1_check_environment.sh (or ./run_all.sh)."
        exit 2
    fi
    RUN_DIR="$(cd "$RESULTS_DIR/latest" && pwd -P)"
    mkdir -p "$RUN_DIR/logs"
}

# For steps that need nothing from earlier steps: continue the latest run, or start one.
use_latest_or_new_run() {
    if [ -d "$RESULTS_DIR/latest" ]; then use_latest_run; else start_new_run; fi
}

use_prepare_dir() {
    RUN_DIR="$RESULTS_DIR/prepare"
    mkdir -p "$RUN_DIR/logs"
}

step_header() {
    echo
    echo "################################################################################"
    echo "# $1"
    echo "# $(date '+%Y-%m-%d %H:%M:%S')   run directory: $RUN_DIR"
    echo "################################################################################"
}

# run_step <log name> <title> <python script> [args...]
# Shows the output on screen and saves it to <run dir>/logs/<log name>.log.
run_step() {
    local name="$1" title="$2" script="$3"; shift 3
    local log="$RUN_DIR/logs/${name}.log"
    step_header "$title"
    "$PY" -u "$CERT_DIR/scripts/$script" "$@" 2>&1 | tee "$log"
    local rc=${PIPESTATUS[0]}
    if [ "$rc" -ne 0 ]; then
        echo
        echo "FAILED: $title (exit code $rc). Log: $log"
    fi
    return "$rc"
}

# ─── Recorded runs (the show_* scripts) ──────────────────────────────
# The show_* scripts print what a finished run printed. They read local data only:
# a run in records/ (put there by records/fetch.sh or records/fetch_s3.sh), or a run in
# results/ (on the head node, right after it ran).

RECORDS_DIR="$CERT_DIR/records"

# use_recorded_run [run name | path]
# Sets RUN_DIR and RUN_NAME. Without an argument: the most recent run in records/ and results/.
use_recorded_run() {
    local target="${1:-}"
    if [ -z "$target" ]; then
        target="$(ls -1d "$RECORDS_DIR"/*/ "$RESULTS_DIR"/*/ 2>/dev/null | sed 's|/$||' \
            | grep -E '/[0-9]{8}_[0-9]{6}$' | awk -F/ '{print $NF "\t" $0}' | sort | tail -1 | cut -f2)"
        if [ -z "$target" ]; then
            echo "No run found in $RECORDS_DIR or $RESULTS_DIR."
            echo "Fetch one first: ./records/fetch_s3.sh (from S3) or ./records/fetch.sh <head address> (from the head node)."
            exit 2
        fi
    elif [ ! -d "$target" ]; then
        if [ -d "$RECORDS_DIR/$target" ]; then
            target="$RECORDS_DIR/$target"
        elif [ -d "$RESULTS_DIR/$target" ]; then
            target="$RESULTS_DIR/$target"
        else
            echo "Run not found: $target (looked in $RECORDS_DIR and $RESULTS_DIR)."
            echo "Fetch it first: ./records/fetch_s3.sh $target"
            exit 2
        fi
    fi
    RUN_DIR="$(cd "$target" && pwd -P)"
    RUN_NAME="$(basename "$RUN_DIR")"
}

# show_step <log name> <title>
# Prints what that step printed on screen in the run (<run dir>/logs/<log name>.log).
show_step() {
    local log="$RUN_DIR/logs/$1.log"
    step_header "$2"
    if [ ! -f "$log" ]; then
        echo "This run has no output for this step ($log)."
        return 2
    fi
    cat "$log"
}
