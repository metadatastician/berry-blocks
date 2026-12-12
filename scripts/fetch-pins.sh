#!/usr/bin/env bash
# SPDX-License-Identifier: MPL-2.0
#
# fetch-pins.sh — check out each project named in pins.kyaml at its pinned
# commit into vendor/<name>/ (gitignored). Idempotent: a vendor copy already at
# the pinned commit is left alone; one at any other commit is re-fetched.
# Requires git and yq (mikefarah v4).
set -euo pipefail
cd "$(dirname "$0")/.."


# The Python `yq` some package managers install takes different arguments.
if ! yq_version=$(yq --version 2>/dev/null) || [[ ! $yq_version =~ mikefarah/yq.*[[:space:]]v?4\. ]]; then
    echo "fetch-pins: yq (mikefarah v4) is required: https://github.com/mikefarah/yq" >&2
    exit 2
fi

# fetch_pin NAME — makes vendor/NAME a shallow checkout of its pinned commit.
# The new checkout is fetched into a staging directory first, so a failed fetch
# leaves the previous vendor/NAME in place.
fetch_pin() {
    local name=$1 repo commit dir
    repo=$(PIN_NAME="$name" yq -r '.[strenv(PIN_NAME)].repo' pins.kyaml)
    commit=$(PIN_NAME="$name" yq -r '.[strenv(PIN_NAME)].commit' pins.kyaml)
    [[ "$commit" =~ ^[0-9a-f]{40}$ ]] || { echo "fetch-pins: ${name}.commit is not a full SHA: ${commit}" >&2; exit 2; }
    dir="vendor/${name}"
    if [ -d "${dir}/.git" ] && [ "$(git -C "$dir" rev-parse HEAD)" = "$commit" ]; then
        echo "${name}: already at ${commit:0:7}"
        return
    fi
    mkdir -p vendor
    (
        stage=$(mktemp -d vendor/.fetch-pins.XXXXXX)
        trap 'rm -rf -- "$stage"' EXIT
        git init -q "$stage/checkout"
        git -C "$stage/checkout" fetch -q --depth 1 -- "$repo" "$commit"
        git -C "$stage/checkout" -c advice.detachedHead=false checkout -q FETCH_HEAD
        rm -rf -- "$dir"
        mv -- "$stage/checkout" "$dir"
    )
    echo "${name}: fetched ${commit:0:7}"
}

# Every pin in the file: BerryWiki and each provisioned plugin, one per line.
names=$(yq -r 'keys | .[]' pins.kyaml)
while IFS= read -r name; do
    case $name in
        '' | . | .. | */*) echo "fetch-pins: unusable pin name: '${name}'" >&2; exit 2 ;;
    esac
    fetch_pin "$name"
done <<< "$names"
