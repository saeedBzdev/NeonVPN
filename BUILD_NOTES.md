# Neon VPN v2.3.0 – build notes

New app (rewritten from scratch; v1.x lives untouched in `/workspace/work/neonvpn`).
Package `com.neonvpn.neonvpn` · versionName **2.2.0** · versionCode **6** · minSdk 24 · target/compileSdk 36 ·
arm64-v8a only. Signed with the **same key** as v1.x (`android/app/neonvpn-release.jks` + `android/key.properties`,
copied unchanged from `/workspace/work/neonvpn/android/`) so it installs as an update over the old NeonVPN.
Output: `NeonVPN-v2.2.0-arm64.apk` (+ `.sha256`). v2.0.0 / v2.1.0 APKs kept alongside; v2.0.0 sources backed up in
`/workspace/work/neonvpn2-v2.0.0-src/`.

## v2.3.1+10 (2026-12-08) — Mihomo only, always the latest stable Mihomo — versionName 2.3.1 / versionCode 10
* **sing-box removed** (user decision 2026-12-08 11:27): libsingbox.so deleted (kept outside the project in
  /workspace/work/nvpn_removed_singbox/), all sing-box config code (buildSingbox, singboxOutbound,
  singboxWireguardEndpoint, pickLocalDns, systemDns channel), the core picker in settings, sing-box Kotlin paths
  (`--socks5-udp`, `run -c`, singbox/config.json), keepDebugSymbols entry. `CoreKind` enum is gone:
  `nodesForCore(nodes)`, `pickCandidates(nodes, …)`, `coreFingerprint(node)` (randomized → random),
  `buildConfig(nodes, secret:, hosts:)`. Saved prefs `core=singbox` (Dart) / `last_core=singbox` (native) are
  rewritten to mihomo (`migrateCorePref`, never throws); the old singbox/ config dir is deleted on autostart.
  Strings: aboutDesc fa «کلاینت سبک و ساده‌ی VPN با هسته‌ی میهومو» / en "A simple VPN client with the Mihomo core";
  'recommended'/'switchReconnects' removed. No node types lost: everything sing-box ran also runs on mihomo, and
  VLESS-xhttp (mihomo-only) is no longer filtered out.
* **Mihomo = latest stable**: v1.19.34 (2026-11-11) is still the newest non-prerelease release on 2026-12-08, so
  the bundled binary is unchanged; it is byte-identical to `gunzip mihomo-android-arm64-v8-v1.19.34.gz` whose sha256
  48a71fc6…59b5 matches the digest GitHub publishes for the asset (Mihomo has no separate checksums file).
  `libmihomo.so` is no longer committed: `.github/workflows/build.yml` resolves the newest stable tag via the GitHub
  API (draft/prerelease/non-semver like Prerelease-Alpha excluded), downloads android-arm64 + linux-amd64 assets,
  verifies both against the published digests (fails the build otherwise, no fallback), strips only if needed,
  runs `mihomo -v`, the test suite with MIHOMO_BIN (=`mihomo -t` on generated configs) and `mihomo -t` on
  test/fixtures_all.txt, builds with `--dart-define=MIHOMO_VERSION=x.y.z` (shown in Settings + About:
  `kMihomoVersion` in lib/core/about.dart, default 1.19.34), and checks the APK only holds libmihomo, libtun2socks,
  libflutter, libapp, libdatastore_shared_counter (arm64-v8a only). cores/ now holds README.md, SHA256SUMS
  (reference libmihomo 1.19.34 + libtun2socks) and MIHOMO_VERSION.
* Robustness fixes kept (DoH pre-resolve → mihomo hosts, fingerprint mapping, per-node skip, 64-node cap, parallel
  tests, mirrors, cache cleanup). tool/gen_configs.dart writes only mihomo.yaml now.
* Size estimate: previous 97.9 MB APK had libsingbox 25.7 MB + unstripped libflutter 43.2 MB compressed; now
  libmihomo 21.7 + libflutter ~5–6 + libapp 2.3 + rest ~5 ⇒ **~34–36 MB**.

## v2.3.0 changes (2026-12-08) — versionName 2.3.0 / versionCode 7 — NOT built, NOT pushed
**Build policy changed:** do NOT build APKs locally any more (user rule) – GitHub Actions only.
`.github/workflows/build.yml` is prepared (NeonDL workflow adapted: secrets NEONVPN_KEYSTORE_BASE64 /
_KEYSTORE_PASSWORD / _KEY_ALIAS / _KEY_PASSWORD → android/app/neonvpn-release.jks + android/key.properties
storeFile=neonvpn-release.jks; drops the sandbox aapt2 override; fails on debug key or cert ≠ fa173501…2794).
Nothing is pushed: needs the user's approval and a (private) repo first. Never commit the jks / key.properties /
android/gradle.properties override / local.properties.
1. **Protocols** (cores unchanged: mihomo 1.19.34 default, sing-box 1.14.7): added **TUIC v5** (`tuic://uuid:pass@`),
   **WireGuard / WARP** (`wireguard://`, `wg://`, `warp://` links that carry keys; `[Interface]/[Peer]` .conf blocks in
   a sub; reserved as `1,2,3` or base64 client id; `warp://auto` skipped – needs online registration) and **VLESS
   xhttp** (`type=xhttp|splithttp`, `mode`). Existing: SS (SIP002/legacy/2022), VLESS reality/vision/ws/grpc/h2/
   httpupgrade, VMess, Trojan, Hysteria2. Native outbounds: mihomo `wireguard`/`tuic`/vless `network: xhttp`;
   sing-box `tuic` outbound and WireGuard as an **endpoint** (legacy wireguard outbound is gone since 1.11; endpoint
   tags work in selector/urltest/Clash API). sing-box has no xhttp → `nodesForCore()` drops xhttp nodes for sing-box
   so tag nX == nodes[X]. Verified: generated configs for fixtures + live Lantern + Method 3 subs pass
   `sing-box check` and `mihomo -t` (linux-arm64 builds in /workspace/work/neonvpn2-cores); mihomo xhttp checked at
   runtime (sends h2c to the server, i.e. real xhttp, not ignored); mihomo run with the Method 3 + fixtures config:
   155 nodes, 90 answered delay tests (best 33 ms).
2. **Three connection methods** (`MethodRow` under the globe/Connect: three Liquid-Glass buttons side by side;
   «روش مستقیم»/"Direct" = Lantern sub, «روش دوم»/"Method 2", «روش سوم»/"Method 3"). URLs XOR-obfuscated in
   `lib/core/subscription.dart` (`methodUrl()`), never rendered. Selected method in prefs `conn_method`. Method 0
   keeps the old cache keys (`sub_body`, `sub_time_ms`), others `sub_body_m1/m2`. Sub fetch UA `v2rayNG/1.10.5`
   (panels return share links), 15 s timeout, ≤120 nodes per method, cached copy kept on failure. Switching while
   connected reconnects. Connect = fastest by delay test with fallback to next (existing flow) on the selected
   method's list.
3. **Ping chip** (`PingChip`, key `ping-chip`) next to "via Mihomo" while connected: delay of the node in use via
   Clash API, seeded from the connect delay test, re-measured every 10 s (`kPingInterval`), «پینگ ۸۵ میلی‌ثانیه» /
   "Ping 85 ms", "—" on failure.
4. **All three subs refresh on every open/resume** in parallel in the background (`refreshSubscription`), connect only
   waits (≤6 s, ≤20 s with no cache) for the selected method.
5. Strings (fa default kept + en) in `lib/l10n/strings.dart`: connMethod, method1-3, ping, pingMs. Globe height
   factor 0.31 → 0.27 so 360×640 has no overflow. Previews: previews-v2.3.0/.
Tests: `flutter analyze` clean; `flutter test` 65 passed, 1 skipped (preview) – new test/v23_test.dart (parsers,
per-core filter, sing-box/mihomo shapes, hidden URLs not in source, cache keys, background refresh of all 3 with a
local fake server + cache fallback, method persistence, ping via fake Clash API incl. failure → null, UI fa/en
labels, side-by-side under the globe, no URL on screen, ping chip, small-phone overflow).
Method 2 URL (cdn…:8443) could not be fetched from this sandbox (proxy 502 on port 8443) – untested.
Note: pubspec.lock now resolves material_ui 1.11.1 (Flutter 3.50.1 in android-cache; v2.2.0 was built with 1.12.0).

## v2.2.0 changes (2026-12-03)
1. **Launcher icon** = `icons/icon3_power.png` (liquid-glass power button), `python3 tool/make_icons.py`. The source
   is a mockup (translucent squircle over a blurred home screen) – none of that background is used:
   adaptive **background** = solid squircle colour (median of the interior, ≈ #1D1A26, faint top-left sheen);
   **foreground** = only the glass power glyph, extracted by colour-to-alpha against a quadratic colour field fitted to
   the squircle interior, alpha^0.8 + slight brightness/saturation boost for contrast, scaled so the glyph's half-size
   is 31 dp (62 dp of the 66 dp safe zone). **Monochrome** = vector power symbol (r 24 dp, stroke 6.5 dp).
   Legacy `ic_launcher`/`ic_launcher_round` = bg+fg composited, rounded-square / circle mask (all 5 densities).
   Also writes `icon-512.png` and `assets/images/app_icon.png` (About sheet). Preview `icons/launcher_preview.png`
   (circle/squircle/legacy/themed on light + dark, plus 48 dp real-size row).
2. **Splash 4 s** (`kSplashDuration`), and the line «ساخته شده توسط saeedbzdev» / "Made by saeedbzdev" with a glass
   Telegram icon fades in at the bottom (t = 0.50–0.75).
3. **Maker box** (`MakerBox`, key `maker-box`) – small glass box at the very bottom of home (under the server/IP card,
   also shown when disconnected); tap → `https://t.me/saeedbzdev`.
4. **About** – settings sheet row «درباره» (key `about`) closes settings and opens `AboutSheet`: app icon, name
   (fa + "Neon VPN"), version, short description, maker `saeedbzdev`, GitHub `https://github.com/saeedBzdev`,
   Telegram `https://t.me/saeedbzdev`. Constants in `lib/core/about.dart` (`kAppVersion` moved there from home.dart).
5. **Links** open externally without a new plugin: `VpnController.openUrl()` → method channel `openUrl`
   (`MainActivity`: https only, `ACTION_VIEW` + `CATEGORY_BROWSABLE`, `FLAG_ACTIVITY_NEW_TASK`; false on failure →
   snackbar «باز کردن لینک ممکن نشد»). Manifest `<queries>` has a VIEW/BROWSABLE/https intent for Android 11+.
6. Telegram icon = `TelegramGlassPainter` in `lib/ui/maker.dart` (own paper-plane path in a blue glass sphere with
   highlight + rim; no logo file). New strings: madeBy, about, aboutTitle, maker, github, telegram, aboutDesc,
   linkFailed (fa + en).

## v2.1.0 changes (2026-12-03)
1. **Launcher icon** = `icons/icon5_globe_power.png`, generated by `python3 tool/make_icons.py` (needs PIL + numpy):
   legacy `ic_launcher.png`/`ic_launcher_round.png` (squircle crop, rounded-square alpha, 48–192 px) and adaptive
   `mipmap-*/ic_launcher_{foreground,background}.png` (108 dp; background = quadratic colour field fitted to the
   squircle's purple; foreground = globe disc with feathered glow, rim radius 29 dp → inside the 66 dp safe zone)
   + `mipmap-anydpi-v26/ic_launcher{,_round}.xml` + monochrome `drawable/ic_launcher_monochrome.xml` (ring + power).
   Preview: `icons/launcher_preview.png`. Manifest has `android:roundIcon`.
2. **Light liquid-glass theme**: `lib/ui/glass.dart` (white frosted glass, bright edge, diagonal reflection, soft
   shadow, tinted bottom edge; white page with faint drifting pastel blobs). Ink colours `kInk/kInkSoft`;
   `phaseInk()` = darker accent for text on white. Globe body re-tinted indigo (readable on white) + contact shadow.
   Android themes are `Theme.Light.NoTitleBar` (white window, light status/nav bars; values-v27/v31; values-night
   removed so dark mode doesn't override), Android 12+ system splash white + adaptive icon. Flutter sets the same
   `SystemUiOverlayStyle` (`kLightBars` in main.dart).
3. **Persian (default, RTL) + English** – `lib/l10n/strings.dart` (no intl dependency): `S` tables, `Msg` ids for the
   status detail line (controller emits ids, UI translates), `LangController` (prefs key `lang`, default `fa`),
   `Strings` inherited widget; `MaterialApp.builder` wraps everything in `Directionality`. Persian digits in numbers
   (`toFaDigits`), IP/speeds/versions rendered LTR. Status words: «وصل شد» / «قطع شد» / «در حال اتصال…» /
   «در حال قطع…». Vazirmatn (OFL) was already bundled. Notification title/texts follow the language
   (`setTexts` method channel → prefs `neon_native/text_*`). Settings sheet: language choice.
4. **Live traffic**: two glass cards (upload / download: speed + session total) above the IP card while connected.
   Source: Clash API `GET /connections` → `uploadTotal`/`downloadTotal` (identical on sing-box 1.14.7 and mihomo
   1.19.34 – both checked live), polled 1 s, regex-parsed, `TrafficMeter` → session totals + smoothed speed.
   Fallback after 3 API failures: `TrafficStats.getUid{Tx,Rx}Bytes(myUid)` via method channel `uidTraffic`
   (cores run as child processes under the app uid, so this also works for both cores).
5. **Default core = Mihomo**; `loadCoreWithMigration()` (prefs `core_default_v21`) turns any pre-2.1 saved value into
   mihomo once; a sing-box choice made afterwards is kept. Native always-on restart does the same
   (`lastCoreWithMigration()` in NeonVpnService). Settings lists Mihomo first with a «پیشنهادی» badge.
6. **3 s animated splash** (`lib/ui/splash.dart`): globe assembles (wireframe/continents/halo appear progressively via
   `GlobePainter.build`), spins down, violet → mint, ripple, then «نئون وی‌پی‌ان» + tagline fade in; cross-fade to
   home. `vpn.init()` (subscription refresh) starts before `runApp`, so it runs during the splash.
7. **IP masking**: `maskIp()` in `lib/core/format.dart` – `185.12.34.56 → 185.•••.•••.56`, IPv6 keeps first + last
   group (`2001:•••:7334`), IPv4-mapped handled; flag unchanged.
8. Diagnostics: settings "کپی گزارش فنی" copies the native core/tun2socks log (last 60 lines) to the clipboard.

## sing-box on Android – findings (v2.1.0)
* **Main cause (fixed): UDP never reached sing-box.** tun2socks was started with `--enable-udprelay`. In this
  badvpn fork (shadowsocks-android lineage, `SocksUdpGwClient.c`) that mode sends SOCKS5-UDP datagrams straight
  to UDP `127.0.0.1:10808` **without a UDP ASSOCIATE**. mihomo's mixed inbound listens on UDP 10808 and accepts that;
  sing-box's mixed inbound only relays UDP on the per-association port it returns from UDP ASSOCIATE. Verified on
  this host with the real cores: `tool/raw_socks_udp_test.py` (raw datagram to :10808) → mihomo answers, sing-box
  silent; `tool/socks_udp_dns_test.py` (proper UDP ASSOCIATE) → both answer. So with sing-box every UDP packet –
  all of the phone's DNS – was dropped: the app looked connected (its own IP check goes over TCP/HTTP proxy) but
  nothing loaded. Fix: `NeonVpnService.startTun2socks` uses `--socks5-udp` (standard UDP ASSOCIATE client, the same
  binary supports it) for sing-box; mihomo keeps `--enable-udprelay` (the path proven on the phone).
* **Second cause (fixed): sing-box `"type": "local"` DNS.** Standalone sing-box (no SFA platform interface) reads
  `/etc/resolv.conf`; Android has none → falls back to `127.0.0.1:53`/`[::1]:53` → every lookup of a proxy-server
  hostname or direct domain fails (reproduced here by hiding resolv.conf: "read udp [::1]:53: connection refused").
  The current subscription is IP-only so this didn't bite today, but any hostname server would fail. Now the
  `local` tag is a plain UDP server: the phone's resolver from `ConnectivityManager.getLinkProperties(activeNetwork)
  .dnsServers` (method `systemDns`; the app is excluded from its VPN so this is the real network) via
  `pickLocalDns()`, else 8.8.8.8.
* Checked and **not** a problem: exec permissions/linking (same mechanism as mihomo; PIE, API-24 symbols),
  netlink/package-manager access (sing-box only warns), Clash API surface, config validity (`sing-box check` OK).

## Cores (official GitHub release builds, android-arm64)
| core | version | asset | in APK as |
|---|---|---|---|
| sing-box | **v1.14.7** (latest stable, 2026-12-01) | `sing-box-1.14.7-android-arm64.tar.gz` | `lib/arm64-v8a/libsingbox.so` |
| mihomo (default since 2.1.0) | **v1.19.34** (latest stable) | `mihomo-android-arm64-v8-v1.19.34.gz` | `lib/arm64-v8a/libmihomo.so` |
| tun2socks | badvpn tun2socks (v2rayNG build, same binary NeonVPN v1.x shipped) | from `neonvpn/packages/flutter_v2ray` | `lib/arm64-v8a/libtun2socks.so` |

Both core binaries are PIE, linked only against `libc.so/libdl.so/liblog.so` and use only API-24-era libc symbols
(checked with `readelf`). The raw downloads are kept in `dl/` (incl. linux-arm64 builds used for config checks).
Since 2.3.1+10 the Mihomo core is fetched by CI (latest stable, see above); locally put the official
android-arm64 build at `android/app/src/main/jniLibs/arm64-v8a/libmihomo.so` (cores/README.md).

## Architecture
```
Flutter (lib/)                                     Android (android/app/src/main/kotlin/…)
 SubscriptionStore  ── fetch hidden sub on every open/resume, cache last good copy (shared_preferences)
 links.dart         ── ss/SS-2022, hysteria2/hy2, vless, vmess, trojan → Node
 configs.dart       ── Node → sing-box JSON / mihomo YAML
 VpnController ──writeConfig/start──▶ NeonVpnService (VpnService, foreground, specialUse "vpn")
                                        └ ProcessBuilder: libsingbox.so run -c … | libmihomo.so -d … -f …
               ◀──── Clash API 127.0.0.1:19090 (per-session secret): delay tests, select
               ──establish──────────▶ VpnService.Builder (10.x-free 26.26.26.1/30 + da26:2626::1/126,
                                        routes 0.0.0.0/0 + ::/0, DNS 1.1.1.1/8.8.8.8,
                                        addDisallowedApplication(own package) → core traffic can't loop)
                                        └ libtun2socks.so --sock-path (TUN fd sent over LocalSocket)
                                          → SOCKS5 127.0.0.1:10808 → core; UDP: mihomo --enable-udprelay
                                            (raw SOCKS-UDP to :10808), sing-box --socks5-udp (UDP ASSOCIATE)
 IP check ── HTTP proxy 127.0.0.1:10808 (the app itself is outside the VPN) → api.ip.sb / ipwho.is / ipinfo / freeipapi
```
* Both configs expose the same surface: mixed inbound `127.0.0.1:10808`, Clash API `127.0.0.1:19090`, nodes tagged
  `n0..nN`, url-test group `auto` (1 min, tolerance 80 ms) and selector `proxy = [auto, n0..]` (default `auto`).
* DNS: phone DNS → TUN → tun2socks → core. sing-box: `sniff` + `hijack-dns` → TCP DNS 1.1.1.1 via `proxy`,
  `ipv4_only`; direct lookups via UDP to the phone's own resolver (see findings). mihomo: `DST-PORT,53,dns-out` (`type: dns` proxy) → `tcp://1.1.1.1#proxy`, `tcp://8.8.8.8#proxy`, ipv6 off.
  Proxy server hostnames: mihomo `system`; sing-box UDP to the phone's resolver (never `type: local`). Private ranges go direct.
* Connect flow (`VpnController._connect`): notification permission (Android 13+) → VPN consent → wait for the sub
  refresh (≤6 s, ≤20 s with no cache) → write config → start core (service waits for port 10808) → Clash API ready →
  delay-test every node in parallel (`/proxies/nX/delay`, 5 s, retry round 9 s) → `proxy=auto`, pin the fastest if
  `auto` isn't on a live node → establish TUN → exit-IP lookup through the tunnel; if that fails, pin the next
  fastest nodes one by one (≤4). Fail-over afterwards: url-test `auto` inside the core (works with the UI closed) +
  a 30 s watchdog while the app is open (2 failed checks → re-test, pin fastest).
* Always-on VPN / system restart of the service: reuses the last written config and lets `auto` choose.
* Stale core/tun2socks processes from a killed app process are killed via pid files on the next start.

## Hidden subscription
`kDefaultSubUrl` in `lib/core/subscription.dart`. Never shown in the UI; the settings sheet only shows
"Servers: automatic · N available · Updated X ago" and an Update button. When connected the refresh goes through
the tunnel first (the app is excluded from its own VPN), else direct.
Parser notes: hysteria2 links with a bare-IP host and no `sni` are treated as `insecure` (self-signed deployments –
verification against an IP can't succeed). Links Xray-only features (xhttp, kcp, quic, tcp+http header, VLESS
`encryption≠none`) are skipped.

## UI
`lib/ui/globe.dart` – CustomPainter glass globe (tilted wireframe incl. faint back side, dotted continents with
depth shading, specular highlight, rim light, halo). Rotation speed/glow ease toward per-state targets
(idle 0.18 rad/s, connecting 2.6 + pulse + orbiting arc, connected 0.45), colour cross-fades violet → amber →
mint (→ pink while disconnecting), ripples on connect (outward) / disconnect (inward), press-scale.
`lib/ui/glass.dart` – frosted `Glass` panel (BackdropFilter blur, translucent gradient, light edge) and drifting
aurora background. Font: Vazirmatn (OFL, bundled). v2.1.0 light theme – see above. UI imports `package:material_ui` (material.dart is deprecated in
Flutter 3.50).

## Build (this sandbox, linux-arm64 host) – same toolchain as NeonVPN v1.x
```
ln -sfn /workspace/work/neonvpn-cache/sdk /tmp/sdk
setsid nohup python3 /tmp/sdk/tools/authproxy.py >/tmp/authproxy.log 2>&1 </dev/null & disown
sudo apt-get update && sudo apt-get install -y qemu-user binutils xz-utils file && sudo dpkg --add-architecture amd64 \
  && sudo apt-get update && sudo apt-get install -y libc6:amd64 libstdc++6:amd64
./bg.sh /tmp/an.log 'flutter analyze; export NO_PROXY=127.0.0.1,localhost; flutter test'
./bg.sh /tmp/build.log 'flutter build apk --release --target-platform android-arm64 --build-name 2.2.0 --build-number 6'
cp build/app/outputs/flutter-apk/app-release.apk NeonVPN-v2.2.0-arm64.apk
# preview PNGs (real fonts, shadows on): needs fonts-noto-color-emoji for the flag
PREVIEW_OUT=$PWD flutter test test/preview_test.dart   # -> preview_home.png, preview_splash.png, preview_settings.png, preview_about.png
```
(`bg.sh` = detached runner, exit code → `<log>.rc`.) All host workarounds from `neonvpn/BUILD_NOTES.md` apply
(aarch64 aapt2 override, qemu gen_snapshot, no NDK, libflutter strip, `shared_preferences_android` 2.4.28 pin).
`keepDebugSymbols` lists only libmihomo/libsingbox/libtun2socks (already stripped, must stay byte-identical); since 2.3.1+9 everything else (libflutter.so) is stripped by AGP with ndkVersion 28.2.13676358 (CI installs it). The old `"**/*.so"` pattern is what left libflutter.so unstripped (170 MB) in 2.3.0/2.3.1+8.

Config check against real binaries (linux-arm64 builds of the same releases):
`dart run tool/gen_configs.dart test/fixtures_all.txt /tmp/cfg && dl/sing-box-1.14.7-linux-arm64/sing-box check -c /tmp/cfg/singbox.json && dl/mihomo-linux-arm64-v1.19.34 -d /tmp/mh -t -f /tmp/cfg/mihomo.yaml`

## v2.0.0 verification (2026-12-03, sandbox – no device available)
- `flutter analyze`: no issues. `flutter test`: 22 passed (`test/parsers_test.dart` 21 parser/generator tests,
  `test/widget_test.dart` home + settings sheet smoke test, asserts the sub URL never renders).
- Generated configs for the live subscription and for `test/fixtures_all.txt` (reality+vision, ws+tls+ed, grpc,
  httpupgrade, trojan-ws, vmess-ws-tls, hy2 obfs+port hopping, ss obfs, SS-2022) pass `sing-box check` (1.14.7) and
  `mihomo -t` (1.19.34).
- Ran both cores (linux-arm64 builds) with the generated live-sub config on this host: Clash API `/version`,
  `/proxies/nX/delay`, `PUT /proxies/proxy`, `/proxies/auto` all behave as the app expects on **both** cores; the
  SS-2022 server answered (sing-box 649–752 ms, mihomo 253 ms) and `api.ip.sb/geoip` + `ipwho.is` through the
  mixed inbound (SOCKS and HTTP) returned a DE exit IP.
  Note: sing-box `/group/auto/delay` returns `{}` – the app therefore tests each node via `/proxies/nX/delay`.
- Live-sub findings: the 2 `vless … type=tcp&flow=xtls-rprx-vision` links have **no `security`/`pbk`/`sni`** but the
  servers speak TLS with a www.amazon.com certificate (REALITY dest) – they can't work in any client as published
  (both cores: "vision: not a valid supported TLS connection"); the delay test skips them. The hysteria2 servers
  time out here (UDP is not available in this sandbox) – untested.
- APK: `aapt2 dump badging` → `com.neonvpn.neonvpn` versionCode 4 / versionName 2.0.0, label "Neon VPN", min 24,
  target 36; manifest has extractNativeLibs=true, VpnService with BIND_VPN_SERVICE + specialUse "vpn".
  `apksigner verify`: v2 OK, cert SHA-256 `fa173501f35d210427561233f2df7ffd60bbde287a21fcd08ab16b94f3a72794`
  = NeonVPN v1.2 cert. `zipalign -c -P 16 4` OK. libsingbox.so / libmihomo.so inside the APK are byte-identical to the
  official release binaries.
- Not testable here: anything on a device (VPN consent flow, tun2socks + TUN, exec from nativeLibraryDir on the
  phone's Android version, notification permission, globe animation smoothness, always-on VPN restart).

## v2.1.0 verification (2026-12-03, sandbox – no device available)
- `flutter analyze`: no issues. `flutter test`: 43 passed, 1 skipped (`test/preview_test.dart`, runs only with
  `PREVIEW_OUT` set). New `test/v21_test.dart`: maskIp (IPv4, IPv6, IPv4-mapped, non-IP, no leak), Persian strings
  (status words, fa default + RTL, full fa/en key coverage, Persian digits), core default/migration (fresh → mihomo,
  saved sing-box → mihomo once, later sing-box choice kept), `/connections` traffic parsing + meter + formatting,
  sing-box DNS fix. `test/widget_test.dart`: Persian/RTL home, connected state (masked IP, traffic cards), 3 s splash.
- APK `NeonVPN-v2.1.0-arm64.apk`: `aapt2 dump badging` → `com.neonvpn.neonvpn` versionCode **5** / versionName
  **2.1.0**, min 24, target 36, native-code arm64-v8a, icon `mipmap-anydpi-v26/ic_launcher.xml` (+ all mipmap
  densities). `apksigner verify`: v2 OK, cert SHA-256 `fa173501f35d210427561233f2df7ffd60bbde287a21fcd08ab16b94f3a72794`
  (same key as v1.x/v2.0.0). `zipalign -c -P 16 4` OK. libsingbox.so / libmihomo.so byte-identical to the jniLibs copies.
  The bundled tun2socks binary lists `--socks5-udp` in its usage strings (needed for the sing-box UDP fix).
- Previews (`preview_home.png` connected/Persian, `preview_settings.png`, `preview_splash.png`) rendered after the
  last lib/ change.
- Not testable here: everything on a device – in particular the sing-box UDP/DNS fix end to end (TUN + tun2socks
  `--socks5-udp`), live traffic cards with real traffic, `uidTraffic` fallback, system DNS lookup, splash smoothness,
  notification texts, always-on restart + native core migration, adaptive icon on the launcher. Country name in the
  IP card comes from the geo-IP API (English even in Persian mode).

## v2.2.0 verification (2026-12-03, sandbox – no device available)
- `flutter analyze`: no issues. `flutter test`: 49 passed, 1 skipped (preview). New `test/v22_test.dart`: about
  constants (version 2.2.0 / build 6, maker, links), fa/en strings incl. «ساخته شده توسط saeedbzdev» / "Made by
  saeedbzdev", `openUrl` passes only https to the channel, maker box (visible, under the IP card, on screen, no
  overflow, tap → t.me link), settings → About (fa: name, version, maker, GitHub + Telegram taps → channel), About in
  English + failed-link snackbar. `widget_test.dart` splash test now 4 s + maker line + glass Telegram icon.
- APK `NeonVPN-v2.2.0-arm64.apk` (sha256 `a8f980bfa814bd0479f5057994e4bbd6caf681c06e385f7d125b963829b5041e`):
  `aapt2 dump badging` → versionCode **6** / versionName **2.2.0**, min 24, target 36, arm64-v8a, icon
  `mipmap-anydpi-v26/ic_launcher.xml`. `apksigner verify`: v2 OK, cert SHA-256
  `fa173501f35d210427561233f2df7ffd60bbde287a21fcd08ab16b94f3a72794` (same key). `zipalign -c -P 16 4` OK. Manifest
  `<queries>` contains VIEW + BROWSABLE + https. libsingbox/libmihomo identical to jniLibs. Note: build-tools 36.0.0
  aapt2/zipalign are x86_64 – use the aarch64 ones in `build-tools/35.0.0` for checks.
- Previews (after the last lib/ change): `preview_home.png` (connected, Persian, maker box), `preview_splash.png`
  (t ≈ 3.3 s, maker line), `preview_settings.png` (About row), `preview_about.png`; `icons/launcher_preview.png`.
- Not testable here: link opening on a device (Telegram app vs. browser chooser, Android 11+ visibility), how each
  launcher masks/scales the new adaptive icon, themed icon on Android 13+, splash timing on a real device, plus
  everything listed under v2.1.0.

## v2.3.1 (2026-12-08, local only — not built/pushed)
- Root cause Method 2: sing-box rejected the whole config on `fp=unsafe` ("unknown uTLS fingerprint"); Mihomo config was valid, so on Mihomo the empty list came from the download on the phone. Fixes: fingerprint normalisation per core, per-core buildability filter, stricter per-line validation, subscription fetch fallbacks (alt UAs, DoH + connect-by-IP keeping SNI), longer first-list wait. New test/v231_test.dart (+ gitignored test/local_fixtures/method2_sub.txt). analyze clean, 72 pass / 1 skip. Method 2: 34 parsed, sing-box 31, mihomo 34.

## v2.3.1 additions (2026-12-08, user-approved) — Method 4 + method card
- **Method 4 «روش چهارم» / "Method 4"** (index 3, `kMethodCount = 4`): two public lists (hysteria2 + wireguard from a
  GitHub collector) merged into one method. `methodSources(m)` → per list the mirror URLs in order (raw.githubusercontent
  first, jsDelivr CDN second), XOR-obfuscated in `_encMulti` like the others (never in plain text, never rendered).
  `SubscriptionStore.refresh` fetches the lists in parallel (each: mirrors in order, each mirror with the existing
  UA / DoH fallbacks via `_download`), merges the bodies with `mergeSubBodies` (base64 decoded, line dedupe; node dedupe
  in `parseSubscription`), a failed list is left out, cache `sub_body_m3`. Refreshed on open/resume like the others.
- Real lists (local only, test/local_fixtures/m4_*.txt, gitignored): 44 lines → 19 nodes (14 hy2, 5 wireguard; the rest are
  same-server duplicates), sing-box 19, mihomo 19; both configs pass `sing-box check` 1.14.7 and `mihomo -t` 1.19.34.
- **Method card**: the four buttons sit in one `PremiumGlassCard` (glass.dart: frosted blur 22, translucent fill, gradient
  rim, top highlight, soft shadow, accent = selected method's colour); buttons = icon over label, Liquid Glass + selection
  rim. Row follows text direction (RTL: Direct right-most). Home column is now a scroll-if-needed layout
  (LayoutBuilder + SingleChildScrollView + IntrinsicHeight) and the globe uses 0.22 × height below 700 dp, so 360×640 fits
  in fa and en, connected and idle. Preview previews-v2.3.1/preview_home.png.
- Tests: new test/v231_m4_test.dart; total 79 passed, 1 skipped (preview).

## v2.3.1+9 lists update (2026-12-08 ~11:10 +0330, local only — not built/pushed)
- Method 2 → 4n0nymou3/multi-proxy-config-fetcher configs/proxy_configs.txt; Method 4 → patterniha/Free-Configs configs.txt.
  Each: raw.githubusercontent first, jsDelivr `/gh/<owner>/<repo>@main/<path>` second. All four methods now in one
  XOR table `_encSources` (method → lists → mirrors). Old cdn.mechanicfkkhk.shop and both 10ium lists removed.
  Replaced methods cache under new keys `sub_body_m1_l2` / `sub_body_m3_l2`; old `sub_body_m1/_m3` removed on load.
- Connect: `pickCandidates` (configs.dart) = buildable for the core → de-dupe per backend → protocols round-robin →
  light shuffle → cap `kMaxCandidates = 64`. Delay tests in parallel, 4 s (retry 8 s only if none passed), stop
  waiting 0.7 s after 6 servers passed. Parse cap `kMaxNodesPerMethod` 120 → 600.
- Server names of the candidates are pre-resolved over DoH by IP (`preResolve`, ≤4 s total, private/poisoned answers
  like 10.10.34.x dropped) and put into mihomo `hosts` (+ dns.use-hosts) / a sing-box `hosts` DNS server used via
  per-outbound `domain_resolver: pre`. SNI/Host unchanged; unresolved names fall back to the old system resolver.
- Parser: loopback/private/CGNAT/link-local servers dropped (`isLocalAddress`; e.g. 40 "SNI spoofing" 127.0.0.1
  entries in Method 4); Node.key now includes SNI + Host (different workers behind one CDN IP were merged before);
  Xray fp names `hellochrome_120` → chrome.
- Counts (2026-12-08 lists): M2 parsed 446 (vless 90, ss 137, hy2 86, trojan 3, vmess 130), sing-box 433, mihomo 446,
  candidates 64/64. M4 parsed 46 vless, sing-box 42 (4 xhttp), mihomo 46, candidates 42/46. Full lists and
  candidate sets pass sing-box 1.14.7 check + mihomo 1.19.34 -t. Sandbox mihomo delay test: M2 42/64, M4 19/46.
- Compressed cores: NOT done (not feasible). Cores run with ProcessBuilder from nativeLibraryDir; targetSdk 36. Since
  Android 10, apps targeting ≥29 can't execve files in their writable data dir (SELinux denies execute on app_data_file),
  so cores unpacked to filesDir would fail on Android 10–15. Kept as jniLibs (extractNativeLibs). APK estimate with the
  strip fix ≈ 60 MB; ~45 MB would need dropping one core / per-core APK splits.
- Tests: new test/v231_lists_test.dart; analyze clean; 91 passed / 1 skipped.
