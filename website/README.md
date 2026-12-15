# warmux.net

The game's website: one static page (`index.html`, `assets/`), no build
step. Its art comes from the game's own data (menu background, team
flags, weapon icons, the bomb icon); the screenshots are real games
captured offscreen.

The download button picks the file for the visitor's system from
`/latest.json`, which the server refreshes from the GitHub API as soon as
GitHub says a release was published or changed (a webhook), and hourly in
case one is missed. Nothing needs to change on the site for a new release.

`/testing/` lists the testing builds (the `testing` pre-release, built from
the `dev` branch) from `/testing.json`, refreshed the same way, with the
changes since the last release.

## Server (the index server's VPS, Debian 13)

    apt install caddy jq
    useradd --system --no-create-home --shell /usr/sbin/nologin warmux-web
    install -d -o warmux-web -g warmux-web /var/lib/warmux-web
    install -m755 deploy/warmux-latest deploy/warmux-webhook /usr/local/bin/
    install -m644 deploy/warmux-latest.service deploy/warmux-latest.timer \
      deploy/warmux-latest.path deploy/warmux-webhook.service /etc/systemd/system/
    install -m644 deploy/Caddyfile /etc/caddy/Caddyfile
    install -d /etc/warmux
    (umask 077; openssl rand -hex 32 > /etc/warmux/webhook-secret)
    systemctl daemon-reload
    systemctl enable --now warmux-latest.timer warmux-latest.path warmux-webhook
    systemctl reload caddy
    ufw allow 80/tcp; ufw allow 443/tcp

DNS: `warmux.net` and `www.warmux.net` point to the server; Caddy gets
the HTTPS certificates itself.

The webhook: in the GitHub repository's settings, a webhook for
**Releases** only, to `https://warmux.net/hooks/release`, content type
JSON, with the contents of `/etc/warmux/webhook-secret` as its secret.
`warmux-webhook` checks the signature and touches
`/run/warmux-webhook/refresh`, which starts `warmux-latest.service`
through `warmux-latest.path`. Its log: `journalctl -u warmux-webhook`.

## F-Droid repositories

Android players can get updates from the F-Droid app:

| | Address | App |
|---|---|---|
| stable | `https://warmux.net/fdroid/repo` | Warmux (main page) |
| testing | `https://warmux.net/testing/fdroid/repo` | Warmux Testing (testing page) |

Each is signed with its own key (F-Droid knows a repository by its key, and
takes a second one with the same key for a mirror of the first):

| | Key fingerprint |
|---|---|
| stable | `9901EEE3C6D19DD79A3D131A9F96A2CC7E3328BF1A11914E357F9C7C7420925E` |
| testing | `63108D883A34A160CF4493F62E1D350B678DA2499219910BE18086BC3F154776` |

After every `warmux-latest` run, `warmux-fdroid` downloads the APK of the latest
release and of the testing build, keeps the newest 3 of each, and has
fdroidserver rebuild and sign the index that changed. The keys
(`keystore.p12`, `keystore-testing.p12`) and their password are made on the
server the first time, in `/var/lib/warmux-fdroid`,
and never leave it; only the `repo/` folders are served.

    apt install --no-install-recommends fdroidserver
    useradd --system --no-create-home --shell /usr/sbin/nologin warmux-fdroid
    install -d -o warmux-fdroid -g warmux-fdroid /var/lib/warmux-fdroid
    install -d /usr/local/share/warmux-fdroid
    cp -r deploy/fdroid/stable deploy/fdroid/testing /usr/local/share/warmux-fdroid/
    cp ../data/icon/warmux_512x512.png /usr/local/share/warmux-fdroid/warmux.png
    install -m755 deploy/fdroid/warmux-fdroid /usr/local/bin/
    install -m644 deploy/fdroid/warmux-fdroid.service /etc/systemd/system/
    systemctl daemon-reload; systemctl start warmux-fdroid

Back up `/var/lib/warmux-fdroid/keystore.p12`, `keystore-testing.p12` and
`keypass`: with a new key, everyone would have to add that repository again.

## Flatpak repository

Linux players can get updates through Flatpak, from one repository with
both apps (they install side by side):

| | Install file | App |
|---|---|---|
| stable | `https://warmux.net/flatpak/warmux.flatpakref` | Warmux |
| testing | `https://warmux.net/flatpak/warmux-testing.flatpakref` | Warmux Testing |

or the whole repository: `flatpak remote-add --from warmux
https://warmux.net/flatpak/warmux.flatpakrepo`. The runtime
(org.freedesktop.Platform) comes from Flathub, which the install files name.

After every `warmux-latest` run, `warmux-flatpak` imports the Flatpak
bundle of a new release or testing build into the OSTree repository
(branch `master`, as CI builds them), signs it, keeps the last 3 builds of
each app, and rewrites the summary, static deltas, and the install files
(which carry the public key). The GPG key is made on the server the first
time, in `/var/lib/warmux-flatpak/gnupg`, and never leaves it; only `www/`
is served.

    apt install --no-install-recommends flatpak ostree
    useradd --system --no-create-home --shell /usr/sbin/nologin warmux-flatpak
    install -d -o warmux-flatpak -g warmux-flatpak /var/lib/warmux-flatpak
    install -m755 deploy/flatpak/warmux-flatpak /usr/local/bin/
    install -m644 deploy/flatpak/warmux-flatpak.service /etc/systemd/system/
    systemctl daemon-reload; systemctl start warmux-flatpak

Back up `/var/lib/warmux-flatpak/gnupg`: with a new key, everyone would
have to add the repository again.

## Statistics

`warmux-stats` keeps daily statistics on the server, for us (nothing is
published): players, battles and refused versions on Public Battle and
Testing Battle; game list requests per version on the lobby; downloads per
release and platform from GitHub; F-Droid APK downloads and clients,
Flatpak install links and update checks, and visitors, from the site's
access log. See them with

    ssh warmux-vps warmux-stats show 30

It runs every night (`warmux-stats.timer`, 00:20 UTC) and records each
finished day once, into `/var/lib/warmux-stats/stats.json`.

No full address is kept anywhere: the game servers log a player as their
network and a keyed tag (`90.163.13.x #3fa2c19b`, see
`tools/servers/deploy/README.md`), the statistics store only tags, and
Caddy masks addresses to their network as it writes its log. Older game
server log entries still have full addresses until the journal drops them;
warmux-stats tags those with the same key, so players keep one tag.

    install -m755 deploy/stats/warmux-stats /usr/local/bin/
    install -m644 deploy/stats/warmux-stats.service deploy/stats/warmux-stats.timer /etc/systemd/system/
    systemctl daemon-reload
    systemctl enable --now warmux-stats.timer
    systemctl start warmux-stats    # the first run goes back to 2026-11-14

## Publishing changes

    rsync -a --delete index.html assets testing warmux-vps:/var/www/warmux.net/
    # after changing deploy/: install it as in "Server" above

## The game in the browser (warmux.net/play)

`/play/` is the web build (`packaging/web`), in its own folder,
`/var/www/warmux-play`, so publishing the site above leaves it alone.
Build it (or download the `web` artifact of a CI run of `build.yml`) and
copy its `site/` folder:

    rsync -a --delete packaging/web/build/site/ warmux-vps:/var/www/warmux-play/

The Caddyfile gives `/play/` its own Content-Security-Policy, the site's
plus `'wasm-unsafe-eval'` (WebAssembly needs it).

## Preview locally

    python3 -m http.server 8765
    # latest.json is not in the repo: fetch one to preview the downloads
    curl -s https://warmux.net/latest.json > latest.json
