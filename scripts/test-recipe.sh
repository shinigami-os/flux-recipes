#!/bin/sh
# runs inside the kira image: test-recipe.sh <recipe>, with the checkout at /recipes and an empty /out for the archive
set -eu

name=$1

flux check > /dev/null
rm -rf "/var/lib/flux/recipes/$name"
cp -a "/recipes/$name" "/var/lib/flux/recipes/$name"
flux install -y "$name"
cp /var/cache/flux/"$name"_*.tar.zst /out/
