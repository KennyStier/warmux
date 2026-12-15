#!/bin/sh
# Builds the public servers from a release tag (default: the newest v*
# tag) on the server and restarts them:
#   warmux-index  TCP 9997  lists internet games (index.warmux.net)
#   warmux-game   TCP 3826  "Public Battle", which only accepts players of
#                           its own version
#
#   tools/servers/deploy/deploy-stable.sh [tag] [ssh-host]
#
# Runs from a checkout of the repository; the host defaults to the
# warmux-vps alias in ~/.ssh/config. tools/release.sh runs it after
# tagging. The previous binaries are kept next to the new ones as
# *-<their version>.bak. Testing servers are not touched. Public games in
# progress are dropped when the servers restart.
set -eu

HOST=${2:-warmux-vps}
cd "$(git rev-parse --show-toplevel)"
# Only release tags: the testing tag moves with every testing build
git fetch -q origin main dev 'refs/tags/v*:refs/tags/v*'
TAG=${1:-$(git tag -l 'v[0-9]*' --sort=-v:refname | grep -v -- - | head -1)}
COMMIT=$(git rev-parse --verify "$TAG^{commit}")
VERSION=${TAG#v}
echo "Deploying $TAG ($(git log -1 --format=%h "$COMMIT")) to $HOST"

git archive --prefix=warmux/ "$COMMIT" | ssh "$HOST" VERSION="$VERSION" '
  set -e
  rm -rf "/root/build-$VERSION" && mkdir -p "/root/build-$VERSION"
  tar -x -C "/root/build-$VERSION"'

ssh "$HOST" VERSION="$VERSION" sh -s <<'REMOTE'
set -eu
cd "/root/build-$VERSION/warmux"
# The archive gives every file the same time; make the generated build
# files newer than their sources so make does not try to regenerate them
touch aclocal.m4; sleep 1
find . -name Makefile.in -exec touch {} +
touch configure lib/warmux/include/config_autotools.h.in

./configure -q --prefix=/opt/warmux --enable-servers >/dev/null
make -s -j2 -C lib >/dev/null
make -s -j2 -C tools/servers >/dev/null

# Keep the binaries being replaced, named after their version
B=/opt/warmux/bin
OLD=$(cat /opt/warmux/VERSION 2>/dev/null || echo previous)
if [ -x $B/warmux-server ] && [ "$OLD" != "$VERSION" ]; then
  cp -p $B/warmux-server "$B/warmux-server-$OLD.bak"
  cp -p $B/warmux-index-server "$B/warmux-index-server-$OLD.bak"
fi

D=tools/servers/deploy
install -d $B /etc/warmux
install -m755 tools/servers/index_server/warmux-index-server \
  tools/servers/game_server/warmux-server $B/
install -m644 $D/index_server.conf $D/game_server.conf /etc/warmux/
install -m644 $D/warmux-index.service $D/warmux-game.service /etc/systemd/system/
install -m644 $D/warmux-tmpfiles.conf /etc/tmpfiles.d/warmux.conf
echo "$VERSION" > /opt/warmux/VERSION

systemctl daemon-reload
systemctl enable -q warmux-index warmux-game
systemctl restart warmux-index
sleep 1
systemctl restart warmux-game
sleep 3
systemctl is-active warmux-index warmux-game
grep '^versions=' /etc/warmux/index_server.conf
journalctl -u warmux-game -n 50 --no-pager -o cat | grep "game server version" | tail -1 || true
REMOTE
echo "Done: the public servers run $TAG"
