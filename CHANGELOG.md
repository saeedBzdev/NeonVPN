# Changelog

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
