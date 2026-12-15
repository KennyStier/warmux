#!/bin/sh
# Builds the public servers from a release tag (default: the newest v*
# tag), or any commit for a fix between releases, on the server and
# restarts them:
#   warmux-index  TCP 9997  lists internet games (index.warmux.net)
#   warmux-game   TCP 3826  "Public Battle", which only accepts players of
#                           its own version
#
#   tools/servers/deploy/deploy-stable.sh [tag-or-commit] [ssh-host]
#
# Runs from a checkout of the repository; the host defaults to the
# warmux-vps alias in ~/.ssh/config. tools/release.sh runs it after
# tagging. The previous binaries are kept next to the new ones as
# *-<their version>-<commit>.bak. It also installs the watchdog that checks
# the lobby lists Public Battle (warmux-watchdog), and makes the key for
# the player tags in the logs the first time. Testing servers are not
# touched. Public games in progress are dropped when the servers restart.
set -eu

HOST=${2:-warmux-vps}
cd "$(git rev-parse --show-toplevel)"
# Only release tags: the testing tag moves with every testing build
git fetch -q origin main dev 'refs/tags/v*:refs/tags/v*'
TAG=${1:-$(git tag -l 'v[0-9]*' --sort=-v:refname | grep -v -- - | head -1)}
COMMIT=$(git rev-parse --verify "$TAG^{commit}")
# The version the servers report, which the lobby and players go by
VERSION=$(git show "$COMMIT:configure.ac" | sed -n 's/^AC_INIT(\[Warmux\], \[\([^]]*\)\].*/\1/p')
SHORT=$(git rev-parse --short "$COMMIT")
echo "Deploying $TAG ($SHORT, version $VERSION) to $HOST"

git archive --prefix=warmux/ "$COMMIT" | ssh "$HOST" BUILD="$VERSION-$SHORT" '
  set -e
  rm -rf "/root/build-$BUILD" && mkdir -p "/root/build-$BUILD"
  tar -x -C "/root/build-$BUILD"'

ssh "$HOST" VERSION="$VERSION" SHORT="$SHORT" sh -s <<'REMOTE'
set -eu
cd "/root/build-$VERSION-$SHORT/warmux"
# The archive gives every file the same time; make the generated build
# files newer than their sources so make does not try to regenerate them
touch aclocal.m4; sleep 1
find . -name Makefile.in -exec touch {} +
touch configure lib/warmux/include/config_autotools.h.in

./configure -q --prefix=/opt/warmux --enable-servers >/dev/null
make -s -j2 -C lib >/dev/null
make -s -j2 -C tools/servers >/dev/null
make -s -j2 -C tools/list_games >/dev/null   # for the watchdog

# Keep the binaries being replaced, named after their version and commit
B=/opt/warmux/bin
OLD=$(cat /opt/warmux/VERSION 2>/dev/null || echo previous)-$(cat /opt/warmux/COMMIT 2>/dev/null || echo unknown)
if [ -x $B/warmux-server ] && [ "$OLD" != "$VERSION-$SHORT" ]; then
  cp -p $B/warmux-server "$B/warmux-server-$OLD.bak"
  cp -p $B/warmux-index-server "$B/warmux-index-server-$OLD.bak"
fi

D=tools/servers/deploy
install -d $B /etc/warmux
install -m755 tools/servers/index_server/warmux-index-server \
  tools/servers/game_server/warmux-server tools/list_games/warmux-list-games $B/
install -m644 $D/index_server.conf $D/game_server.conf /etc/warmux/
install -m644 $D/warmux-index.service $D/warmux-game.service \
  $D/warmux-watchdog.service $D/warmux-watchdog.timer /etc/systemd/system/
install -m755 $D/warmux-watchdog /usr/local/bin/
install -m644 $D/warmux-tmpfiles.conf /etc/tmpfiles.d/warmux.conf
# The key for the player tags in the logs, made once: a new key would make
# returning players look new in the statistics
[ -s /etc/warmux/ip-key ] || (umask 077; head -c 32 /dev/urandom > /etc/warmux/ip-key)
echo "$VERSION" > /opt/warmux/VERSION
echo "$SHORT" > /opt/warmux/COMMIT

systemctl daemon-reload
systemctl enable -q warmux-index warmux-game
systemctl enable -q --now warmux-watchdog.timer
systemctl restart warmux-index
sleep 1
systemctl restart warmux-game
sleep 3
systemctl is-active warmux-index warmux-game
grep '^versions=' /etc/warmux/index_server.conf
journalctl -u warmux-game -n 50 --no-pager -o cat | grep "game server version" | tail -1 || true
REMOTE
echo "Done: the public servers run $TAG ($SHORT, version $VERSION)"
