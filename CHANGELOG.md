# Changelog

## [2.2.1] - 2026-12-23

Version 2.2.1 (build 16).

- **My servers, separate from subscriptions.** «Servers» now lists only the servers you added yourself; subscription servers stay in the picker. Home has a new **My servers** tile next to Mihomo / Aether / OpenVPN with the server count, and it opens the list. Servers are no longer merged with subscription nodes.
- **Test ping works without a VPN connection.** The delay is measured with parallel TCP connects (domain names are resolved over DoH; up to 16 at a time, 3-second timeout). UDP-only protocols (Hysteria2, TUIC, WireGuard) cannot be measured this way and are shown as "untested", not failed. The result is saved so the list stays ping-sorted.
- **Remove weak/broken servers.** After a ping round, one chip removes every server that failed or is above 900 ms, behind a confirmation dialog and with a result snackbar. Untested servers are never removed.
- **`aether://` share links (full support).** e.g. `aether://162.159.198.37:443?protocol=masque&scan=balanced&ip=v4&transport=h2#A`: `protocol` (masque / wg / gool), `scan`, `ip`, `transport` (h2 / h3), `sni` and the name after `#` are all read. An added link becomes the Aether profile: the matching Aether mode (WARP HTTP/2 or HTTP/3, WireGuard, gool) is selected and `--peer`, `--scan`, `--ip` are passed to the native engine. A link that mixes `aether://` with ordinary share links adds all of them. Unknown/unsupported options show a clear message instead of being skipped silently; the Aether tab also accepts several links or an `aether.toml`.
- **Dark / light theme.** A toggle at the top of home switches between the light and a new dark palette; the choice is saved (`neon_dark`) and restored on the next start.
- **Performance & polish.** Ping tests run in parallel, a disconnected ping round no longer logs per-server chatter, fewer rebuilds while pinging, and the add-servers sheet surfaces the parser's own error for `aether://` and unsupported inputs.
- All tests pass (unit + widget), `flutter analyze` is clean.

**فارسی:** نسخه‌ی ۲٫۲٫۱: «سرورهای من» جدا از اشتراک‌ها. حالا فهرست «سرورها» فقط سرورهایی را نشان می‌دهد که خودتان اضافه کرده‌اید و سرورهای اشتراک در انتخابگر می‌مانند. در صفحه‌ی اصلی کنار میهومو/اتر/OpenVPN کاشی «سرورهای من» با تعداد سرورها اضافه شده که همین فهرست را باز می‌کند. «تست پینگ» بدون اتصال VPN کار می‌کند: تأخیر با اتصال‌های TCP موازی اندازه‌گیری می‌شود (دامنه‌ها با DoH، تا ۱۶ تای هم‌زمان با مهلت ۳ ثانیه)؛ پروتکل‌های UDPمحور (Hysteria2، TUIC، WireGuard) قابل اندازه‌گیری نیستند و «تست‌نشده» نشان داده می‌شوند نه ناموفق. بعد از تست پینگ، یک دکمه سرورهای ناموفق یا بالای ۹۰۰ میلی‌ثانیه را با تأیید و پیام نتیجه حذف می‌کند. لینک‌های `aether://` کامل پشتیبانی می‌شوند: پروتکل (masque / wg / gool)، scan، ip، transport (h2 / h3)، sni و نام بعد از # خوانده می‌شوند، حالت مناسب Aether انتخاب و `--peer`/`--scan`/`--ip` به موتور منتقل می‌شود؛ ورودی ترکیبی `aether://` و لینک‌های معمولی همه را اضافه می‌کند و گزینه‌های ناشناخته پیام خطای روشن می‌دهند. کلید تغییر تم تاریک/روشن بالای صفحه‌ی اصلی اضافه شده و انتخاب کاربر ذخیره می‌شود. تست پینگ موازی و بدون لاگ اضافه سریع‌تر است و همه‌ی تست‌ها و آنالیز سبز هستند.
## [2.2.0] - 2026-12-23

Version 2.2.0 (build 15).

- **Add servers: your own servers, next to the subscriptions.** Settings → «Servers & Add servers» opens «My servers», where you can add your servers and pick which one to use.
- «Add servers» sheet with four tabs — **URL** (an `http://`/`https://` address or a server hostname; «Paste from clipboard»), **Text** (paste the content), **File** (pick a text file up to 2 MB) and **Aether** (paste/choose an `aether.toml` identity: it becomes a WireGuard server) — plus «Add manually», «Scan QR code» (camera, the permission is asked on first use), «QR from image» (decode a QR from the gallery), «Import WireGuard .conf» and an optional name field.
- One import accepts share links (`vless://`, `vmess://`, `ss://`, `trojan://`, `hysteria2://`, `tuic://`), Base64 subscriptions, JSON (SIP008 and v2rayN), Clash YAML and WireGuard `.conf`; one input can add several servers at once, and the optional name is applied to each («Bundle · One»). Invalid or unsupported items are skipped and a clear message says why (empty input, bad URL, fetch failed, no valid server, QR not found, camera permission denied…).
- **Add manually:** the full native configuration form — protocol, server, port, password/UUID, encryption method, transport, security (TLS/Reality), SNI, ALPN, fingerprint, Reality key/short id, plugin, WireGuard keys/addresses/reserved/MTU — with the required fields checked before saving.
- **My servers & ping:** added servers are stored on the device, merged into the picker together with the subscription servers, and can be deleted one by one or all at once. «Test ping» measures every server (while connected) and shows the delay; the list sorts by ping (low → high, fastest first) or by name.
- Implementation detail: pure-Dart `yaml` package for Clash configs and ZXing core (pure Java, no native library) for QR decoding; the APK keeps its arm64 layout and the size limit.
- Mihomo, Aether and OpenVPN engines and all existing methods behave as in 2.1.0.

**فارسی:** نسخه‌ی ۲٫۲٫۰: اضافه کردن سرورهای خودتان کنار اشتراک‌ها. از تنظیمات → «سرورها و افزودن سرور» به «سرورهای من» می‌روید و سرورهایتان را اضافه و انتخاب می‌کنید. شیت «افزودن سرور» چهار تب دارد: نشانی (آدرس http/https یا دامنه، با «چسباندن از کلیپ‌بورد»)، متن، فایل (تا ۲ مگابایت) و اتر (فایل هویت aether.toml که به یک سرور WireGuard تبدیل می‌شه)؛ به‌علاوه‌ی «افزودن دستی»، «اسکن کد QR» (دوربین؛ اجازه بار اول پرسیده می‌شه)، «QR از تصویر» (از گالری)، «ورود فایل WireGuard .conf» و فیلد نام (اختیاری). هر ورودی می‌تونه چند سرور اضافه کنه: لینک‌های اشتراک (vless، vmess، ss، trojan، hysteria2، tuic)، Base64، JSON (SIP008 و v2rayN)، Clash YAML و WireGuard .conf؛ نام دلخواه روی همه‌ی سرورهای همون ورودی اعمال می‌شه و موردهای نامعتبر رد می‌شن با پیام روشن. «افزودن دستی» فرم کامل پیکربندی (پروتکل، سرور، پورت، رمز/UUID، رمزنگاری، شبکه، امنیت و TLS/Reality، کلیدها، آدرس‌ها، reserved و MTU) را با بررسی فیلدهای لازم دارد. سرورهای اضافه‌شده روی دستگاه ذخیره می‌شن، کنار سرورهای اشتراک در انتخابگر می‌آن و قابل حذف‌اند؛ دکمه‌ی «تست پینگ» (وقتی وصل هستید) تأخیر همه را می‌سنجد و لیست بر اساس پینگ (کم به زیاد) یا نام مرتب می‌شه. هسته‌های میهومو، اتر و OpenVPN و بقیه‌ی روش‌ها مثل ۲٫۱٫۰ کار می‌کنن.

## [2.1.0] - 2026-12-20

Version 2.1.0 (build 14).

- **New engine: OpenVPN.** A third engine next to Mihomo and Aether, connecting to the free public servers of the VPN Gate project (University of Tsukuba).
  - Server list updated automatically every 30 minutes while the app is open, and on connect when older. Sources, in order: the session-verified pool of GeorgeXie2333/vpngate-list-mirror (GitHub, then the jsDelivr CDNs), its latest VPN Gate snapshot, 0x1381/ovpn-pipeline, and the official VPN Gate API. The last good list is kept for offline starts.
  - Connect tries 16 servers, four at a time, TCP port 443 first, and uses the first one that really carries traffic, so you are online quickly; the others stay as spares. When the tunnel stalls the engine moves to a spare on its own; if every spare fails, the app reconnects with a fresh list.
  - **Fastest server, in the background.** Once connected, the engine checks 10 spare servers (real VPN sessions, started a little apart, at most two per /24 network) with a small download each (256 KB or 4 seconds, one after another, about 3 MB in total) and measures their latency. It moves to the fastest only when it is clearly faster than the current server (at least 30 % and 32 KB/s more, and at least 64 KB/s): new connections go to the new server at once, open ones finish on the old one, and the tunnel never goes down. The measured order becomes the order of the spares. The check runs again 15 seconds after a failover and every 20 minutes while connected.
  - The engine card shows the server in use and its measured speed.
  - Faster name lookups inside the tunnel: two DNS servers asked at once, lost answers asked again quickly, answers cached.
  - VPN Gate servers: TCP and UDP, AES-128-CBC with SHA1 (with a data-ciphers fallback for other configs), the shared vpn / vpn login.
  - Configs are treated as data: only plain client settings are kept; scripts, plugins, management, file and route directives are removed before use.
  - Built from source in this repository (`cores/ovpn`, libovpn.so, about 3.5 MB in the APK): ooni/minivpn (GPL-3.0-or-later) with small fixes for VPN Gate / SoftEther servers, and the gVisor userspace network stack. Mihomo stays the front core, exactly as with Aether.
- Engine picker: Mihomo | Aether | OpenVPN on one row, sized for 360 dp phones; Settings shows the OpenVPN server count with an update button.
- Mihomo, Aether and all existing methods behave as in 2.0.0.
- Licences: new components and the server-list sources are listed in Settings → Licence and THIRD_PARTY_NOTICES.md.

**فارسی:** نسخه‌ی ۲٫۱٫۰: هسته‌ی سوم OpenVPN کنار میهومو و اتر، با سرورهای رایگان و عمومی وی‌پی‌ان گیت. لیست سرورها هر ۳۰ دقیقه خودکار به‌روز می‌شه (با چند منبع پشتیبان و نگه‌داشتن آخرین لیست سالم)؛ موقع اتصال ۱۶ سرور (اول TCP پورت ۴۴۳) چهارتا چهارتا تست می‌شن و اولین سروری که واقعاً ترافیک رد کنه انتخاب می‌شه تا سریع وصل بشی، و بقیه ذخیره می‌مونن؛ اگه اتصال گیر کنه خودکار به سرور بعدی می‌ره. بعد از اتصال، در پس‌زمینه سرعت ۱۰ سرور ذخیره با یه دانلود کوچیک (حدود ۲۵۶ کیلوبایت هر کدوم) سنجیده می‌شه و فقط اگه یکی به‌وضوح سریع‌تر باشه (دست‌کم ۳۰٪) بدون قطع شدن اتصال به اون می‌ره؛ این بررسی هر ۲۰ دقیقه و بعد از هر جابه‌جایی تکرار می‌شه. سرعت سرور فعلی کنار نام سرور نمایش داده می‌شه. کانفیگ‌ها قبل از استفاده پاک‌سازی می‌شن و دستورهای خطرناک حذف می‌شن.

## [2.0.0] - 2026-12-12

Version 2.0.0 (build 12).

- **Engines.** Mihomo stays the front core; Aether v2.5.0 (CluvexStudio/Aether, AGPL-3.0, the author's official prebuilt release) is the second engine, chained behind Mihomo's local SOCKS:
  - WARP — MASQUE over HTTP/3 or HTTP/2, or classic WireGuard.
  - gool — WireGuard inside MASQUE, exit through a public NAT64 (NL / GB / FI / US, or off).
  - Psiphon — inside WARP, WARP through Psiphon, or Psiphon only (psiphon-tunnel-core from the Aether release).
  - Tor — inside WARP, WARP through Tor, or Tor only; bridges obfs4 / webtunnel / snowflake through lyrebird (auto, always or never, or your own bridge line).
- **Aether settings:** NAT64 exit (`--nat64`), handshake through Psiphon in a region (`--handshake-via`, HTTP/3), MASQUE server names (`--masque-sni`), Tor bridges.
- New liquid-glass engine icons (Mihomo, Aether, WARP, gool, Psiphon, Tor), drawn in-app.
- Smart reconnect when the network changes (Wi-Fi ↔ mobile, network back), the tunnel stays up meanwhile.
- Quick Settings tile: connect / disconnect with the last engine.
- Per-app split tunneling (only selected apps, or all but selected apps).
- Licence: Neon VPN is AGPL-3.0; bundled components and their licence texts are shown in Settings → Licence.
- Telegram channel: https://t.me/neonappsupdate
- Smaller code: R8 enabled for the release build.

**فارسی:** نسخه‌ی ۲٫۰٫۰: هسته‌ی دوم اتر ۲٫۵٫۰ پشت میهومو با حالت‌های وارپ (HTTP/3، HTTP/2، WireGuard)، گول با خروجی NAT64، سایفون (درون وارپ، وارپ از سایفون، فقط سایفون) و تور (درون وارپ، وارپ از تور، فقط تور، با پل‌های obfs4 / webtunnel / snowflake)؛ تنظیمات اتر، آیکون‌های شیشه‌ای جدید، اتصال دوباره‌ی هوشمند، کاشی تنظیمات سریع، تونل‌زنی جداگانه برای هر برنامه، نمایش مجوزها و کانال تلگرام t.me/neonappsupdate.

## [1.0.0] - 2026-12-08

First public release of Neon VPN.

<p>
  <img src="https://raw.githubusercontent.com/saeedBzdev/NeonVPN/main/docs/screenshots/home.jpg" width="270" alt="Home">
  <img src="https://raw.githubusercontent.com/saeedBzdev/NeonVPN/main/docs/screenshots/settings.jpg" width="270" alt="Settings">
</p>

- One-tap connect: public server lists are downloaded, latency-tested and the best servers are used automatically.
- Four connection methods: Direct, Method 2, Method 3, Method 4.
- Protocols: VLESS (Reality / TLS / WS / gRPC / HTTPUpgrade / xhttp), VMess, Trojan, Shadowsocks, Hysteria2, TUIC, WireGuard / WARP.
- Mihomo core (latest stable at build time, SHA-256 verified).
- Server names resolved over DoH before connecting, parallel server tests.
- Full-device TUN tunnel with live speed and data usage.
- English UI by default; Persian (RTL) selectable in Settings.
- arm64 only, Android 7.0+, about 34 MB.

**فارسی:** اولین نسخه‌ی عمومی نئون وی‌پی‌ان. اتصال با یک لمس، چهار روش اتصال، پشتیبانی از VLESS / VMess / Trojan / Shadowsocks / Hysteria2 / TUIC / WireGuard، هسته‌ی Mihomo، زبان پیش‌فرض انگلیسی و فارسی از تنظیمات.
