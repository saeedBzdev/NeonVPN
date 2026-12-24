# NeonVPN — VPN Client for Android · نئون وی‌پی‌ان

A simple VPN client for Android built on the [Mihomo](https://github.com/MetaCubeX/mihomo) core, with [Aether](https://github.com/CluvexStudio/Aether) as a second engine (Cloudflare WARP over MASQUE, gool, Psiphon and Tor) and, since 2.1.0, an OpenVPN engine for the public [VPN Gate](https://www.vpngate.net) servers. Tap once: the app fetches public server lists, tests them, and connects to the best ones — or brings up the Aether mode you picked.

🌐 **Website / وبسایت:** [saeedbzdev.cv/neon-vpn](https://saeedbzdev.cv/neon-vpn/) · [saeedbzdev.github.io](https://saeedbzdev.github.io/)

<p align="center">
  <img src="docs/screenshots/home.jpg" width="270" alt="Home: engine picker (Mihomo / Aether)">
  <img src="docs/screenshots/split.jpg" width="270" alt="Per-app split tunneling">
</p>

## Features

- One-tap connect with automatic download, latency testing and server selection
- Four connection methods (Direct, Method 2, Method 3, Method 4)
- VLESS (Reality / TLS / WS / gRPC / HTTPUpgrade / xhttp), VMess, Trojan, Shadowsocks, Hysteria2, TUIC, WireGuard / WARP
- Server names pre-resolved over DoH (resists poisoned DNS), parallel tests, several healthy servers kept
- Full-device TUN tunnel with live speed and data usage
- **2.0.0 — engines:** Mihomo (server lists) or Aether v2.5.0, always behind Mihomo:
  - WARP: MASQUE over HTTP/3 or HTTP/2, or classic WireGuard
  - gool: WireGuard inside MASQUE with a NAT64 exit (NL / GB / FI / US / off)
  - Psiphon: inside WARP, WARP through Psiphon, or Psiphon only
  - Tor: inside WARP, WARP through Tor, or Tor only, with bridges (obfs4 / webtunnel / snowflake via lyrebird)
  - Aether settings: NAT64 exit, handshake via Psiphon (`--handshake-via`), MASQUE SNI, Tor bridges
- **2.1.0 — OpenVPN engine:** free public VPN Gate servers, list updated every 30 minutes (GeorgeXie2333/vpngate-list-mirror verified pool via GitHub / jsDelivr, 0x1381/ovpn-pipeline, VPN Gate API as fallbacks); connects to the first working server (TCP 443 first), then speed-checks 10 spares in the background and moves to a clearly faster one without dropping the tunnel; spares and automatic switch when the tunnel stalls; configs sanitised before use. VPN Gate servers are run by volunteers: use end-to-end encryption (HTTPS) for anything sensitive.
- **2.0.0:** smart reconnect on network changes, Quick Settings tile, per-app split tunneling, licences shown in the app
- English UI by default, Persian (RTL) selectable in Settings; neon / glass design, arm64 only (Android 7.0+)

## Install

Download the APK from [Releases](https://github.com/saeedBzdev/NeonVPN/releases). Android 7.0+ (API 24), arm64.

## Build

GitHub Actions downloads Mihomo v1.19.34 and the official prebuilt Aether v2.5.0 release (Aether, psiphon-tunnel-core, lyrebird; all SHA-256 verified, nothing compiled from Rust), builds the OpenVPN engine `libovpn.so` from `cores/ovpn` with Go 1.24.11 (vet + tests first), runs analysis, Flutter and Kotlin tests (including `mihomo -t`), builds and signs the arm64 APK (≤ 60,000,000 bytes). Flutter 3.50.3, Go 1.24.11, JDK 17. Details: `cores/README.md`.

## Licence

Neon VPN is free software under the **GNU AGPL-3.0** (`LICENSE`). Bundled components and their licences (Aether AGPL-3.0, psiphon-tunnel-core GPL-3.0, lyrebird, Mihomo GPL-3.0, minivpn GPL-3.0-or-later in the OpenVPN engine, tun2socks BSD-3-Clause) are listed in `THIRD_PARTY_NOTICES.md` and in the app (Settings → Licence).

## Disclaimer

Servers come from free public lists and are not operated by the author; no guarantee of speed or availability. Use responsibly and according to your local laws.

## Author

Made by **saeedbzdev** · Telegram channel: [t.me/neonappsupdate](https://t.me/neonappsupdate)

---

<div dir="rtl">

# نئون وی‌پی‌ان (NeonVPN) — کلاینت VPN اندروید

**نئون وی‌پی‌ان (NeonVPN) — کلاینت VPN اندروید:** یک کلاینت وی‌پی‌ان ساده برای اندروید، بر پایه‌ی هسته‌ی [Mihomo](https://github.com/MetaCubeX/mihomo) و با هسته‌ی دوم [Aether](https://github.com/CluvexStudio/Aether) (وارپ کلودفلر، گول، سایفون و تور) و از نسخه‌ی ۲٫۱٫۰ هسته‌ی OpenVPN برای سرورهای عمومی [وی‌پی‌ان گیت](https://www.vpngate.net). فقط یک دکمه بزن؛ برنامه خودش سرورها رو دانلود می‌کنه، تست می‌کنه و به بهترینشون وصل می‌شه.

🌐 **صفحهٔ برنامه:** [saeedbzdev.cv/neon-vpn](https://saeedbzdev.cv/neon-vpn/) · [saeedbzdev.github.io](https://saeedbzdev.github.io/)

## ویژگی‌ها

- **اتصال با یک لمس:** سرورها خودکار دریافت، تست سرعت (پینگ) و انتخاب می‌شن.
- **چهار روش اتصال:** روش مستقیم، روش دوم، روش سوم و روش چهارم؛ اگه یکی جواب نداد، روش دیگه رو امتحان کن.
- **پروتکل‌ها:** VLESS (Reality، TLS، WS، gRPC، HTTPUpgrade، xhttp)، VMess، Trojan، Shadowsocks، Hysteria2، TUIC، WireGuard / WARP.
- **ضد فیلترینگ:** حل نام دامنه‌ی سرورها با DoH قبل از اتصال (در برابر DNS مسموم)، تست موازی سرورها و انتخاب چند سرور سالم.
- **تونل کامل دستگاه (TUN)** با نمایش سرعت و حجم مصرفی.
- **زبان:** پیش‌فرض انگلیسی، فارسی از تنظیمات قابل انتخاب؛ طراحی نئون و شیشه‌ای.
- **نسخه‌ی ۲٫۰٫۰ – هسته‌ها:** میهومو (لیست سرورها) یا اتر ۲٫۵٫۰: وارپ (HTTP/3، HTTP/2، WireGuard)، گول با خروجی NAT64، سایفون (درون وارپ، وارپ از سایفون، فقط سایفون) و تور (درون وارپ، وارپ از تور، فقط تور، با پل‌های obfs4 / webtunnel / snowflake).
- **نسخه‌ی ۲٫۱٫۰ – هسته‌ی OpenVPN:** سرورهای رایگان و عمومی وی‌پی‌ان گیت با به‌روزرسانی خودکار هر ۳۰ دقیقه، انتخاب سریع‌ترین سرور سالم (اول TCP پورت ۴۴۳)، سرورهای ذخیره و جابه‌جایی خودکار وقتی اتصال گیر کنه. سرورهای وی‌پی‌ان گیت داوطلبانه‌ان؛ برای کارهای حساس فقط از سایت‌های HTTPS استفاده کن.
- **نسخه‌ی ۲٫۰٫۰:** اتصال دوباره‌ی هوشمند هنگام عوض شدن شبکه، کاشی تنظیمات سریع، تونل‌زنی جداگانه برای هر برنامه، نمایش مجوزها در برنامه.
- فقط arm64.

## نصب

فایل APK رو از بخش [Releases](https://github.com/saeedBzdev/NeonVPN/releases) دانلود و نصب کن. نیازمند اندروید ۷ (API 24) یا بالاتر و پردازنده‌ی arm64 است.

## ساخت از سورس

ساخت نسخه‌ی نهایی با GitHub Actions انجام می‌شه (`.github/workflows/build.yml`):

1. Mihomo نسخه‌ی 1.19.34 و نسخه‌ی رسمی و آماده‌ی Aether 2.5.0 (به‌همراه psiphon-tunnel-core و lyrebird) رو دانلود و چک‌سام SHA-256 اون‌ها رو بررسی می‌کنه، و هسته‌ی OpenVPN (`cores/ovpn`) رو با Go 1.24.11 از سورس می‌سازه.
2. `flutter analyze` و تست‌ها رو اجرا می‌کنه (شامل `mihomo -t` روی کانفیگ‌های ساخته‌شده).
3. APK رو برای arm64 می‌سازه و با کلید انتشار امضا می‌کنه (کلید داخل Secrets مخزن است و هیچ‌وقت در گیت قرار نمی‌گیره).

ابزارها: Flutter 3.50.3، Go 1.24.11، JDK 17.

## سلب مسئولیت

این برنامه از فهرست‌های عمومی و رایگان سرور استفاده می‌کنه و هیچ سروری متعلق به سازنده نیست. سرعت و در دسترس بودن سرورها تضمینی نیست. استفاده از برنامه بر عهده‌ی کاربر و مطابق قوانین محل زندگی اوست.

## سازنده

ساخته شده توسط **saeedbzdev** — کانال تلگرام: [t.me/neonappsupdate](https://t.me/neonappsupdate)

</div>

---

## Third-party

- [Mihomo](https://github.com/MetaCubeX/mihomo) (GPL-3.0), bundled as `libmihomo.so`, downloaded unmodified from its official releases at build time.
- [Aether](https://github.com/CluvexStudio/Aether) v2.5.0 (AGPL-3.0), bundled as `libaether.so`, the author's official prebuilt release, unmodified.
- [psiphon-tunnel-core](https://github.com/Psiphon-Labs/psiphon-tunnel-core) (GPL-3.0) and [lyrebird](https://gitlab.torproject.org/tpo/anti-censorship/pluggable-transports/lyrebird) (BSD-3-Clause / GPL-3.0), bundled as `libpsiphon.so` / `liblyrebird.so` from the same Aether release.
- [tun2socks](https://github.com/ambrop72/badvpn) (BSD-3-Clause), from the v2rayNG build.
- OpenVPN engine `libovpn.so` (2.1.0): built from `cores/ovpn` (AGPL-3.0) with [minivpn](https://github.com/ooni/minivpn) v0.0.7 by OONI (GPL-3.0-or-later, patched copy in `cores/ovpn/third_party/minivpn`) and the wireguard-go / gVisor netstack (MIT / Apache-2.0).
- Server lists (downloaded at runtime, data only): [VPN Gate](https://www.vpngate.net), [GeorgeXie2333/vpngate-list-mirror](https://github.com/GeorgeXie2333/vpngate-list-mirror) (MIT), [0x1381/ovpn-pipeline](https://github.com/0x1381/ovpn-pipeline).

See `THIRD_PARTY_NOTICES.md` for the full list and licence texts.
