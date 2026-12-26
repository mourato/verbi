#!/bin/bash
# build-docs.sh - Builds the static DocC site into .agents/docs/api
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
# shellcheck source=scripts/lib/heavy-job.sh
source "${SCRIPT_DIR}/lib/heavy-job.sh"

if [[ "${1:-}" == "--help" || "${1:-}" == "-h" ]]; then
    echo "Usage: ./scripts/build-docs.sh"
    exit 0
fi

heavy_job_requeue "${SCRIPT_DIR}/build-docs.sh"

cd "${PROJECT_DIR}/Packages/VerbiCore"
swift package --allow-writing-to-directory "${PROJECT_DIR}/.agents/docs/api" \
    generate-documentation \
    --target VerbiCore \
    --transform-for-static-hosting \
    --output-path "${PROJECT_DIR}/.agents/docs/api"
