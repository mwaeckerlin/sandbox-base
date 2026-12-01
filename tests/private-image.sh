# Sourced by the contract scripts of tests/ that read the image of this
# repository: private_image builds the image once more from the compose file of
# the repository, under a tag of this checkout (tests/check-image.yml), and the
# script reads that tag in every inspect, create and run. Another checkout that
# builds the product name meanwhile cannot replace the image under check, and
# the lock of this checkout, held from the build to the removal of the image,
# keeps another script of this checkout from building, reading or removing the
# same tag meanwhile. The build for publication stays `npm run build`; a build
# of the same sources comes from the cache and is the same image. Names in the
# output keep the product name.

PRIVATE_ROOT="$(dirname "$(dirname "$(realpath "${BASH_SOURCE[0]}")")")"
PRIVATE_OWNER="$(printf '%s' "${PRIVATE_ROOT}" | sha256sum | cut -c1-8)"
PRIVATE_PRODUCT="mwaeckerlin/sandbox-base"
PRIVATE_COMPOSE="docker-compose.yml"
export CHECK_OWNER="${PRIVATE_OWNER}"
PRIVATE_BUILT=()
PRIVATE_LOCKED=""

# private_lock: takes the lock of the check images of this checkout, waits for
# another script of this checkout up to PRIVATE_LOCK_WAIT seconds, and holds it
# until the script ends
private_lock() {
    [[ -z "${PRIVATE_LOCKED}" ]] || return 0
    local lock="${E2E_LOCK_DIR:-${TMPDIR:-/tmp}}/sandbox-base-check-${PRIVATE_OWNER}.lock"
    mkdir -p "$(dirname "${lock}")"
    exec 7> "${lock}"
    if ! flock -w "${PRIVATE_LOCK_WAIT:-1800}" 7; then
        echo "FAIL  another check of the image of this checkout holds the lock ${lock}" >&2
        return 1
    fi
    PRIVATE_LOCKED=1
}

# private_image <image>: sets TESTED to the tag of this checkout when <image>
# is the product name of this repository, built now; another image stays as given
private_image() {
    TESTED="$1"
    [[ "$1" == "${PRIVATE_PRODUCT}" ]] || return 0
    private_lock || return 1
    TESTED="${PRIVATE_PRODUCT}:check-${PRIVATE_OWNER}"
    docker compose -f "${PRIVATE_ROOT}/${PRIVATE_COMPOSE}" -f "${PRIVATE_ROOT}/tests/check-image.yml" build --quiet || return 1
    PRIVATE_BUILT+=("${TESTED}")
}

# private_name <text>: the text with the tag of this checkout removed again
private_name() {
    echo "${1//:check-${PRIVATE_OWNER}/}"
}

# private_image_remove: removes the images of this checkout that private_image
# built; a failed removal is the result
private_image_remove() {
    [[ ${#PRIVATE_BUILT[@]} -eq 0 ]] && return 0
    docker image rm "${PRIVATE_BUILT[@]}" > /dev/null
}

# private_finish <status>: removes the images and ends the script; a failed
# removal turns a green script red, and a red script keeps its status
private_finish() {
    local status="$1"
    trap - EXIT
    if ! private_image_remove; then
        echo "FAIL  the image ${PRIVATE_PRODUCT}:check-${PRIVATE_OWNER} could not be removed" >&2
        [[ ${status} -ne 0 ]] || status=1
    fi
    exit "${status}"
}

# private_exit: the EXIT trap of a script that uses private_image
private_exit() {
    private_finish "$?"
}
