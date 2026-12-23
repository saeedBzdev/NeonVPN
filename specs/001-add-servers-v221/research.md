# Research notes (v2.2.1)

- **Aether CLI flags** — primary source: upstream `CluvexStudio/Aether` CLI definition
  (`--peer <host:port>`, `--scan turbo|balanced|thorough|verified|ironclad`,
  `--ip v4|v6|both`, `--masque` / `--wg` / `--gool`, `--h2` / `--h3`, `--masque-sni`).
  Confirmed in the repo's existing `AetherOptions`/Kotlin mapping; `transport=h2|h3` is only
  meaningful for MASQUE, so other protocols with `transport` are rejected.
- **aether:// link format** — user-provided example:
  `aether://162.159.198.37:443?protocol=masque&scan=balanced&ip=v4&transport=h2#A`.
- **Flutter tests + real sockets** — `testWidgets` runs in a fake-async zone, so tests that await
  real `Socket.connect` use plain `test()` with `TestDefaultBinaryMessengerBinding` for channels.
- **Persian string test** — `test/v21_test.dart` scans FA strings for untranslated Latin words; new
  protocol tokens (`masque|wg|gool|peer|scan|turbo|balanced|thorough|verified|ironclad`) are added
  to its technical-terms allowlist.
- **GitHub auth in sandbox** — `gh api` works; plain `git push` returns 401, so commits are pushed
  through the Git Data API (blobs → tree → commit → ref).
