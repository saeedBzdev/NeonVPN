# Implementation Plan: v2.2.1

## Architecture (as found in the repo)

- Pure-Dart core under `lib/core`: `links.dart` (`Node`, `Proto`), `importers.dart` (`parseImport`),
  `configs.dart` (mihomo YAML), `my_servers.dart` (`MyServerStore`, `PingBook`),
  `engines.dart` (`Engine`, `AetherOptions`, native args), `vpn_controller.dart` (ChangeNotifier,
  `MethodChannel('neonvpn/vpn')`).
- UI under `lib/ui`: `servers_sheet.dart`, `add_servers.dart`, `engine_picker.dart`, `home.dart`,
  `glass.dart` (palette), `main.dart`. Strings in `lib/l10n/strings.dart` (FA + EN).
- Android: `Engines.kt`, `NeonVpnService.kt`, `MainActivity.kt`.

## Changes

| Area | Files |
|---|---|
| aether:// parsing | `lib/core/aether_uri.dart` (new), `links.dart` (`Proto.aether` + fields), `importers.dart` (mixed input) |
| Ping | `lib/core/ping.dart` (new): `tcpProbe`, `probeNodes`, `isWeakPing`, `tcpProbeable`; `vpn_controller.dart` `testPings`, `hostResolver`, `weakServers`, `removeWeakServers` |
| Store | `my_servers.dart`: `removeMany`, `PingBook.forget` (null-safe) |
| Aether profile | `engines.dart`: `AetherPeer`, `aetherEngineFor`, `aetherPeerOf`; `vpn_controller.dart`: `aetherProfile`, `useAetherServers`, `_applyEngine`; Kotlin passthrough of `peer`/`scan`/`ip` |
| UI | `servers_sheet.dart` (my-only, ping any time, remove-weak chip/dialog/snackbar, untested), `add_servers.dart` (URL share links, aether errors, auto engine) |
| Theme | `glass.dart` `NeonTheme` + dynamic palette getters; `main.dart` rebuild on change; `home.dart` toggle `theme-toggle` |
| Home tile | `engine_picker.dart` `_MyServersTile` (`my-servers-tile`) |
| Tests | `test/v221_add_servers_test.dart`, updates to `v21_test.dart` (FA string allowlist) and `v220_add_servers_test.dart` (ping while disconnected) |

## Decisions

- **D1** `aether://` is not a mihomo proxy (`mihomoProxy` returns null); it becomes the Aether
  profile selected by `aetherProfile()` (fastest measured, else first added).
- **D2** Ping uses plain TCP connect with `Socket.connect`; domains resolved with existing DoH helper
  overridable via `VpnController.hostResolver` for tests; UDP-only protocols excluded.
- **D3** Dark palette is dynamic top-level getters + `whiteA()` instead of a ColorFilter so widgets
  keep using the same names; `NeonTheme` is a persisted `ValueNotifier<bool>`.
- **D4** No new packages; pure Dart + material_ui.

## Testing seams

1. `parseAetherUri` / `parseAetherLinksAll` / `parseImport` (pure functions).
2. `aetherEngineFor`, `aetherPeerOf`, `AetherPeer.toArgs`.
3. `tcpProbe`, `probeNodes`, `tcpProbeable`, `isWeakPing` against loopback sockets.
4. `VpnController.testPings` / `weakServers` / `removeWeakServers` with mock channel + loopback.
5. Widget seams: `AddServersSheet` URL tab, `EngineRow` tile, `showServersSheet` list/remove-weak.
6. `NeonTheme` persistence and palette.
