#!/bin/bash
# Needs outdated.json (update-recipes.py report --json), IMAGE, GH_TOKEN, and optionally ONLY=<recipe> and MAX.
# Per outdated recipe: rewrite it, build it in the Kira image, open a pull request only if the build worked.
set -uo pipefail

max=${MAX:-6}
only=${ONLY:-}
opened=0
summary=${GITHUB_STEP_SUMMARY:-/dev/null}

mkdir -p out
git config user.name "github-actions[bot]"
git config user.email "41898282+github-actions[bot]@users.noreply.github.com"
echo "## Pull requests" >> "$summary"

while IFS=$'\t' read -r name latest repo; do
    [ -n "$only" ] && [ "$name" != "$only" ] && continue
    if [ "$opened" -ge "$max" ]; then
        echo "- $name: left for the next run (limit of $max per run)" >> "$summary"
        continue
    fi

    version=$(echo "$latest" | grep -oE '[0-9]+(\.[0-9]+)+' | tail -n 1)
    branch="update/$name-$version"
    if git ls-remote --exit-code --heads origin "$branch" > /dev/null 2>&1; then
        echo "- $name: $branch already exists, skipped" >> "$summary"
        continue
    fi

    git checkout -q -B "$branch" origin/kira-only
    if ! info=$(python3 scripts/update-recipes.py apply "$name" 2>&1); then
        echo "- $name: could not be rewritten: $info" >> "$summary"
        git checkout -q -- .
        continue
    fi

    mkdir -p "out/$name"
    if ! timeout 90m docker run --rm -v "$PWD:/recipes:ro" -v "$PWD/out/$name:/out" "$IMAGE" sh /recipes/scripts/test-recipe.sh "$name" > "out/$name.log" 2>&1; then
        {
            echo "- $name $latest: the build failed, no pull request"
            echo "  <details><summary>end of the log</summary>"
            echo
            echo '  ```'
            tail -n 25 "out/$name.log"
            echo '  ```'
            echo "  </details>"
        } >> "$summary"
        git checkout -q -- .
        continue
    fi

    old=$(echo "$info" | jq -r .old)
    body="out/$name.md"
    {
        echo "Upstream $repo: $old to $latest, release notes: https://github.com/$repo/releases/tag/$latest"
        echo
        echo "The recipe was built from source in the Kira image without errors; the archive is attached to the workflow run."
        echo "After merging, push that archive to the package cache, or every user compiles it."
        if [ "$(echo "$info" | jq -r .leftover_old_version)" = true ]; then
            echo
            echo "The recipe still mentions the old version outside its header: check its hooks."
        fi
    } > "$body"

    git commit -q -am "chore($name): update to $version"
    git push -q origin "$branch"
    gh pr create --base kira-only --head "$branch" --title "chore($name): update to $version" --body-file "$body" >> "$summary"
    echo "- $name: pull request opened for $latest" >> "$summary"
    opened=$((opened + 1))
    git checkout -q kira-only
done < <(jq -r '.[] | select(.status == "outdated") | [.name, .latest, .repo] | @tsv' outdated.json)
