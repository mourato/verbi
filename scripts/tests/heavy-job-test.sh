#!/bin/bash

set -euo pipefail

if [ "${1:-}" = "--help" ] || [ "${1:-}" = "-h" ]; then
    cat <<'USAGE'
Usage: ./scripts/tests/heavy-job-test.sh

Description: Verify which commands enter the machine-wide heavy-job queue, using a stub queue and stub Swift tools.
USAGE
    exit 0
fi

SCRIPT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
TMP_ROOT="$(mktemp -d "${TMPDIR:-/tmp}/verbi-queue-test.XXXXXX")"
trap 'rm -rf "${TMP_ROOT}"' EXIT

fail() {
    echo "FAIL: $*" >&2
    exit 1
}

REPO="${TMP_ROOT}/repo with space"
QUEUE_LOG="${TMP_ROOT}/queue.log"
TOOL_LOG="${TMP_ROOT}/tool.log"
export QUEUE_LOG TOOL_LOG
mkdir -p "${REPO}/Verbi.xcodeproj" "${REPO}/Packages/VerbiCore" \
    "${TMP_ROOT}/bin" "${TMP_ROOT}/config/scripts" "${TMP_ROOT}/no-queue"
cp -R "${SCRIPT_ROOT}/scripts" "${REPO}/scripts"

cat > "${TMP_ROOT}/config/scripts/heavy-job.sh" <<'STUB'
#!/bin/bash
printf '%s\n' "${1##*/}" >> "${QUEUE_LOG}"
echo 'WAIT     stub queue'
status=0
AGENT_HEAVY_JOB_HELD=1 "$@" || status=$?
echo 'HEAVY_JOB_DONE wait_seconds=0 run_seconds=0' >&2
exit "${status}"
STUB
cat > "${TMP_ROOT}/bin/xcodebuild" <<'STUB'
#!/bin/bash
case "$*" in -version | --version) echo stub; exit 0 ;; esac
echo "${0##*/} held=${AGENT_HEAVY_JOB_HELD:-0} $*" >> "${TOOL_LOG}"
echo 'Executed 1 test, with 0 failures (0 unexpected) in 0.001 seconds'
exit "${TOOL_STATUS:-0}"
STUB
cp "${TMP_ROOT}/bin/xcodebuild" "${TMP_ROOT}/bin/swift"
chmod +x "${TMP_ROOT}/config/scripts/heavy-job.sh" "${TMP_ROOT}/bin/"*
cat > "${REPO}/Makefile" <<'STUB'
lint guidance-check:
	@true
build:
	@./scripts/run-build.sh
validate:
	@./scripts/validate-agent.sh --lane auto $(ARGS)
scope-check:
	@./scripts/scope-check.sh $(ARGS)
STUB

unset AGENT_HEAVY_JOB_HELD MA_AGENT_RUN_DIR VALIDATE_BASE VALIDATE_DERIVED_DATA_PATH
export PATH="${TMP_ROOT}/bin:${PATH}"
export AGENT_CONFIG_HOME="${TMP_ROOT}/config"
export MA_AGENT_LOG_DIR="${TMP_ROOT}/agent"
# Agent mode keeps logs in the fixture; no identity means nothing is signed.
export MA_AGENT_MODE=1
export MA_RELEASE_CODE_SIGN_IDENTITY='No Such Identity'
cd "${REPO}"

STATUS=0
OUTPUT=""
run() {
    : > "${QUEUE_LOG}"
    : > "${TOOL_LOG}"
    STATUS=0
    OUTPUT="$("$@" 2>&1)" || STATUS=$?
}

expect_queued() {
    local entry="$1"
    shift
    run "$@"
    [ "$(cat "${QUEUE_LOG}")" = "${entry}" ] || fail "$* queued [$(cat "${QUEUE_LOG}")], expected ${entry} once"
    grep -q 'held=1' "${TOOL_LOG}" || fail "$* never ran the tool under the lock: ${OUTPUT}"
    ! grep -q 'held=0' "${TOOL_LOG}" || fail "$* ran a tool outside the lock"
    grep -q '^WAIT ' <<< "${OUTPUT}" || fail "$* hid the WAIT line"
}

expect_direct() {
    run "$@"
    [ ! -s "${QUEUE_LOG}" ] || fail "$* entered the queue"
    ! grep -qi 'heavy.job\|^WAIT ' <<< "${OUTPUT}" || fail "$* mentioned the queue: ${OUTPUT}"
}

# Arguments, environment, and exit codes survive the restart in both shells.
for shell in bash zsh; do
    probe="${REPO}/scripts/probe-${shell}.sh"
    cat > "${probe}" <<PROBE
#!/usr/bin/env ${shell}
set -u
source "${REPO}/scripts/lib/heavy-job.sh"
while [[ \$# -gt 0 ]]; do shift; done
heavy_job_requeue "${probe}"
printf '<%s>' "\${TEST_FILTER:-}" \${HEAVY_JOB_CALLER_ARGS[@]+"\${HEAVY_JOB_CALLER_ARGS[@]}"}
exit 7
PROBE
    chmod +x "${probe}"
    TEST_FILTER='a b' run "${probe}" 'one two' '' '*'
    [ "${STATUS}" -eq 7 ] || fail "${shell}: exit code became ${STATUS}"
    [ -s "${QUEUE_LOG}" ] || fail "${shell}: probe was not queued"
    case "${OUTPUT}" in *'<a b><one two><><*>'*) ;; *) fail "${shell}: arguments changed: ${OUTPUT}" ;; esac
    run "${probe}"
    [ "${STATUS}" -eq 7 ] || fail "${shell}: no-argument restart failed: ${OUTPUT}"
done

expect_queued run-build.sh ./scripts/run-build.sh --configuration Debug
[ "${STATUS}" -eq 0 ] || fail "queued build failed: ${OUTPUT}"
grep -q '^AGENT_STATUS=PASS$' <<< "${OUTPUT}" || fail "agent output not parseable: ${OUTPUT}"
expect_queued xcodebuild-safe.sh ./scripts/xcodebuild-safe.sh -- 'FLAG=a b'
grep -Fq 'FLAG=a b' "${TOOL_LOG}" || fail "xcodebuild argument lost"
expect_queued run-tests.sh ./scripts/run-tests.sh --test 'testSomething'
expect_queued run-tests-xcode.sh ./scripts/run-tests-xcode.sh --quiet
expect_queued run-build-and-test.sh ./scripts/run-build-and-test.sh
expect_queued run-summary-benchmark.sh ./scripts/run-summary-benchmark.sh --report-only
expect_queued run-critical-coverage.sh ./scripts/run-critical-coverage.sh
TOOL_STATUS=65 run ./scripts/run-build.sh
[ "${STATUS}" -ne 0 ] || fail "a failed build passed through the queue"

# A longer script queues only its build; the log keeps only the build output.
run bash -c 'source scripts/lib/heavy-job.sh; heavy_job_run_logged "$1" xcodebuild smoke; xcodebuild after' bash "${TMP_ROOT}/smoke.log"
[ "$(cut -d' ' -f2,3 "${TOOL_LOG}")" = $'held=1 smoke\nheld=0 after' ] || fail "run_logged kept or missed the lock"
grep -q '^WAIT ' <<< "${OUTPUT}" || fail "run_logged hid the WAIT line"
! grep -q WAIT "${TMP_ROOT}/smoke.log" || fail "run_logged mixed WAIT into the log"

# Validation enters the queue only when its plan builds or tests.
git init -q -b main
git config user.email heavy-job-test@example.invalid
git config user.name heavy-job-test
printf '%s\n' .tmp .xcode-build > .gitignore
git add .
git commit -qm baseline
expect_direct make validate
echo note > NOTE.md
expect_direct ./scripts/scope-check.sh
[ "${STATUS}" -eq 0 ] || fail "light scope check failed: ${OUTPUT}"
mkdir App
echo 'let value = 1' > App/New.swift
expect_direct ./scripts/scope-check.sh --dry-run
expect_direct make validate ARGS=--dry-run
expect_queued scope-check.sh ./scripts/scope-check.sh
MA_AGENT_MODE=0 expect_queued validate-agent.sh make validate
[ "${STATUS}" -eq 0 ] || fail "queued validation failed: ${OUTPUT}"
! grep -q '^AGENT_STATUS=' <<< "${OUTPUT}" || fail "the restart changed the caller's output mode"

expect_direct ./scripts/run-build.sh --help
expect_direct make -n build
AGENT_HEAVY_JOB_HELD=1 expect_direct ./scripts/run-build.sh
AGENT_CONFIG_HOME="${TMP_ROOT}/no-queue" expect_direct ./scripts/run-build.sh
[ "${STATUS}" -eq 0 ] && [ -s "${TOOL_LOG}" ] || fail "build without the queue did not run: ${OUTPUT}"

echo "HEAVY_JOB_TEST_STATUS=PASS"
