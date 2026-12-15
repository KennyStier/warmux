#!/bin/sh
# Releases Warmux VERSION from the dev branch, from start to finish:
#
#   tools/release.sh 12.0.5 [ssh-host]
#
# Before running it, on dev: write the release notes, as a
# <release version="VERSION"> entry in
# packaging/flatpak/io.github.KennyStier.Warmux.metainfo.xml (configure.ac
# on dev already says VERSION). Then this:
#  1. merges dev into main, lets the public index server accept VERSION
#     (tools/servers/deploy/index_server.conf), commits "Release VERSION",
#     tags vVERSION and pushes both: the Release workflow builds and
#     publishes every package and updates the AUR's warmux package
#  2. rebuilds the public servers from the tag (deploy-stable.sh): the
#     index server accepts VERSION, Public Battle runs it
#  3. merges the release into dev, moves dev to the next version
#     (bump-version.sh) and pushes it, which starts a new testing build
#  4. rebuilds the testing servers from dev (deploy-testing.sh), so that
#     testing build can get online
#
# It works in a temporary worktree, so the current checkout is left as it
# is. The host defaults to the warmux-vps alias in ~/.ssh/config.
set -eu

[ $# -ge 1 ] || { sed -n '2,/^set -eu/p' "$0" | sed '$d; s/^# \{0,1\}//'; exit 1; }
V=$1
HOST=${2:-warmux-vps}
case "$V" in
  [0-9]*.[0-9]*.[0-9]*) ;;
  *) echo "VERSION looks like 12.0.5" >&2; exit 1 ;;
esac
NEXT=${V%.*}.$(( ${V##*.} + 1 ))
die() { echo "release: $*" >&2; exit 1; }

# The checkout this script is in, wherever it is run from
cd "$(dirname "$0")" && cd "$(git rev-parse --show-toplevel)"
TOOLS=$PWD/tools
# Only release tags: the testing tag moves with every testing build
git fetch -q origin main dev 'refs/tags/v*:refs/tags/v*'
git rev-parse -q --verify "refs/tags/v$V" >/dev/null && die "v$V is already tagged"
git show origin/dev:configure.ac | grep -q "^AC_INIT(\[Warmux\], \[$V\]" \
  || die "configure.ac on dev isn't at $V"
git show origin/dev:packaging/flatpak/io.github.KennyStier.Warmux.metainfo.xml \
  | grep -q "<release version=\"$V\"" \
  || die "dev has no release notes for $V in the Flatpak metainfo"

WT=$(mktemp -d)
trap 'cd /; git -C "$TOOLS/.." worktree remove --force "$WT/w" 2>/dev/null; rm -rf "$WT"' EXIT
git worktree add -q --detach "$WT/w" origin/main
cd "$WT/w"

echo "== 1. Release $V"
git merge -q --no-ff -m "Merge dev for release $V" origin/dev
VRE=$(printf '%s' "$V" | sed 's/\./\\./g')
sed -i "/^versions=/{/[=,]$VRE\(,\|\$\)/!s/\$/,$V/}" tools/servers/deploy/index_server.conf
sed -i "s/warmux-list-games -n [0-9.]*/warmux-list-games -n $V/" tools/servers/deploy/README.md
git commit -q -am "Release $V"
git tag "v$V"
git push -q origin HEAD:main "v$V"
echo "Tagged and pushed v$V: the Release workflow publishes it"

echo "== 2. Public servers"
sh tools/servers/deploy/deploy-stable.sh "v$V" "$HOST"

echo "== 3. dev is now $NEXT"
git checkout -q --detach origin/dev
git merge -q --no-edit -m "Merge main (release $V) into dev" "v$V"
sh tools/bump-version.sh "$NEXT"
git commit -q -am "dev is now $NEXT

Testing builds report $NEXT-testing; the testing index server accepts
that version."
git push -q origin HEAD:dev

echo "== 4. Testing servers"
sh tools/servers/deploy/deploy-testing.sh origin/dev "$HOST"

echo "Released $V. Follow the Release workflow: gh run watch"
