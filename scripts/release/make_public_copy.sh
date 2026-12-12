#!/bin/bash
# Builds the public copy of this repository: the committed files at HEAD, minus everything that may not be
# redistributed, plus the public README, licence and ghost credits from scripts/release/public/. The copy gets a
# fresh git history of its own (one commit), so nothing removed here survives in it. This repository is untouched.
#
#   scripts/release/make_public_copy.sh [destination]     (default: ../ukagaka_ios_public beside this repository)
#
# Third-party ghosts are kept only when their own readme allows redistribution: see INCLUDED_TEST_GHOSTS and
# scripts/release/public/THIRD_PARTY_GHOSTS.md. Everything else in reference_files/ and TestGhosts/ is left out.
set -euo pipefail

REPO=$(cd "$(dirname "$0")/../.." && pwd)
DEST=${1:-"$REPO/../ukagaka_ios_public"}
DEST=$(cd "$(dirname "$DEST")" && pwd)/$(basename "$DEST")

# Test ghosts whose licences allow redistribution (checked 2026-12-12; see THIRD_PARTY_GHOSTS.md)
INCLUDED_TEST_GHOSTS=(
    test_emily4.nar                    # CC BY-NC 4.0
    test_simplicity_template.nar       # "free to use", no credit needed
    test_konnoyayame.nar               # Unlicense; shell CC BY-NC-ND 2.1 JP (unmodified)
)

# Paths never published: other people's ghosts without a licence that allows it (Mayura and Nini-tan are bundled in
# Debug builds only), saved copies of other sites, and upstream archives already vendored under Packages/
EXCLUDED_PATHS=(
    reference_files
    ukatranslator_v1.0.0.nar
    Ghost_Widget_Project/DefaultNars/mayura_ghost.nar
    Ghost_Widget_Project/DefaultNars/mayura_shells.nar
    Ghost_Widget_Project/DefaultNars/ninitan_ghost.nar
    Ghost_Widget_Project/DefaultNars/ninitan_shells.nar
    scripts/english/nini_tan
)

if [[ -e $DEST ]]; then
    echo "$DEST already exists; remove it first (it's rebuilt from scratch each time)" >&2
    exit 1
fi
if [[ -n $(git -C "$REPO" status --porcelain --untracked-files=no) ]]; then
    echo "Note: uncommitted changes in $REPO are not included (the copy is made from HEAD)" >&2
fi

mkdir -p "$DEST"
git -C "$REPO" archive HEAD | tar -x -C "$DEST"

for path in "${EXCLUDED_PATHS[@]}"; do rm -rf "${DEST:?}/$path"; done

for nar in "$DEST"/Ghost_Widget_Project/TestGhosts/*.nar; do
    name=$(basename "$nar")
    keep=no
    for allowed in "${INCLUDED_TEST_GHOSTS[@]}"; do [[ $name == "$allowed" ]] && keep=yes; done
    [[ $keep == yes ]] || rm -f "$nar"
done

cp "$REPO/scripts/release/public/README.md" "$DEST/README.md"
cp "$REPO/scripts/release/public/LICENSE" "$DEST/LICENSE"
cp "$REPO/scripts/release/public/THIRD_PARTY_GHOSTS.md" "$DEST/THIRD_PARTY_GHOSTS.md"

# Nothing that was left out may come back by accident
{
    echo
    echo "# Never published (see scripts/release/make_public_copy.sh)"
    echo "reference_files/"
    echo "*.nar"
    echo "!Ghost_Widget_Project/DefaultNars/beaver_ghost.nar"
    for allowed in "${INCLUDED_TEST_GHOSTS[@]}"; do echo "!Ghost_Widget_Project/TestGhosts/$allowed"; done
} >> "$DEST/.gitignore"

# A last check: no file from an excluded ghost or asset is left
left=$(cd "$DEST" && find . -name '*.nar' | sort)
echo "Packages in the copy:"
echo "$left" | sed 's/^/  /'

cd "$DEST"
git init -q -b main
git add -A
# The commit's author is the GitHub no-reply address, so no personal email is published
git -c user.name="w8w888" -c user.email="w8w888@users.noreply.github.com" \
    commit -q -m "Ukagaka Widget: first public release" \
    -m "Built with Claude Code. Development history is kept privately; see README.md."
echo
echo "Public copy ready at $DEST ($(git rev-list --count HEAD) commit, $(git ls-files | wc -l | tr -d ' ') files, no remote)"
