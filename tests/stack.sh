# Sourced by the runners of tests/: every compose stack of a runner belongs to
# the checkout. Its project name carries the hash of the path of the checkout,
# the image under test carries it as its tag (the build of
# tests/e2e/docker-compose.yml gives it that tag alone), each container carries
# it as the label sandbox-base.e2e-owner and the run of the machine queue as
# claude.machine-run, one command of a stack runs at
# a time under its flock, and a stack is removed only after its containers were
# listed and every one of them carries this checkout; a listing that fails keeps
# the stack.

SANDBOX_BASE_ROOT="$(dirname "$(dirname "$(realpath "${BASH_SOURCE[0]}")")")"
E2E_OWNER="$(printf '%s' "${SANDBOX_BASE_ROOT}" | sha256sum | cut -c1-8)"
export E2E_OWNER
# the image of tests/e2e/docker-compose.yml, one per checkout
STACK_IMAGES=("mwaeckerlin/sandbox-base:e2e-${E2E_OWNER}" "sandbox-base-e2e-client:${E2E_OWNER}")

# stack_use <name> <compose file>: the project of the stack <name> of this
# checkout, under its lock, held until the runner ends
stack_use() {
    STACK_FILE="$2"
    export COMPOSE_PROJECT_NAME="$1-${E2E_OWNER}"
    local lock="${E2E_LOCK_DIR:-${TMPDIR:-/tmp}}/sandbox-base-e2e-${E2E_OWNER}-$1.lock"
    mkdir -p "$(dirname "${lock}")"
    exec 9> "${lock}"
    if ! flock -n 9; then
        echo "FAIL  another command of the stack $1 of this checkout runs"
        exit 1
    fi
}

# stack_owned: the containers of the stack were listed, and each one carries
# the owner label of this checkout
stack_owned() {
    local listing line
    if ! listing=$(docker ps -a --filter "label=com.docker.compose.project=${COMPOSE_PROJECT_NAME}" --format '{{.ID}} {{.Label "sandbox-base.e2e-owner"}}'); then
        echo "the containers of the stack ${COMPOSE_PROJECT_NAME} could not be listed, so the stack stays" >&2
        return 1
    fi
    while IFS= read -r line; do
        [[ -z "${line}" ]] && continue
        if [[ "${line}" != *" "* || "${line#* }" != "${E2E_OWNER}" ]]; then
            echo "the stack ${COMPOSE_PROJECT_NAME} holds a container of another owner, or of none, and stays" >&2
            return 1
        fi
    done <<< "${listing}"
}

# stack_images_down: removes the images of STACK_IMAGES that exist; an image is
# absent only when the listing succeeded and printed nothing, so a failed
# listing and a failed removal both fail
stack_images_down() {
    local image listing
    for image in "${STACK_IMAGES[@]}"; do
        if ! listing=$(docker image ls --quiet --filter "reference=${image}"); then
            echo "the image ${image} could not be looked up, so it stays" >&2
            return 1
        fi
        if [[ -n "${listing}" ]]; then
            docker image rm "${image}" > /dev/null || return 1
        fi
    done
    return 0
}

# stack_down: removes the stack of STACK_FILE with its volumes and then the
# images of this checkout, when the stack is this checkout's; a failed stack
# removal keeps the images, and a failed removal of the stack or of an image is
# the result
stack_down() {
    stack_owned || return 1
    docker compose -f "${STACK_FILE}" down --volumes --remove-orphans || return 1
    stack_images_down
}

# stack_exit: the EXIT trap of a runner; it removes the stack, a failed cleanup
# turns a green run red, and a red run keeps its status
stack_exit() {
    local status=$?
    trap - EXIT
    if ! stack_down; then
        echo "FAIL  the cleanup of the stack ${COMPOSE_PROJECT_NAME} failed" >&2
        [[ ${status} -ne 0 ]] || status=1
    fi
    exit "${status}"
}
