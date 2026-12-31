#!/bin/bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"

usage() {
    cat <<'USAGE'
Usage: ./scripts/validate-tests.sh [--help]

Test step of `make validate`. Looks at everything changed since the merge-base
with origin/main: commits, staged, unstaged, and untracked files.

  Skipped     Every changed path is in docs/, plans/, advisor-plans/, .agents/,
              or .github/, or is LICENSE or a root-level .md file.
  Full suite  Any other path, no changes at all, or no merge-base.

Git-ignored files do not count as changes.

TEST_FILTER is ignored: the gate never runs part of the suite.
VALIDATE_DERIVED_DATA_PATH, TEST_PARALLEL, and TEST_WORKERS reach
scripts/run-tests-xcode.sh. Without a merge-base the full suite
runs; if listing the changes fails, the gate fails.
USAGE
}

info() { printf 'validate-tests: %s\n' "$*"; }

is_skippable() {
    case "$1" in
        docs/* | plans/* | advisor-plans/* | .agents/* | .github/* | LICENSE) return 0 ;;
        */*) return 1 ;;
        *.md) return 0 ;;
        *) return 1 ;;
    esac
}

case "${1:-}" in
    "") ;;
    -h | --help)
        usage
        exit 0
        ;;
    *)
        printf 'validate-tests: unknown argument: %s\n' "$1" >&2
        exit 2
        ;;
esac

cd "${PROJECT_ROOT}"

run_tests=0
if BASE="$(git merge-base origin/main HEAD 2>/dev/null)"; then
    paths_file="$(mktemp "${TMPDIR:-/tmp}/validate-tests.XXXXXX")"
    trap 'rm -f "${paths_file}"' EXIT
    git diff --name-only --no-renames -z "${BASE}" -- >"${paths_file}"
    git diff --cached --name-only --no-renames -z "${BASE}" -- >>"${paths_file}"
    git ls-files --others --exclude-standard -z >>"${paths_file}"

    if [[ ! -s "${paths_file}" ]]; then
        info "no changes since origin/main"
        run_tests=1
    fi
    while IFS= read -r -d '' path; do
        if ! is_skippable "${path}"; then
            info "tests needed by ${path}"
            run_tests=1
            break
        fi
    done <"${paths_file}"
else
    info "no merge-base with origin/main"
    run_tests=1
fi

if [[ "${run_tests}" -eq 0 ]]; then
    info "SKIPPED: only documentation or non-app paths changed"
    exit 0
fi

info "running the full suite"
env -u TEST_FILTER "${SCRIPT_DIR}/run-tests-xcode.sh"
