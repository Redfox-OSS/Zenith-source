#!/bin/zsh
# Publish a built release to the PUBLIC, code-free repo (Redfox-OSS/Zenith).
# The source repo (Redfox-OSS/Zenith-source) is private and holds no releases; see AGENTS.md "Two repositories".
#
#   Tools/release/publish_public.sh <version> [--dry-run]
#
# Expects build/release/Zenith-<version>.dmg and .sha256 (from make_dmg.sh) and docs/releases/<version>.md.
# It mirrors INSTALL.md, docs/images, docs/media and the release notes into a local clone of the public repo
# (default ~/debz/Zenith-public, cloned if missing), refuses to continue if source-only wording or code slipped
# in, commits and pushes, then creates the GitHub release there.
# README.md of the public repo is hand-maintained: edit it in the clone yourself when features change.
set -euo pipefail
cd "$(dirname "$0")/../.."

VERSION=${1:?usage: publish_public.sh <version> [--dry-run]}
DRY=0; [[ "${2:-}" == "--dry-run" ]] && DRY=1
PUBLIC_REPO=Redfox-OSS/Zenith
CLONE=${ZENITH_PUBLIC_CLONE:-$HOME/debz/Zenith-public}
DMG=build/release/Zenith-$VERSION.dmg
SUM=$DMG.sha256
NOTES=docs/releases/$VERSION.md

for f in $DMG $SUM $NOTES; do [[ -f $f ]] || { echo "missing $f" >&2; exit 1 }; done
(cd build/release && shasum -a 256 -c "Zenith-$VERSION.dmg.sha256" >/dev/null 2>&1) || {
  # make_dmg writes the path build/release/..., so compare the hash only.
  [[ "$(cut -d' ' -f1 $SUM)" == "$(shasum -a 256 $DMG | cut -d' ' -f1)" ]] || { echo "SHA-256 mismatch for $DMG" >&2; exit 1 }
}

[[ -d $CLONE/.git ]] || git clone "https://github.com/$PUBLIC_REPO.git" "$CLONE"
git -C "$CLONE" remote get-url origin | grep -q "$PUBLIC_REPO" || { echo "$CLONE is not a clone of $PUBLIC_REPO" >&2; exit 1 }
git -C "$CLONE" pull -q --ff-only
git -C "$CLONE" diff --quiet && git -C "$CLONE" diff --cached --quiet || { echo "$CLONE has uncommitted changes" >&2; exit 1 }

mkdir -p "$CLONE/docs/images" "$CLONE/docs/media" "$CLONE/docs/releases"
cp docs/images/*.png "$CLONE/docs/images/"
cp docs/media/zenith.mp4 "$CLONE/docs/media/"
sed 's/Zenith is free and open source\./Zenith is free./' INSTALL.md > "$CLONE/INSTALL.md"

# Release notes: drop source-only wording.
sed -E \
  -e 's/free, open source and native/free and native/' \
  -e 's/ plus \[setup\.md\]\([^)]*\) for building from source[^.]*//' \
  $NOTES > "$CLONE/docs/releases/$VERSION.md"

# Guard: nothing source-only may reach the public repo.
if grep -rniE "open source|open-source|setup\.md|PLAN\.md|AGENTS\.md|docs/decisions|Tools/|Packages/|xcodegen|Zenith-source|alcove|droppy" \
     "$CLONE/INSTALL.md" "$CLONE/README.md" "$CLONE/docs/releases"; then
  echo "^ source-only wording in the public copy. Fix it (in the notes here, or the public README) and rerun." >&2; exit 1
fi
if git -C "$CLONE" ls-files | grep -Ei '\.swift$|project\.yml|^Packages/|^Tools/|^App/|PLAN\.md|AGENTS\.md|^perf/'; then
  echo "^ code in the public repo, aborting." >&2; exit 1
fi

# Guard: the public repo's contributors are its commit authors and co-authors, so no commit may carry a co-author trailer.
if git -C "$CLONE" log --format=%B | grep -qi '^co-authored-by:'; then
  echo "A commit in $CLONE has a Co-Authored-By trailer. Remove it (rewrite that commit) before publishing." >&2; exit 1
fi

git -C "$CLONE" add -A
echo "--- public repo changes:"; git -C "$CLONE" status --short
if (( DRY )); then
  git -C "$CLONE" reset -q --hard; git -C "$CLONE" clean -fdq
  echo "dry run: nothing committed, pushed or released."; exit 0
fi

git -C "$CLONE" diff --cached --quiet || git -C "$CLONE" commit -q -m "Zenith $VERSION"
git -C "$CLONE" push -q
gh release create "v$VERSION" "$DMG" "$SUM" --repo "$PUBLIC_REPO" --title "Zenith $VERSION" \
  --notes-file "$CLONE/docs/releases/$VERSION.md" --latest
echo "Published: https://github.com/$PUBLIC_REPO/releases/tag/v$VERSION"
echo "Verify: curl -sL https://github.com/$PUBLIC_REPO/releases/latest/download/Zenith-$VERSION.dmg | shasum -a 256"
