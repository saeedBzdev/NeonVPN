# Neon VPN

A simple, lightweight VPN client for Android built on the [Mihomo](https://github.com/MetaCubeX/mihomo) core. Tap once: the app fetches public server lists, tests them, and connects to the best ones.

<p align="center">
  <img src="docs/screenshots/home.jpg" width="270" alt="Home: connected">
  <img src="docs/screenshots/settings.jpg" width="270" alt="Settings">
</p>

## Features

- One-tap connect with automatic download, latency testing and server selection
- Four connection methods (Direct, Method 2, Method 3, Method 4)
- VLESS (Reality / TLS / WS / gRPC / HTTPUpgrade / xhttp), VMess, Trojan, Shadowsocks, Hysteria2, TUIC, WireGuard / WARP
- Server names pre-resolved over DoH (resists poisoned DNS), parallel tests, several healthy servers kept
- Full-device TUN tunnel with live speed and data usage
- English UI by default, Persian (RTL) selectable in Settings; neon / glass design, ~34 MB, arm64 only (Android 7.0+)

## Install

Download the APK from [Releases](https://github.com/saeedBzdev/NeonVPN/releases). Android 7.0+ (API 24), arm64.

## Build

GitHub Actions downloads the latest stable Mihomo release (SHA-256 verified), runs analysis and tests (including `mihomo -t`), builds and signs the arm64 APK. Flutter 3.50.1, JDK 17.

## Disclaimer

Servers come from free public lists and are not operated by the author; no guarantee of speed or availability. Use responsibly and according to your local laws.

## Author

Made by **saeedbzdev** · Telegram [@saeedbzdev](https://t.me/saeedbzdev)

---

<div dir="rtl">

# نئون وی‌پی‌ان (فارسی)

یک کلاینت وی‌پی‌ان ساده و سبک برای اندروید، بر پایه‌ی هسته‌ی [Mihomo](https://github.com/MetaCubeX/mihomo). فقط یک دکمه بزن؛ برنامه خودش سرورها رو دانلود می‌کنه، تست می‌کنه و به بهترینشون وصل می‌شه.

## ویژگی‌ها

- **اتصال با یک لمس:** سرورها خودکار دریافت، تست سرعت (پینگ) و انتخاب می‌شن.
- **چهار روش اتصال:** روش مستقیم، روش دوم، روش سوم و روش چهارم؛ اگه یکی جواب نداد، روش دیگه رو امتحان کن.
- **پروتکل‌ها:** VLESS (Reality، TLS، WS، gRPC، HTTPUpgrade، xhttp)، VMess، Trojan، Shadowsocks، Hysteria2، TUIC، WireGuard / WARP.
- **ضد فیلترینگ:** حل نام دامنه‌ی سرورها با DoH قبل از اتصال (در برابر DNS مسموم)، تست موازی سرورها و انتخاب چند سرور سالم.
- **تونل کامل دستگاه (TUN)** با نمایش سرعت و حجم مصرفی.
- **زبان:** پیش‌فرض انگلیسی، فارسی از تنظیمات قابل انتخاب؛ طراحی نئون و شیشه‌ای.
- **سبک:** حدود ۳۴ مگابایت، فقط arm64.

## نصب

فایل APK رو از بخش [Releases](https://github.com/saeedBzdev/NeonVPN/releases) دانلود و نصب کن. نیازمند اندروید ۷ (API 24) یا بالاتر و پردازنده‌ی arm64 است.

## ساخت از سورس

ساخت نسخه‌ی نهایی با GitHub Actions انجام می‌شه (`.github/workflows/build.yml`):

1. آخرین نسخه‌ی **پایدار** Mihomo رو از ریلیزهای رسمی دانلود و چک‌سام SHA-256 اون رو بررسی می‌کنه.
2. `flutter analyze` و تست‌ها رو اجرا می‌کنه (شامل `mihomo -t` روی کانفیگ‌های ساخته‌شده).
3. APK رو برای arm64 می‌سازه و با کلید انتشار امضا می‌کنه (کلید داخل Secrets مخزن است و هیچ‌وقت در گیت قرار نمی‌گیره).

ابزارها: Flutter 3.50.1، JDK 17.

## سلب مسئولیت

این برنامه از فهرست‌های عمومی و رایگان سرور استفاده می‌کنه و هیچ سروری متعلق به سازنده نیست. سرعت و در دسترس بودن سرورها تضمینی نیست. استفاده از برنامه بر عهده‌ی کاربر و مطابق قوانین محل زندگی اوست.

## سازنده

ساخته شده توسط **saeedbzdev** — تلگرام: [@saeedbzdev](https://t.me/saeedbzdev)

</div>

---

## Third-party

- [Mihomo](https://github.com/MetaCubeX/mihomo) (GPL-3.0), bundled as `libmihomo.so`, downloaded unmodified from its official releases at build time.
- [tun2socks](https://github.com/ambrop72/badvpn) (BSD-3-Clause), from the v2rayNG build.
