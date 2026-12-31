#!/bin/bash

set -euo pipefail

PROJECT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
HARNESS_TMP="$(mktemp -d "${TMPDIR:-/tmp}/validate-tests harness.XXXXXX")"
trap 'rm -rf "${HARNESS_TMP}"' EXIT
REPO="${HARNESS_TMP}/repo"
export RUNS="${HARNESS_TMP}/runs"
export AGENT_CONFIG_HOME="${HARNESS_TMP}/agents"

unset MAKEFLAGS MFLAGS MAKELEVEL MAKEOVERRIDES
unset TEST_FILTER TEST_PARALLEL TEST_WORKERS VALIDATE_DERIVED_DATA_PATH
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_COMMON_DIR GIT_PREFIX

HYGIENE_DIR="${AGENT_CONFIG_HOME}/skills/test-hygiene/scripts"
mkdir -p "${HYGIENE_DIR}" "${REPO}/scripts" "${REPO}/docs" "${REPO}/GitMenuBar" "${REPO}/GitMenuBarTests"
cat >"${HYGIENE_DIR}/check-swift-tests.py" <<'STUB'
import os
import sys

with open(os.environ["RUNS"], "a") as runs:
    runs.write("hygiene\n")
sys.exit(1 if os.environ.get("STUB_FAIL") == "hygiene" else 0)
STUB
cp "${PROJECT_ROOT}/Makefile" "${REPO}/"
cp "${PROJECT_ROOT}/scripts/validate-tests.sh" "${PROJECT_ROOT}/scripts/changed-swift-files.sh" "${REPO}/scripts/"

cat >"${REPO}/scripts/run-tests-xcode.sh" <<'STUB'
#!/bin/bash
echo "suite filter=${TEST_FILTER:-} data=${VALIDATE_DERIVED_DATA_PATH:-} parallel=${TEST_PARALLEL:-} workers=${TEST_WORKERS:-}" >>"${RUNS}"
[[ "${STUB_FAIL:-}" != suite ]] || exit 65
STUB
cat >"${REPO}/scripts/lint.sh" <<'STUB'
#!/bin/bash
sleep "${STUB_LINT_DELAY:-0}"
echo "lint${*:+ $*}" >>"${RUNS}"
[[ "${STUB_FAIL:-}" != lint ]] || exit 1
STUB
cat >"${REPO}/scripts/run-build.sh" <<'STUB'
#!/bin/bash
echo "build $*" >>"${RUNS}"
[[ "${STUB_FAIL:-}" != build ]] || exit 1
STUB
chmod +x "${REPO}/scripts/"*.sh

cd "${REPO}"
git init -q
git config core.hooksPath /dev/null
git config core.excludesFile /dev/null
git config commit.gpgsign false
git config user.email fixture@example.com
git config user.name Fixture
echo 'let app = 1' >GitMenuBar/App.swift
echo 'let test = 1' >GitMenuBarTests/AppTests.swift
echo guide >docs/guide.md
git add -A
git commit -qm base
BASE_SHA="$(git rev-parse HEAD)"

SUITE='suite filter= data= parallel= workers='
PASSED_TESTS=0

reset_repo() {
    git reset -q --hard "${BASE_SHA}"
    git clean -qfd
    git update-ref refs/remotes/origin/main "${BASE_SHA}"
}

expect() {
    local name="$1" runs="$2" expected="$3" status=0 output actual
    shift 3
    : >"${RUNS}"
    output="$("$@" 2>&1)" || status=$?
    actual="$(paste -sd, "${RUNS}")"
    if [[ "${actual}" != "${runs}" || "${status}" -ne "${expected}" ]]; then
        printf 'FAIL: %s: runs=[%s] status=%s\n%s\n' "${name}" "${actual}" "${status}" "${output}" >&2
        exit 1
    fi
    if [[ -z "${runs}" && "${expected}" -eq 0 && "${output}" != *SKIPPED* ]]; then
        printf 'FAIL: %s: skipped without saying so\n%s\n' "${name}" "${output}" >&2
        exit 1
    fi
    echo "PASS: ${name}"
    PASSED_TESTS=$((PASSED_TESTS + 1))
}

GATE=./scripts/validate-tests.sh

changed() {
    local runs="$1" label=runs path
    shift
    [[ -n "${runs}" ]] || label=skipped
    reset_repo
    for path in "$@"; do
        mkdir -p "$(dirname "${path}")"
        echo '# change' >>"${path}"
    done
    git add -A
    git commit -qm change
    expect "$* -> ${label}" "${runs}" 0 "${GATE}"
}

changed '' docs/guide.md
changed '' docs/deep/image.png
changed '' plans/001-sample.md
changed '' advisor-plans/001-sample.md
changed '' .agents/skills/sample/SKILL.md
changed '' .github/workflows/ci.yml
changed '' LICENSE
changed '' README.md
changed '' 'docs/Guia de ação.md'
changed '' docs/guide.md README.md LICENSE plans/001-sample.md

changed "${SUITE}" GitMenuBar/App.swift
changed "${SUITE}" GitMenuBarTests/AppTests.swift
changed "${SUITE}" GitMenuBar.xcodeproj/project.pbxproj
changed "${SUITE}" Makefile
changed "${SUITE}" scripts/other.sh
changed "${SUITE}" unknown.bin
changed "${SUITE}" LICENSE.txt
changed "${SUITE}" docs-other/file.txt
changed "${SUITE}" GitMenuBar/NOTES.md
changed "${SUITE}" 'GitMenuBar/Ação nova.swift'
changed "${SUITE}" docs/guide.md GitMenuBar/App.swift

reset_repo
expect 'no changes runs' "${SUITE}" 0 "${GATE}"

reset_repo
echo new >GitMenuBar/Untracked.swift
expect 'untracked app file runs' "${SUITE}" 0 "${GATE}"

reset_repo
echo new >docs/untracked.md
expect 'untracked doc is skipped' '' 0 "${GATE}"

reset_repo
echo change >>GitMenuBar/App.swift
expect 'unstaged app change runs' "${SUITE}" 0 "${GATE}"
git add -A
expect 'staged app change runs' "${SUITE}" 0 "${GATE}"

for path in GitMenuBar/App.swift GitMenuBarTests/AppTests.swift; do
    reset_repo
    echo change >>"${path}"
    git add "${path}"
    git restore --source=HEAD --worktree "${path}"
    echo change >>docs/guide.md
    [[ "$(git status --porcelain -- "${path}")" == "MM ${path}" ]]
    expect "${path} changed only in the index runs" "${SUITE}" 0 "${GATE}"
done

reset_repo
echo new >GitMenuBar/New.swift
git add GitMenuBar/New.swift
rm GitMenuBar/New.swift
echo change >>docs/guide.md
[[ "$(git status --porcelain -- GitMenuBar/New.swift)" == 'AD GitMenuBar/New.swift' ]]
expect 'new app file only in the index runs' "${SUITE}" 0 "${GATE}"

reset_repo
echo change >>docs/guide.md
git add docs/guide.md
expect 'staged doc is skipped' '' 0 "${GATE}"

reset_repo
echo change >>GitMenuBar/App.swift
git commit -qam app
echo change >>docs/guide.md
git commit -qam docs
expect 'app change in an earlier commit runs' "${SUITE}" 0 "${GATE}"

reset_repo
git mv GitMenuBar/App.swift docs/App.swift
git commit -qm move
expect 'app file moved into docs runs' "${SUITE}" 0 "${GATE}"

reset_repo
git rm -q GitMenuBar/App.swift
git commit -qm delete
expect 'deleted app file runs' "${SUITE}" 0 "${GATE}"

reset_repo
echo change >>docs/guide.md
git update-ref -d refs/remotes/origin/main
expect 'missing origin/main runs' "${SUITE}" 0 "${GATE}"

reset_repo
expect 'TEST_FILTER in the environment does not narrow the suite' "${SUITE}" 0 \
    env TEST_FILTER=GitMenuBarTests/One "${GATE}"
expect 'runner settings reach the suite' 'suite filter= data=/tmp/a b parallel=YES workers=2' 0 \
    env VALIDATE_DERIVED_DATA_PATH='/tmp/a b' TEST_PARALLEL=YES TEST_WORKERS=2 "${GATE}"
expect 'failing suite fails the gate' "${SUITE}" 65 env STUB_FAIL=suite "${GATE}"

mkdir "${HARNESS_TMP}/bin"
REAL_GIT="$(command -v git)"
export REAL_GIT
cat >"${HARNESS_TMP}/bin/git" <<'STUB'
#!/bin/bash
call="$1"
for arg in "$@"; do
    [[ "${arg}" != --cached ]] || call="$1 --cached"
done
[[ "${call}" != "${FAIL_GIT}" ]] || exit 128
exec "${REAL_GIT}" "$@"
STUB
chmod +x "${HARNESS_TMP}/bin/git"
for command in diff 'diff --cached' ls-files; do
    for path in docs/guide.md GitMenuBar/App.swift; do
        reset_repo
        echo change >>"${path}"
        expect "failed git ${command} with ${path} changed fails the gate" '' 128 \
            env FAIL_GIT="${command}" PATH="${HARNESS_TMP}/bin:${PATH}" "${GATE}"
    done
done

LINT_AND_BUILD='hygiene,lint,build --configuration Debug'
reset_repo
expect 'make validate runs lint, build, tests' "${LINT_AND_BUILD},${SUITE}" 0 make validate
expect 'make -j validate keeps the order' "${LINT_AND_BUILD},${SUITE}" 0 \
    env STUB_LINT_DELAY=1 make -j4 validate
expect 'make validate TEST_FILTER= does not narrow the suite' "${LINT_AND_BUILD},${SUITE}" 0 \
    make validate TEST_FILTER=GitMenuBarTests/One
expect 'make validate passes the runner settings' \
    "${LINT_AND_BUILD},suite filter= data=/tmp/a b parallel=NO workers=3" 0 \
    env VALIDATE_DERIVED_DATA_PATH='/tmp/a b' make validate TEST_PARALLEL=NO TEST_WORKERS=3
expect 'failing test-hygiene stops make validate' hygiene,lint 2 \
    env STUB_FAIL=hygiene STUB_LINT_DELAY=1 make -j4 validate
expect 'failing lint stops make validate' hygiene,lint 2 \
    env STUB_FAIL=lint STUB_LINT_DELAY=1 make -j4 validate
expect 'failing build stops make validate' "${LINT_AND_BUILD}" 2 \
    env STUB_FAIL=build STUB_LINT_DELAY=1 make -j4 validate
expect 'failing suite fails make validate' "${LINT_AND_BUILD},${SUITE}" 2 env STUB_FAIL=suite make validate
echo change >>GitMenuBar/App.swift
expect 'make agent-check lints changed files and builds, without tests' \
    'lint GitMenuBar/App.swift,build --configuration Debug' 0 make agent-check

HELP="$("${GATE}" --help)"
[[ "${HELP}" == Usage:* ]] || {
    echo 'FAIL: --help shows no usage' >&2
    exit 1
}
PASSED_TESTS=$((PASSED_TESTS + 1))

echo "All ${PASSED_TESTS} validate-tests checks passed"
