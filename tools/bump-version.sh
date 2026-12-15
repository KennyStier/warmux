#!/bin/sh
# Sets the version Warmux reports to NEW, in every file that holds it:
# configure.ac (and the configure generated from it), the configuration
# headers of the non-autotools builds, and the testing index server, which
# accepts NEW-testing. Run from anywhere in the checkout; commit after.
#
#   tools/bump-version.sh 12.0.5
set -eu

NEW=$1
cd "$(git rev-parse --show-toplevel)"
OLD=$(sed -n 's/^AC_INIT(\[Warmux\], \[\([^]]*\)\].*/\1/p' configure.ac)
[ -n "$OLD" ] || { echo "can't read the version from configure.ac" >&2; exit 1; }
[ "$OLD" != "$NEW" ] || { echo "already $NEW"; exit 0; }
O=$(printf '%s' "$OLD" | sed 's/\./\\./g')

sed -i "s/^AC_INIT(\[Warmux\], \[$O\]/AC_INIT([Warmux], [$NEW]/" configure.ac
# configure is committed; change it in place rather than regenerating it
# with whatever autoconf is installed
sed -i -E "/Warmux|VERSION=/s/(^|[^0-9.])$O([^0-9]|\$)/\1$NEW\2/g" configure
for h in lib/warmux/include/config_android.h lib/warmux/include/config_symbian.h \
         lib/warmux/include/config_visual.h; do
  sed -i -E "/^#define (PACKAGE_STRING|PACKAGE_VERSION|VERSION) /s/$O\"/$NEW\"/" "$h"
done
sed -i "s/^versions=$O-testing\$/versions=$NEW-testing/" tools/servers/deploy/testing/index_server.conf

# Everything that held OLD now holds NEW
FILES="configure.ac configure lib/warmux/include/config_android.h
  lib/warmux/include/config_symbian.h lib/warmux/include/config_visual.h
  tools/servers/deploy/testing/index_server.conf"
if grep -n -F "$OLD" $FILES; then
  echo "$OLD is still there (above)" >&2; exit 1
fi
echo "Version $OLD -> $NEW"
