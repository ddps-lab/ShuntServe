#!/bin/bash
# Download a run from S3 into records/ (run on your own machine).
# Not part of the evaluation procedure.
#
#   ./records/fetch_s3.sh                the most recent run in S3
#   ./records/fetch_s3.sh <run name>     a specific run, e.g. 20261223_161828
#   ./records/fetch_s3.sh --list         list the runs in S3
#
# The run is stored as records/<run name>/ with the same layout as in S3. Files that are already
# there with the same size are not downloaded again, so it can be re-run.
# RECORDS_S3 changes the bucket. The AWS profile is AWS_PROFILE if set, else awscli_profile in
# IaC/terraform.tfvars.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
RECORDS_S3="${RECORDS_S3:-s3://shuntserve-certification-swstarlab}"
TFVARS="$HERE/../IaC/terraform.tfvars"
if [ -z "${AWS_PROFILE:-}" ] && [ -f "$TFVARS" ]; then
    profile="$(sed -n 's/^[[:space:]]*awscli_profile[[:space:]]*=[[:space:]]*"\([^"]*\)".*/\1/p' "$TFVARS" | head -1)"
    if [ -n "$profile" ]; then export AWS_PROFILE="$profile"; fi
fi

runs_in_s3() {   # run names (<date>_<time>) in the bucket, oldest first
    aws s3 ls "$RECORDS_S3/" | sed -n 's|.*PRE \([0-9]\{8\}_[0-9]\{6\}\)/$|\1|p' | sort
}

RUN="${1:-}"
if [ "$RUN" = "--list" ]; then
    runs_in_s3
    exit 0
fi
if [ -z "$RUN" ]; then
    RUN="$(runs_in_s3 | tail -1)"
    if [ -z "$RUN" ]; then
        echo "No runs found in $RECORDS_S3"
        exit 1
    fi
fi
if ! aws s3 ls "$RECORDS_S3/$RUN/" >/dev/null 2>&1; then
    echo "Run $RUN was not found in $RECORDS_S3 (or the bucket could not be reached). Runs there:"
    runs_in_s3 | sed 's/^/  /'
    exit 1
fi

echo "Downloading $RECORDS_S3/$RUN → records/$RUN"
aws s3 sync "$RECORDS_S3/$RUN/" "$HERE/$RUN/" --size-only --only-show-errors

echo "Done: $(find "$HERE/$RUN" -type f | wc -l | tr -d ' ') files, $(du -sh "$HERE/$RUN" | cut -f1)"
if [[ "$RUN" =~ ^[0-9]{8}_[0-9]{6}$ ]]; then
    for f in config.json placement/predicted_vllm.json placement/predicted_shuntserve.json \
             measured/offline_vllm.json measured/offline_shuntserve.json report.md; do
        [ -f "$HERE/$RUN/$f" ] || echo "  warning: $f is missing"
    done
    echo "Show it with: ./show_all.sh $RUN   (or ./show_1_environment.sh ... ./show_5_report.sh, ./show_result.sh)"
fi
