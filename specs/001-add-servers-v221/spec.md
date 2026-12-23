# Feature Specification: Add servers — v2.2.1 follow-up

**Feature branch**: `feat/add-servers` (PR #1)
**Created**: 2026-12-23
**Status**: Implemented (pending user review / release approval)

## Background

v2.2.0 added the «Add servers» sheet (URL / Text / File / Aether tabs, manual form,
QR scan, QR from image, WireGuard .conf) and a «My servers» store. Feedback on v2.2.0:

1. «Servers» mixed subscription and manually added servers; users want «My servers» on its own.
2. «Test ping» refused to run while disconnected.
3. Nothing helped to remove failed/slow servers after a ping test.
4. `aether://` share links were not understood.
5. No dark theme.
6. Ping tests were serial and chatty in logs.

## Requirements

- **R1 — My servers separate.** The servers sheet lists only servers the user added; subscription
  servers stay in the picker. Home shows a «My servers» tile with the count next to the engine
  tiles; tapping it opens the sheet.
- **R2 — Ping without VPN.** Delay is measured with TCP connects from Dart (parallel, DoH for
  host names). UDP-only protocols (Hysteria2, TUIC, WireGuard) are left untested and labelled
  «untested», never failed.
- **R3 — Remove weak/broken.** After a ping round a chip offers to remove every server that failed
  or is at/above 900 ms; requires confirmation, shows a result snackbar, never touches untested
  servers.
- **R4 — `aether://` URI.** `aether://host:port?protocol=masque|wg|gool&scan=…&ip=v4|v6|both&transport=h2|h3&sni=…#Name`.
  Added links become Aether profiles: the matching Aether mode is selected and `--peer`, `--scan`,
  `--ip`, `--masque-sni` reach the native engine. Bad/unknown options give a specific message.
  Mixed input (aether links + ordinary share links) imports everything.
- **R5 — Dark/light theme.** Toggle at the top of home, persisted in `neon_dark`.
- **R6 — Performance & messaging.** Parallel probes, sane timeouts, fewer log lines, fewer rebuilds;
  parser errors surface in the sheet in Persian and English.

## Acceptance

- `flutter analyze` clean; `flutter test` green (existing 168 + 24 new in `test/v221_add_servers_test.dart`).
- APK builds in CI (arm64 only, ≤ 60,000,000 bytes), version `2.2.1+16`.
- No release/tag/merge to `main` until the user approves.
