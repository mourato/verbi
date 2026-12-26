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
TMP_ROOT="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/verbi-queue-test.XXXXXX")" && pwd -P)"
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
    "${TMP_ROOT}/bin" "${TMP_ROOT}/config dir/scripts" "${TMP_ROOT}/no-queue"
cp -R "${SCRIPT_ROOT}/scripts" "${REPO}/scripts"

cat > "${TMP_ROOT}/config dir/scripts/heavy-job.sh" <<'STUB'
#!/bin/bash
printf '%s\n' "${1##*/}" >> "${QUEUE_LOG}"
echo 'WAIT     stub queue'
[ -z "${EVENTS:-}" ] || app-event wait
[ "${STUB_CANCEL_WAIT:-0}" = 0 ] || exit 130
status=0
AGENT_HEAVY_JOB_HELD=1 "$@" || status=$?
echo 'HEAVY_JOB_DONE wait_seconds=0 run_seconds=0' >&2
exit "${status}"
STUB
cat > "${TMP_ROOT}/bin/xcodebuild" <<'STUB'
#!/bin/bash
case "$*" in -version | --version) echo stub; exit 0 ;; esac
echo "${0##*/} held=${AGENT_HEAVY_JOB_HELD:-0} $*" >> "${TOOL_LOG}"
case "$*" in
    *-resolvePackageDependencies*) ;;
    *) [ -z "${EVENTS:-}" ] || { app-event build; make-app; } ;;
esac
echo 'Executed 1 test, with 0 failures (0 unexpected) in 0.001 seconds'
exit "${TOOL_STATUS:-0}"
STUB
cp "${TMP_ROOT}/bin/xcodebuild" "${TMP_ROOT}/bin/swift"
chmod +x "${TMP_ROOT}/config dir/scripts/heavy-job.sh" "${TMP_ROOT}/bin/"*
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
export AGENT_CONFIG_HOME="${TMP_ROOT}/config dir"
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
expect_queued build-docs.sh ./scripts/build-docs.sh
[ "${STATUS}" -eq 0 ] || fail "docs build failed: ${OUTPUT}"
AGENT_HEAVY_JOB_HELD=1 expect_direct ./scripts/build-docs.sh
grep -Fq ./scripts/build-docs.sh <<< "$(make -C "${SCRIPT_ROOT}" -n docs)" || fail "make docs skips build-docs.sh"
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
mkdir "${TMP_ROOT}/scope-tmp"
TMPDIR="${TMP_ROOT}/scope-tmp" expect_queued scope-check.sh ./scripts/scope-check.sh
[ -z "$(find "${TMP_ROOT}/scope-tmp" -name 'ma-scope-check*')" ] || fail "scope-check left temporary files"
MA_AGENT_MODE=0 expect_queued validate-agent.sh make validate
[ "${STATUS}" -eq 0 ] || fail "queued validation failed: ${OUTPUT}"
! grep -q '^AGENT_STATUS=' <<< "${OUTPUT}" || fail "the restart changed the caller's output mode"

expect_direct ./scripts/run-build.sh --help
expect_direct make -n build
AGENT_HEAVY_JOB_HELD=1 expect_direct ./scripts/run-build.sh
AGENT_CONFIG_HOME="${TMP_ROOT}/no-queue" expect_direct ./scripts/run-build.sh
[ "${STATUS}" -eq 0 ] && [ -s "${TOOL_LOG}" ] || fail "build without the queue did not run: ${OUTPUT}"

# The app stays open while the build waits, and closes only when it must.
# Every system command that could reach a real app is a stub.
APP="${REPO}/.xcode-build/Build/Products/Debug/Verbi.app"
APP_BINARY="${APP}/Contents/MacOS/Verbi"
APP_PID_FILE="${TMP_ROOT}/app.pid"
APP_STUBS="${TMP_ROOT}/app-bin"
export APP APP_BINARY APP_PID_FILE REPO SCRIPT_ROOT
mkdir -p "${APP_STUBS}" "${REPO}/Config"
cp "${SCRIPT_ROOT}/Config/AppIdentity.plist" "${REPO}/Config/"
cat > "${APP_STUBS}/app-event" <<'STUB'
#!/bin/bash
app=closed; folder=missing
kill -0 "$(cat "${APP_PID_FILE}")" 2>/dev/null && app=open
[ -e "${REPO}/.xcode-build/keep" ] && folder=kept
echo "$1 app=${app} folder=${folder} held=${AGENT_HEAVY_JOB_HELD:-0}" >> "${EVENTS}"
STUB
cat > "${APP_STUBS}/make-app" <<'STUB'
#!/bin/bash
mkdir -p "${APP_BINARY%/*}"
if [ ! -e "${APP_BINARY}" ]; then
    # macOS kills a copied system binary until the copy is signed again.
    cp /bin/sleep "${APP_BINARY}"
    /usr/bin/codesign --force --sign - "${APP_BINARY}" 2>/dev/null
fi
id="$(/usr/bin/plutil -extract development.bundleIdentifier raw -o - "${REPO}/Config/AppIdentity.plist")"
/usr/bin/plutil -create xml1 "${APP}/Contents/Info.plist"
/usr/bin/plutil -insert CFBundleIdentifier -string "${id}" "${APP}/Contents/Info.plist"
STUB
cat > "${APP_STUBS}/pgrep" <<'STUB'
#!/bin/bash
cat "${APP_PID_FILE}"
STUB
cat > "${APP_STUBS}/osascript" <<'STUB'
#!/bin/bash
app-event quit
kill "$(cat "${APP_PID_FILE}")"
STUB
cat > "${APP_STUBS}/open" <<'STUB'
#!/bin/bash
app-event open
"${APP_BINARY}" 60 >/dev/null 2>&1 &
echo $! > "${APP_PID_FILE}"
STUB
printf '#!/bin/bash\nexit 0\n' > "${APP_STUBS}/codesign"
chmod +x "${APP_STUBS}/"*
trap 'kill "$(cat "${APP_PID_FILE}" 2>/dev/null)" 2>/dev/null || true; rm -rf "${TMP_ROOT}"' EXIT

# Usage: run_app_build <expected events> [options...]
run_app_build() {
    local expected="$1"
    shift
    kill "$(cat "${APP_PID_FILE}" 2>/dev/null)" 2>/dev/null || true
    export EVENTS="${TMP_ROOT}/events"
    rm -rf "${REPO}/.xcode-build"
    PATH="${APP_STUBS}:${PATH}" make-app
    touch "${REPO}/.xcode-build/keep"
    "${APP_BINARY}" 60 >/dev/null 2>&1 &
    echo $! > "${APP_PID_FILE}"
    : > "${EVENTS}"
    PATH="${APP_STUBS}:${PATH}" run ./scripts/build-and-run.sh --no-interactive "$@"
    [ "$(cat "${EVENTS}")" = "${expected}" ] || fail "build-and-run $*: got [$(cat "${EVENTS}")], expected [${expected}]: ${OUTPUT}"
}

run_app_build 'wait app=open folder=kept held=0
build app=open folder=kept held=1
quit app=open folder=kept held=0
open app=closed folder=kept held=0' --configuration Debug
[ "${STATUS}" -eq 0 ] || fail "Debug build and run failed: ${OUTPUT}"
run_app_build 'wait app=open folder=kept held=0
quit app=open folder=kept held=1
build app=closed folder=missing held=1
open app=closed folder=missing held=0' --configuration Debug --clean
[ "${STATUS}" -eq 0 ] || fail "clean Debug build and run failed: ${OUTPUT}"
[ "$(cat "${QUEUE_LOG}")" = build-and-run.sh ] || fail "clean build took the lock more than once"
AGENT_CONFIG_HOME="${TMP_ROOT}/no-queue" run_app_build 'quit app=open folder=kept held=0
build app=closed folder=missing held=0
open app=closed folder=missing held=0' --configuration Debug --clean

for options in '--configuration Debug' '--configuration Debug --clean'; do
    # shellcheck disable=SC2086 # options are separate words
    STUB_CANCEL_WAIT=1 run_app_build 'wait app=open folder=kept held=0' ${options}
    [ "${STATUS}" -ne 0 ] || fail "a cancelled wait reported success"
done

# If only the launcher was killed, its queued half must not touch the app later.
sleep 0 &
gone=$!
wait "${gone}"
run_app_build '' --configuration Debug --locked-clean-build "${gone}"
[ "${STATUS}" -ne 0 ] || fail "an abandoned clean build went on"

# Release --clean follows the same order and signs outside the lock. The empty
# applications folder and the missing dSYM stop it before any installation.
mkdir "${TMP_ROOT}/Applications"
MA_RELEASE_SIGNING_MODE=adhoc run_app_build 'wait app=open folder=kept held=0
quit app=open folder=kept held=1
build app=closed folder=missing held=1' --configuration Release --clean --applications-dir "${TMP_ROOT}/Applications"
[ "$(cat "${QUEUE_LOG}")" = build-and-run.sh ] || fail "clean Release build took the lock more than once"
[ -z "$(ls "${TMP_ROOT}/Applications")" ] || fail "the Release test installed an app"
MA_RELEASE_SIGNING_MODE=adhoc STUB_CANCEL_WAIT=1 run_app_build 'wait app=open folder=kept held=0' \
    --configuration Release --clean --applications-dir "${TMP_ROOT}/Applications"

MA_RELEASE_SIGNING_MODE=invalid run_app_build '' \
    --configuration Release --clean --applications-dir "${TMP_ROOT}/Applications"

echo "HEAVY_JOB_TEST_STATUS=PASS"
