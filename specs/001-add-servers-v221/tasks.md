# Tasks: v2.2.1

- [x] T001 Parse `aether://` URIs (`aether_uri.dart`), reject unknown/unsupported options with keyed errors
- [x] T002 Add `Proto.aether` node fields + `mihomoProxy` null path + mixed-input import in `importers.dart`
- [x] T003 Map aether links to native peer/scan/ip/sni (`AetherPeer`, `aetherEngineFor`, `aetherPeerOf`) and Kotlin pass-through
- [x] T004 Auto-select Aether engine on import (`useAetherServers`) and choose profile by ping
- [x] T005 TCP/DoH ping without VPN (`ping.dart`), parallel probes, untested UDP-only protocols
- [x] T006 `VpnController.testPings` works disconnected; `hostResolver` seam; `weakServers` / `removeWeakServers`
- [x] T007 `MyServerStore.removeMany`, `PingBook.forget` (handles failed `null` entries)
- [x] T008 Servers sheet: only My servers, ping any time, remove-weak chip + confirm dialog + snackbar, untested label, aether detail
- [x] T009 Home: My servers tile with count; dark/light toggle persisted (`neon_dark`)
- [x] T010 Strings FA+EN for new messages; keep Persian-string test allowlist green
- [x] T011 Tests `test/v221_add_servers_test.dart`; update obsolete v2.2.0 expectations
- [x] T012 Version `2.2.1+16`, CHANGELOG EN+FA, analyze clean, full tests green
- [x] T013 Spec Kit spec/plan/tasks + mattpocock/skills (tdd, research, diagnosing-bugs, code-review, implement) applied
- [x] T014 Push to `feat/add-servers`, run CI build, verify APK size/sha256
- [ ] T015 Merge PR / tag / release — **waiting for user approval**
