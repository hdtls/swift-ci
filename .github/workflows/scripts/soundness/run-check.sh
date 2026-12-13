#!/bin/bash
##===----------------------------------------------------------------------===##
##
## This source file is part of the SwiftCI open source project
##
## Copyright (c) 2026 Junfeng Zhang and the SwiftCI project authors
## Licensed under Apache License v2.0
##
## See LICENSE.txt for license information
## See CONTRIBUTORS.txt for the list of SwiftCI project authors
##
## SPDX-License-Identifier: Apache-2.0
##
##===----------------------------------------------------------------------===##

##===----------------------------------------------------------------------===##
##
## This source file is part of the Swift.org open source project
##
## Copyright (c) 2026 Apple Inc. and the Swift project authors
## Licensed under Apache License v2.0 with Runtime Library Exception
##
## See https://swift.org/LICENSE.txt for license information
## See https://swift.org/CONTRIBUTORS.txt for the list of Swift project authors
##
##===----------------------------------------------------------------------===##

# Runs one soundness check, from the root of the repository under test.
#
# Arguments:
#   $1: the check identifier, as plan-checks.sh names it
#
# Environment variables:
#   SCRIPTS_DIRECTORY: the directory holding the check scripts
#   CONFIGS_DIRECTORY: the directory holding the default linter configurations
#
# The workflow inputs that the named check reads are also environment variables, and
# each case below names its own.
#
# Not `-u`: LINUX_PRE_BUILD_COMMAND is the caller's own shell, run under `bash -e`,
# and may expand variables it never set.
set -eo pipefail

check="${1:?usage: run-check.sh <check>}"
WEBROOT="https://raw.githubusercontent.com/swiftlang/github-workflows/refs/heads/main/.github/workflows"

# Runs the caller's pre-build command in this shell, so what it exports reaches the check.
# It was written for `bash -e` without `pipefail`, so a pipeline in it must be judged by its
# last stage.
run_pre_build_command() {
    set +o pipefail
    eval "${LINUX_PRE_BUILD_COMMAND:-}"
    set -o pipefail
}

# Arguments: analyze targets additional_arguments
run_docs_check() {
    local analyze="$1" targets="$2" additional_arguments="$3"
    local -a arguments=()
    if [ "${analyze}" != "true" ]; then
        arguments+=(--no-analyze)
    fi
    if [ "${targets}" != "" ]; then
        # Intentional word splitting: the input is a list of targets.
        # shellcheck disable=SC2206
        arguments+=(--doc-targets ${targets})
    fi
    # Intentional word splitting: the input is a list of arguments.
    # shellcheck disable=SC2086
    curl -fsSL "${WEBROOT}/scripts/check-docs.sh" | bash -s -- "${arguments[@]}" ${additional_arguments:-}
}

case "${check}" in
    api-breakage)
        # The repository is cloned again by `swift package diagnose-api-breaking-changes`,
        # which is why the checkout keeps its credentials.
        run_pre_build_command
        if [[ -z "${API_BREAKAGE_CHECK_BASELINE:-}" ]]; then
            git fetch "${GITHUB_SERVER_URL}/${GITHUB_REPOSITORY}" "${GITHUB_BASE_REF:?no baseline: set api_breakage_check_baseline for a trigger that is not a pull request}:pull-base-ref"
            baseline_ref='pull-base-ref'
        else
            baseline_ref="${API_BREAKAGE_CHECK_BASELINE}"
        fi
        echo "Using baseline: ${baseline_ref}"
        breakage_arguments=()
        if [[ -n "${API_BREAKAGE_CHECK_ALLOWLIST_PATH:-}" ]]; then
            breakage_arguments+=(--breakage-allowlist-path "${API_BREAKAGE_CHECK_ALLOWLIST_PATH}")
        fi
        # Intentional word splitting: the input is a list of arguments.
        # shellcheck disable=SC2086
        swift package diagnose-api-breaking-changes "${baseline_ref}" \
            "${breakage_arguments[@]}" ${API_BREAKAGE_CHECK_ADDITIONAL_ARGUMENTS:-}
        ;;
    docs)
        set -x
        run_pre_build_command
        run_docs_check "${DOCS_CHECK_ANALYZE:-}" "${DOCS_CHECK_TARGETS:-}" "${DOCS_CHECK_ADDITIONAL_ARGUMENTS:-}"
        ;;
    unacceptable-language)
        curl -fsSL "${WEBROOT}/scripts/check-unacceptable-language.sh" | bash
        ;;
    license-header)
        curl -fsSL "${WEBROOT}/scripts/check-license-header.sh" | bash
        ;;
    broken-symlink)
        curl -fsSL "${WEBROOT}/scripts/check-broken-symlinks.sh" | bash
        ;;
    format)
        curl -fsSL "${WEBROOT}/scripts/check-swift-format.sh" | bash
        ;;
    shell)
        which shellcheck || (apt -q update && apt -yq install shellcheck)
        git ls-files -z '*.sh' | xargs -0 --no-run-if-empty shellcheck
        ;;
    yaml-lint)
        which yamllint || (apt -q update && apt install -yq yamllint)
        cd "${GITHUB_WORKSPACE}"
        if [ ! -f ".yamllint.yml" ]; then
            echo "Using default yamllint config file"
            curl -fsSL -o .yamllint.yml "${WEBROOT}/configs/yamllint.yml"
        fi
        yamllint --strict --config-file .yamllint.yml .
        ;;
    python-lint)
        pip3 install flake8 flake8-import-order
        cd "${GITHUB_WORKSPACE}"
        if [ ! -f ".flake8" ]; then
            echo "Using default flake8 config file"
            curl -fsSL -o .flake8 "${WEBROOT}/configs/.flake8"
        fi
        flake8
        ;;
    *)
        echo "** ERROR: unknown soundness check '${check}'" >&2
        exit 1
        ;;
esac
