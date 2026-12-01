#!/usr/bin/env bash
# Ownership contract of tests/stack.sh, tests/private-image.sh and the runner
# that uses them, with a fake `docker` first in PATH: a stack is changed only
# when its containers were listed and every one carries this checkout's owner
# label, only while the lock of the stack is free, the runner starts nothing
# after a cleanup that failed, and a final cleanup that fails turns a green run
# red while a red run keeps its status. The image for the checks is built,
# read and removed under the lock of the checkout. The fake docker records its
# calls; no stack is started.
#
# Usage: tests/stack-ownership.sh

set -uo pipefail
ROOT="$(dirname "$(dirname "$(realpath "$0")")")"
OWNER="$(printf '%s' "${ROOT}" | sha256sum | cut -c1-8)"
STACK="sandbox-base-e2e"
RUNNER="tests/run-e2e.sh"
REPO="sandbox-base"
PRODUCT="mwaeckerlin/sandbox-base"

PASS=0
FAIL=0
declare -a FAILED_NAMES

_pass() { PASS=$((PASS + 1)); echo "  PASS  $1"; }
_fail() { FAIL=$((FAIL + 1)); FAILED_NAMES+=("$1"); echo "  FAIL  $1: $2"; }

WORK=$(mktemp -d)
trap 'rm -rf "${WORK}"' EXIT
mkdir "${WORK}/bin" "${WORK}/state"
cat > "${WORK}/bin/docker" << 'FAKE'
#!/usr/bin/env bash
echo "$* [project=${COMPOSE_PROJECT_NAME:-}]" >> "${FAKE_DOCKER_LOG}"
# the volumes and networks of a stack: FAKE_VOLUMES and FAKE_NETWORKS name the
# listing (own, foreign, unlabelled, mixed, fail), FAKE_VOLUMES_VIA and
# FAKE_NETWORKS_VIA the filter that shows it (label, name, both)
if [[ ( "$1" == volume || "$1" == network ) && "$2" == ls ]]; then
    kind="${1^^}"
    state_variable="FAKE_${kind}S"
    via_variable="FAKE_${kind}S_VIA"
    state="${!state_variable:-}"
    via="${!via_variable:-both}"
    filter=""
    for argument in "$@"; do
        case "${argument}" in
            label=*) filter=label ;;
            name=*) filter=name ;;
        esac
    done
    if [[ "${via}" == both || "${via}" == "${filter}" ]]; then
        case "${state}" in
            fail) exit 1 ;;
            own) echo "${COMPOSE_PROJECT_NAME}_x ${FAKE_OWNER}" ;;
            foreign) echo "${COMPOSE_PROJECT_NAME}_x ffffffff" ;;
            unlabelled) echo "${COMPOSE_PROJECT_NAME}_x " ;;
            mixed) echo "${COMPOSE_PROJECT_NAME}_x ${FAKE_OWNER}"; echo "${COMPOSE_PROJECT_NAME}_y " ;;
        esac
    fi
    exit 0
fi
# compose refuses a file whose ${VARIABLE:?message} is unset or empty
if [[ "$1" == compose ]]; then
    args=("$@")
    for ((i = 0; i < ${#args[@]}; i++)); do
        [[ "${args[i]}" == -f && -f "${args[i + 1]:-}" ]] || continue
        for name in $(grep -v '^[[:space:]]*#' "${args[i + 1]}" | grep -o '\${[A-Za-z0-9_]*:?' | tr -d '${:?'); do
            if [[ -z "${!name:-}" ]]; then
                echo "required variable ${name} is missing a value" >&2
                exit 1
            fi
        done
    done
fi
if [[ "$1" == ps ]]; then
    case "${FAKE_PS}" in
        fail) exit 1 ;;
        own) echo "c1 ${FAKE_OWNER}" ;;
        foreign) echo "c1 ffffffff" ;;
        unlabelled) echo "c1 " ;;
        own_then_unlabelled) echo "c1 ${FAKE_OWNER}"; echo "c2 " ;;
    esac
fi
if [[ "$1" == compose && " $* " == *" down "* ]]; then
    case "${FAKE_DOWN:-}" in
        fail) exit 1 ;;
        after_first)
            count=$(cat "${FAKE_STATE}/down" 2> /dev/null || echo 0)
            echo $((count + 1)) > "${FAKE_STATE}/down"
            [[ ${count} -eq 0 ]] || exit 1
            ;;
    esac
fi
# a build or a start of the stack that fails
if [[ "$1" == compose && " $* " == *" build "* && "${FAKE_BUILD:-}" == fail ]]; then
    echo "failed to solve: the build of a test image failed" >&2
    exit 1
fi
if [[ "$1" == compose && " $* " == *" up "* && "${FAKE_UP:-}" == fail ]]; then
    echo "Error response from daemon: cannot start" >&2
    exit 1
fi
# the images of a stack: a listing prints an id for an image that exists
if [[ "$1 $2" == "image ls" ]]; then
    case "${FAKE_IMAGES:-present}" in
        fail) exit 1 ;;
        absent) ;;
        *) echo "0123456789ab" ;;
    esac
    exit 0
fi
if [[ "$1 $2" == "image rm" && "${FAKE_RM:-}" == fail ]]; then
    exit 1
fi
exit 0
FAKE
cat > "${WORK}/bin/sleep" << 'FAKE'
#!/usr/bin/env bash
exit 0
FAKE
chmod +x "${WORK}/bin/docker" "${WORK}/bin/sleep"
export PATH="${WORK}/bin:${PATH}"
export FAKE_DOCKER_LOG="${WORK}/docker.log"
export FAKE_STATE="${WORK}/state"
export FAKE_OWNER="${OWNER}"
export E2E_LOCK_DIR="${WORK}/locks"

# a command of the fake log that changes a stack or an image
_changed() { grep -q -E '^(compose .* (down|up|run|build|rm|kill|start|restart|exec)|image rm)' "${FAKE_DOCKER_LOG}"; }
# a command of the fake log that starts or builds something
_started() { grep -q -E '^(compose .* (up|run|build|rm|kill|start|restart|exec)|image rm)' "${FAKE_DOCKER_LOG}"; }

# _runner <listing> [<down>]: runs the runner with the fake listing, and with a
# failing compose down when <down> is fail, or from the second down on when it
# is after_first
_runner() {
    : > "${FAKE_DOCKER_LOG}"
    rm -f "${FAKE_STATE}/down"
    OUTPUT=$(cd "${ROOT}" && env -u E2E_OWNER -u E2E_IMAGE -u E2E_CLIENT_IMAGE -u E2E_SUBNET -u E2E_TRANSFER -u CHECK_OWNER \
        FAKE_PS="$1" FAKE_DOWN="${2:-}" bash "${ROOT}/${RUNNER}" 2>&1)
    STATUS=$?
}

# _helper <listing> <down> <script>: runs a script that sources tests/stack.sh
_helper() {
    : > "${FAKE_DOCKER_LOG}"
    rm -f "${FAKE_STATE}/down"
    OUTPUT=$(FAKE_PS="$1" FAKE_DOWN="$2" bash -c 'source "$1/tests/stack.sh"; stack_use "$2" x.yml; '"$3" _ "${ROOT}" "${STACK}" 2>&1)
    STATUS=$?
}

echo "==> Ownership contract: tests/stack.sh"

# the helper itself: the own stack is removed under the project of the checkout
_helper own "" stack_down
if [[ ${STATUS} -eq 0 ]] && grep -q "^compose -f x.yml down --volumes --remove-orphans \[project=${STACK}-${OWNER}\]" "${FAKE_DOCKER_LOG}" \
        && grep -q "^image rm ${PRODUCT}:e2e-${OWNER}" "${FAKE_DOCKER_LOG}"; then
    _pass "own_stack_is_removed_under_the_project_of_the_checkout"
else
    _fail "own_stack_is_removed_under_the_project_of_the_checkout" "${OUTPUT}; $(cat "${FAKE_DOCKER_LOG}")"
fi

# a stack without containers is removed when the listing succeeded
_helper empty "" stack_down
if [[ ${STATUS} -eq 0 ]] && grep -q "^compose -f x.yml down" "${FAKE_DOCKER_LOG}"; then
    _pass "stack_without_containers_is_removed_after_a_successful_listing"
else
    _fail "stack_without_containers_is_removed_after_a_successful_listing" "${OUTPUT}; $(cat "${FAKE_DOCKER_LOG}")"
fi

# a failed compose down is the result of the helper, and no image is removed
_helper own fail stack_down
if [[ ${STATUS} -ne 0 ]] && ! grep -q "^image rm" "${FAKE_DOCKER_LOG}"; then
    _pass "failed_compose_down_fails_the_cleanup"
else
    _fail "failed_compose_down_fails_the_cleanup" "${OUTPUT}; $(cat "${FAKE_DOCKER_LOG}")"
fi

# the EXIT trap of the runners: a green run with a failed final cleanup ends
# non-zero, a red run keeps its status, a green run with a clean cleanup ends zero
_helper own fail 'trap stack_exit EXIT; exit 0'
if [[ ${STATUS} -ne 0 && "${OUTPUT}" == *"the cleanup of the stack ${STACK}-${OWNER} failed"* ]]; then
    _pass "green_run_with_a_failed_final_cleanup_exits_non_zero"
else
    _fail "green_run_with_a_failed_final_cleanup_exits_non_zero" "exit ${STATUS}: ${OUTPUT}"
fi
_helper own fail 'trap stack_exit EXIT; exit 3'
if [[ ${STATUS} -eq 3 ]]; then
    _pass "red_run_keeps_its_status_when_the_final_cleanup_fails"
else
    _fail "red_run_keeps_its_status_when_the_final_cleanup_fails" "exit ${STATUS}: ${OUTPUT}"
fi
_helper own "" 'trap stack_exit EXIT; exit 0'
if [[ ${STATUS} -eq 0 ]]; then
    _pass "green_run_with_a_clean_final_cleanup_exits_zero"
else
    _fail "green_run_with_a_clean_final_cleanup_exits_zero" "exit ${STATUS}: ${OUTPUT}"
fi

# the fake docker refuses a compose file whose required variable is absent, as
# compose does, so the cases below can show that the runner defines them
COMPOSE_FILE_OF_RUNNER=$(grep -o -m 1 'tests/[a-z0-9/-]*docker-compose.yml' "${ROOT}/${RUNNER}")
: > "${FAKE_DOCKER_LOG}"
OUTPUT=$(cd "${ROOT}" && env -u E2E_OWNER -u E2E_IMAGE -u E2E_CLIENT_IMAGE -u E2E_SUBNET -u E2E_TRANSFER docker compose -f "${COMPOSE_FILE_OF_RUNNER}" down 2>&1)
if [[ $? -ne 0 && "${OUTPUT}" == *"required variable"* ]]; then
    _pass "fake_docker_refuses_a_compose_file_with_an_absent_required_variable"
else
    _fail "fake_docker_refuses_a_compose_file_with_an_absent_required_variable" "${COMPOSE_FILE_OF_RUNNER}: ${OUTPUT}"
fi

# a run starts with none of the variables the compose file requires in its
# environment: the first compose call, the removal of an old stack, has them
_runner empty
if grep -q "^compose -f ${COMPOSE_FILE_OF_RUNNER} down" "${FAKE_DOCKER_LOG}" && [[ "${OUTPUT}" != *"required variable"* ]]; then
    _pass "runner_defines_the_required_variables_before_the_first_compose_call"
else
    _fail "runner_defines_the_required_variables_before_the_first_compose_call" "exit ${STATUS}: ${OUTPUT: -300}; $(cat "${FAKE_DOCKER_LOG}")"
fi

# the images of the checkout are removed after the stack: a failed removal, or a
# failed listing, turns a green run red, a red run keeps its status, and an
# image that is absent is no error
FAKE_RM=fail _helper own "" 'trap stack_exit EXIT; exit 0'
if [[ ${STATUS} -ne 0 && "${OUTPUT}" == *"the cleanup of the stack ${STACK}-${OWNER} failed"* ]]; then
    _pass "green_run_with_a_failed_image_removal_exits_non_zero"
else
    _fail "green_run_with_a_failed_image_removal_exits_non_zero" "exit ${STATUS}: ${OUTPUT}"
fi
FAKE_RM=fail _helper own "" 'trap stack_exit EXIT; exit 3'
if [[ ${STATUS} -eq 3 ]]; then
    _pass "red_run_keeps_its_status_when_the_image_removal_fails"
else
    _fail "red_run_keeps_its_status_when_the_image_removal_fails" "exit ${STATUS}: ${OUTPUT}"
fi
FAKE_IMAGES=fail _helper own "" 'trap stack_exit EXIT; exit 0'
if [[ ${STATUS} -ne 0 && "${OUTPUT}" == *"could not be looked up"* ]] && ! grep -q "^image rm" "${FAKE_DOCKER_LOG}"; then
    _pass "green_run_with_a_failed_image_listing_exits_non_zero_and_removes_nothing"
else
    _fail "green_run_with_a_failed_image_listing_exits_non_zero_and_removes_nothing" "exit ${STATUS}: ${OUTPUT}; $(cat "${FAKE_DOCKER_LOG}")"
fi
FAKE_IMAGES=absent _helper own "" 'trap stack_exit EXIT; exit 0'
if [[ ${STATUS} -eq 0 ]] && ! grep -q "^image rm" "${FAKE_DOCKER_LOG}"; then
    _pass "green_run_with_an_absent_image_exits_zero"
else
    _fail "green_run_with_an_absent_image_exits_zero" "exit ${STATUS}: ${OUTPUT}; $(cat "${FAKE_DOCKER_LOG}")"
fi
# a stack that could not be removed keeps its images
_helper own fail stack_down
if [[ ${STATUS} -ne 0 ]] && ! grep -q "^image " "${FAKE_DOCKER_LOG}"; then
    _pass "failed_stack_removal_keeps_the_images"
else
    _fail "failed_stack_removal_keeps_the_images" "exit ${STATUS}: ${OUTPUT}; $(cat "${FAKE_DOCKER_LOG}")"
fi

# a stack without containers keeps everything when a volume or a network of its
# project is of another owner or of none, also at the end of a list, or cannot
# be listed, whether the project label or the name prefix shows it; volumes and
# networks that all carry this owner are removed with the stack
for kind in VOLUMES NETWORKS; do
    for via in label name; do
        for state in foreign unlabelled mixed fail; do
            export "FAKE_${kind}=${state}" "FAKE_${kind}_VIA=${via}"
            _helper empty "" stack_down
            unset "FAKE_${kind}" "FAKE_${kind}_VIA"
            if [[ ${STATUS} -ne 0 ]] && ! grep -q ' down ' "${FAKE_DOCKER_LOG}" && ! grep -q '^image rm' "${FAKE_DOCKER_LOG}" \
                    && [[ "${OUTPUT}" == *"another owner, or of none"* || "${OUTPUT}" == *"could not be listed"* ]]; then
                _pass "stack_without_containers_keeps_everything_when_a_${kind,,}_listing_by_${via}_is_${state}"
            else
                _fail "stack_without_containers_keeps_everything_when_a_${kind,,}_listing_by_${via}_is_${state}" "exit ${STATUS}: ${OUTPUT}; $(cat "${FAKE_DOCKER_LOG}")"
            fi
        done
    done
done
export FAKE_VOLUMES=own FAKE_NETWORKS=own
_helper empty "" stack_down
unset FAKE_VOLUMES FAKE_NETWORKS
if [[ ${STATUS} -eq 0 ]] && grep -q ' down ' "${FAKE_DOCKER_LOG}" && grep -q '^volume ls .*label=com.docker.compose.project=' "${FAKE_DOCKER_LOG}" \
        && grep -q '^network ls .*name=' "${FAKE_DOCKER_LOG}"; then
    _pass "stack_with_volumes_and_networks_of_this_owner_is_removed"
else
    _fail "stack_with_volumes_and_networks_of_this_owner_is_removed" "exit ${STATUS}: ${OUTPUT}; $(cat "${FAKE_DOCKER_LOG}")"
fi

# the runner keeps a stack it cannot list, one with a container of another
# owner, one with an unlabelled container, and one whose last container has no label
for listing in fail foreign unlabelled own_then_unlabelled; do
    _runner "${listing}"
    if [[ ${STATUS} -ne 0 ]] && ! _changed && [[ "${OUTPUT}" == *"could not be listed"* || "${OUTPUT}" == *"another owner, or of none"* ]]; then
        _pass "runner_keeps_the_stack_on_a_${listing}_listing"
    else
        _fail "runner_keeps_the_stack_on_a_${listing}_listing" "exit ${STATUS}: ${OUTPUT: -300}; $(cat "${FAKE_DOCKER_LOG}")"
    fi
done

# the cleanup at the start fails: the runner starts nothing
_runner own fail
if [[ ${STATUS} -ne 0 ]] && ! _started; then
    _pass "runner_starts_nothing_after_a_failed_cleanup"
else
    _fail "runner_starts_nothing_after_a_failed_cleanup" "exit ${STATUS}: ${OUTPUT: -300}; $(cat "${FAKE_DOCKER_LOG}")"
fi

# the cleanup at the start works and the final cleanup of the run fails: the
# runner ends non-zero and reports the cleanup
_runner own after_first
if [[ ${STATUS} -ne 0 && "${OUTPUT}" == *"the cleanup of the stack ${STACK}-${OWNER} failed"* ]]; then
    _pass "runner_reports_a_failed_final_cleanup"
else
    _fail "runner_reports_a_failed_final_cleanup" "exit ${STATUS}: ${OUTPUT: -300}; $(cat "${FAKE_DOCKER_LOG}")"
fi

# the lock of the stack is held: the runner touches nothing
mkdir -p "${E2E_LOCK_DIR}"
exec 8> "${E2E_LOCK_DIR}/${REPO}-e2e-${OWNER}-${STACK}.lock"
flock -n 8
_runner own
if [[ ${STATUS} -ne 0 ]] && ! _changed && [[ "${OUTPUT}" == *"another command of the stack ${STACK}"* ]]; then
    _pass "runner_changes_nothing_while_the_lock_is_held"
else
    _fail "runner_changes_nothing_while_the_lock_is_held" "exit ${STATUS}: ${OUTPUT: -300}; $(cat "${FAKE_DOCKER_LOG}")"
fi
exec 8>&-

echo "==> Ownership contract: tests/run-all.sh"

# a fake npm that records the groups it is asked to run
cat > "${WORK}/bin/npm" << 'FAKE'
#!/usr/bin/env bash
echo "$*" >> "${FAKE_NPM_LOG}"
if [[ -n "${FAKE_NPM_FAIL:-}" && "$*" == *"test:${FAKE_NPM_FAIL}"* ]]; then
    exit 1
fi
exit 0
FAKE
chmod +x "${WORK}/bin/npm"
export FAKE_NPM_LOG="${WORK}/npm.log"

# _run_all [argument ...]: the real CLI under a timeout, so a loop that never ends is a failure
_run_all() {
    : > "${FAKE_NPM_LOG}"
    OUTPUT=$(cd "${ROOT}" && timeout 10 bash tests/run-all.sh "$@" 2>&1)
    STATUS=$?
}

# an option without its value stops with the usage and runs no group
for option in --from --to; do
    _run_all "${option}"
    if [[ ${STATUS} -eq 2 && "${OUTPUT}" == *"${option} needs a group name"* && ! -s "${FAKE_NPM_LOG}" ]]; then
        _pass "run_all_with_${option#--}_as_the_last_argument_exits_2_and_runs_no_group"
    else
        _fail "run_all_with_${option#--}_as_the_last_argument_exits_2_and_runs_no_group" "exit ${STATUS}: ${OUTPUT}; npm: $(cat "${FAKE_NPM_LOG}")"
    fi
done
# the options with their values still select an inclusive range, in order
_run_all --from ownership --to helpers
if [[ ${STATUS} -eq 0 && "$(cat "${FAKE_NPM_LOG}")" == $'run --silent test:ownership\nrun --silent test:helpers' ]]; then
    _pass "run_all_runs_the_inclusive_range_in_order"
else
    _fail "run_all_runs_the_inclusive_range_in_order" "exit ${STATUS}: ${OUTPUT}; npm: $(cat "${FAKE_NPM_LOG}")"
fi
_run_all --list
if [[ ${STATUS} -eq 0 && "${OUTPUT}" == $'docs\ncontract\nownership\nhelpers\ne2e' && ! -s "${FAKE_NPM_LOG}" ]]; then
    _pass "run_all_lists_the_groups_without_running_one"
else
    _fail "run_all_lists_the_groups_without_running_one" "exit ${STATUS}: ${OUTPUT}"
fi

# a group that fails does not stop the groups after it, and the run ends red;
# when every group is green, the run ends green
GROUPS_ALL=$'run --silent test:docs\nrun --silent test:contract\nrun --silent test:ownership\nrun --silent test:helpers\nrun --silent test:e2e'
for failing in contract e2e; do
    FAKE_NPM_FAIL="${failing}" _run_all
    if [[ ${STATUS} -eq 1 && "$(cat "${FAKE_NPM_LOG}")" == "${GROUPS_ALL}" && "${OUTPUT}" == *"red: test:${failing}"* ]]; then
        _pass "run_all_runs_every_group_after_a_failed_${failing}_group_and_ends_red"
    else
        _fail "run_all_runs_every_group_after_a_failed_${failing}_group_and_ends_red" "exit ${STATUS}: ${OUTPUT}; npm: $(cat "${FAKE_NPM_LOG}")"
    fi
done
_run_all
if [[ ${STATUS} -eq 0 && "$(cat "${FAKE_NPM_LOG}")" == "${GROUPS_ALL}" && "${OUTPUT}" == *"every group from docs to e2e green"* ]]; then
    _pass "run_all_ends_green_when_every_group_is_green"
else
    _fail "run_all_ends_green_when_every_group_is_green" "exit ${STATUS}: ${OUTPUT}; npm: $(cat "${FAKE_NPM_LOG}")"
fi

echo "==> Ownership contract: the stack runner stops where the stack does not build or start"

# no test starts when the images of the stack do not build, or when the stack
# does not start; the run is red, and only the stack and the images of this
# checkout are removed
for failure in BUILD UP; do
    if [[ "${failure}" == BUILD ]]; then
        FAKE_BUILD=fail _runner own
    else
        FAKE_UP=fail _runner own
    fi
    started=$(grep -c -E '^compose .* (run) ' "${FAKE_DOCKER_LOG}")
    foreign=$(grep -E '^image rm ' "${FAKE_DOCKER_LOG}" | grep -c -v -E ":(e2e-)?${OWNER}( |\$)")
    if [[ ${STATUS} -ne 0 && "${OUTPUT}" == *"no test runs"* && ${started} -eq 0 && ${foreign} -eq 0 ]] \
            && grep -q "^compose .* down " "${FAKE_DOCKER_LOG}"; then
        _pass "runner_starts_no_test_when_the_stack_${failure,,}_fails_and_removes_only_its_own"
    else
        _fail "runner_starts_no_test_when_the_stack_${failure,,}_fails_and_removes_only_its_own" "exit ${STATUS}: ${OUTPUT: -300}; $(cat "${FAKE_DOCKER_LOG}")"
    fi
done

echo "==> Ownership contract: tests/private-image.sh"

# _private <down-less script>: runs a script that sources tests/private-image.sh
_private() {
    : > "${FAKE_DOCKER_LOG}"
    OUTPUT=$(FAKE_RM="$1" PRIVATE_LOCK_WAIT=1 bash -c 'source "$1/tests/private-image.sh"; trap private_exit EXIT; '"$2" _ "${ROOT}" "${PRODUCT}" 2>&1)
    STATUS=$?
}

# the image is built under the tag of the checkout with the override file, and
# removed again
_private "" 'private_image "$2" || exit 1; echo "${TESTED}"; exit 0'
if [[ ${STATUS} -eq 0 && "${OUTPUT}" == *"${PRODUCT}:check-${OWNER}" ]] \
        && grep -q "^compose -f ${ROOT}/docker-compose.y.*ml -f ${ROOT}/tests/check-image.yml build --quiet" "${FAKE_DOCKER_LOG}" \
        && grep -q "^image rm ${PRODUCT}:check-${OWNER}" "${FAKE_DOCKER_LOG}"; then
    _pass "image_for_the_checks_is_built_under_the_tag_of_the_checkout_and_removed"
else
    _fail "image_for_the_checks_is_built_under_the_tag_of_the_checkout_and_removed" "exit ${STATUS}: ${OUTPUT}; $(cat "${FAKE_DOCKER_LOG}")"
fi

# a failed removal turns a green script red, and a red script keeps its status
_private fail 'private_image "$2" || exit 1; exit 0'
if [[ ${STATUS} -ne 0 && "${OUTPUT}" == *"could not be removed"* ]]; then
    _pass "failed_removal_of_the_check_image_fails_a_green_script"
else
    _fail "failed_removal_of_the_check_image_fails_a_green_script" "exit ${STATUS}: ${OUTPUT}"
fi
_private fail 'private_image "$2" || exit 1; exit 3'
if [[ ${STATUS} -eq 3 ]]; then
    _pass "failed_removal_of_the_check_image_keeps_the_status_of_a_red_script"
else
    _fail "failed_removal_of_the_check_image_keeps_the_status_of_a_red_script" "exit ${STATUS}: ${OUTPUT}"
fi

# the lock of the check images is held by another script of the checkout: the
# script neither builds nor reads nor removes
mkdir -p "${E2E_LOCK_DIR}"
exec 8> "${E2E_LOCK_DIR}/${REPO}-check-${OWNER}.lock"
flock -n 8
_private "" 'private_image "$2" || exit 1; exit 0'
if [[ ${STATUS} -ne 0 && "${OUTPUT}" == *"holds the lock"* ]] && ! _changed; then
    _pass "check_image_is_not_built_while_another_script_holds_the_lock"
else
    _fail "check_image_is_not_built_while_another_script_holds_the_lock" "exit ${STATUS}: ${OUTPUT}; $(cat "${FAKE_DOCKER_LOG}")"
fi
exec 8>&-

echo ""
echo "==> Ownership contract results: ${PASS} passed, ${FAIL} failed"
if [[ ${FAIL} -gt 0 ]]; then
    echo "==> Failed contracts: ${FAILED_NAMES[*]}"
    exit 1
fi
