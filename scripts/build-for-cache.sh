#!/bin/bash
# usage: build-for-cache.sh <recipe>...   with IMAGE set.
# Builds each recipe in the Kira image and leaves in publish/ the archives the package cache does not have yet:
# a published archive is never replaced, so one that already exists is left alone.
set -uo pipefail

cache=https://dl.kira-linux.com/cache/packages
summary=${GITHUB_STEP_SUMMARY:-/dev/null}
failed=0

mkdir -p out publish
echo "## Cache builds" >> "$summary"

for name in "$@"; do
    echo "::group::$name"
    mkdir -p "out/$name"
    if ! timeout 120m docker run --rm -v "$PWD:/recipes:ro" -v "$PWD/out/$name:/out" "$IMAGE" sh /recipes/scripts/test-recipe.sh "$name"; then
        echo "- $name: the build failed" >> "$summary"
        failed=1
        echo "::endgroup::"
        continue
    fi
    echo "::endgroup::"
    for archive in out/"$name"/*.tar.zst; do
        [ -e "$archive" ] || continue
        base=$(basename "$archive")
        if curl -sfI -o /dev/null "$cache/$base"; then
            echo "- $name: $base is in the cache already, left alone" >> "$summary"
        else
            cp "$archive" publish/
            echo "- $name: $base is new" >> "$summary"
        fi
    done
done

if ls publish/*.tar.zst > /dev/null 2>&1; then
    echo "any=true" >> "${GITHUB_OUTPUT:-/dev/null}"
fi
exit $failed
