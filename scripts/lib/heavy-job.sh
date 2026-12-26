#!/bin/bash
# Runs heavy Swift work through the optional machine-wide heavy-job queue.
# Source it at the top level, before parsing arguments: it keeps the caller's
# original arguments so heavy_job_requeue can restart the script with them.
# Without the queue script, or when a parent already holds the lock, every
# helper runs the work directly. Works in bash 3.2 and zsh.

HEAVY_JOB_QUEUE="${AGENT_CONFIG_HOME:-$HOME/.agents}/scripts/heavy-job.sh"
HEAVY_JOB_CALLER_ARGS=("$@")

heavy_job_must_queue() {
    [[ "${AGENT_HEAVY_JOB_HELD:-}" != 1 && -x "${HEAVY_JOB_QUEUE}" ]]
}

# Usage: heavy_job_requeue <absolute path of the calling script>
# Call it before output goes to a log, so the queue's WAIT line reaches the user.
heavy_job_requeue() {
    if heavy_job_must_queue; then
        exec "${HEAVY_JOB_QUEUE}" "$1" ${HEAVY_JOB_CALLER_ARGS[@]+"${HEAVY_JOB_CALLER_ARGS[@]}"}
    fi
}

# Usage: heavy_job_run_logged <log path> <command> [args...]
# Queues one command of a longer script; only the command's output is logged.
heavy_job_run_logged() {
    local log_path="$1"
    shift
    if heavy_job_must_queue; then
        # shellcheck disable=SC2016 # the inner bash expands these, not this shell
        "${HEAVY_JOB_QUEUE}" bash -c 'log_path="$1"; shift; exec "$@" >"${log_path}" 2>&1' bash "${log_path}" "$@"
    else
        "$@" >"${log_path}" 2>&1
    fi
}

# Reads a `scope-check.sh --dry-run` plan and succeeds when it builds or tests.
heavy_job_plan_is_heavy() {
    grep -E '^\[dry-run\] (make (build|test)|\./scripts/run-tests)' >/dev/null
}
