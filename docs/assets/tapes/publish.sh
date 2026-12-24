#!/bin/sh
# Puts the pictures in docs/assets/readme on the local branch media, where the README finds them once
# it is pushed. The branch has a single commit, so old recordings don't add up, and an install fetches
# only main. Pictures that are on the branch and not in the folder stay.
set -eu
cd "$(dirname "$0")/../../.."

git fetch --quiet origin media 2>/dev/null && old=FETCH_HEAD || old=
GIT_INDEX_FILE=$(mktemp -d)/index
export GIT_INDEX_FILE
git read-tree "${old:---empty}"
for picture in docs/assets/readme/*.webp; do
	blob=$(git hash-object -w "$picture")
	git update-index --add --cacheinfo "100644,$blob,$(basename "$picture")"
done
commit=$(git commit-tree "$(git write-tree)" -m "docs: add the pictures of the README")
rm -r "$(dirname "$GIT_INDEX_FILE")"
git branch --force media "$commit"
git ls-tree --long media
echo "Now push it: git push --force-with-lease origin media"
