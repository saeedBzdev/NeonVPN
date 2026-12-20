# Cores (arm64-v8a)

None of the core executables except `libtun2socks.so` are stored in git; the build workflow
downloads and verifies them, or (OpenVPN engine) builds them from source in `cores/ovpn`. They are packaged as `lib*.so` so Android extracts them to
`nativeLibraryDir`, from where the service starts them as child processes.

| File in the APK | What | Source (pinned in `.github/workflows/build.yml`) |
|---|---|---|
| `libmihomo.so` | Mihomo v1.19.34, the front core (TUN inbound via tun2socks, DNS, Clash API) | `mihomo-android-arm64-v8-v1.19.34.gz` from https://github.com/MetaCubeX/mihomo/releases, SHA-256 = GitHub's published digest |
| `libaether.so` | Aether v2.5.0 (WARP MASQUE h3/h2, WireGuard, gool, Psiphon, Tor/Arti) | `aether` in `aether-android-arm64.tar.gz` of https://github.com/CluvexStudio/Aether/releases/tag/v2.5.0 |
| `libpsiphon.so` | psiphon-tunnel-core (for Aether's Psiphon modes and `--handshake-via`) | `pt/psiphon-tunnel-core` in the same archive |
| `liblyrebird.so` | lyrebird pluggable transports (Tor bridges obfs4 / webtunnel / snowflake) | `pt/lyrebird` in the same archive |
| `libtun2socks.so` | badvpn tun2socks (v2rayNG build) | committed as-is, checked against `SHA256SUMS` |
| `libovpn.so` | OpenVPN engine (v2.1.0): `cores/ovpn`, our Go code + patched ooni/minivpn v0.0.7 + wireguard-go netstack | built in CI with Go 1.24.11 (`go vet`, `go test` first), compared with the reference build in `SHA256SUMS` |

## Aether v2.5.0 (official prebuilt, not built here)

Released by the core's author on 2026-12-12 (AGPL-3.0). Nothing is compiled from Rust in this
repository or in CI.

* Archive `aether-android-arm64.tar.gz` (23,523,479 bytes),
  sha256 `24e5ada7cab528da4c876c6686c3b67f3500a70e4a146139f18a620800c12c5f`
  (pinned, and must equal the digest GitHub publishes for the asset).
* `aether` → `libaether.so`, 19,508,984 bytes, sha256 `116ba398d5fd83fd95732293a233ba5a5c25753620f1678ccbd096501cef72a1`
* `pt/psiphon-tunnel-core` → `libpsiphon.so`, 23,043,224 bytes, sha256 `b6921388b87109837f2ee60504de6854259ae4276a085e4922f300e15e20ebcc`
* `pt/lyrebird` → `liblyrebird.so`, 17,362,584 bytes, sha256 `1dd9ab5e6dbb752348e5eb320995a546e3680fd999f837f67e1510a71f963a33`

The binaries are already stripped by the author (NDK r26d, Android 29+ PIE) and are shipped
byte-identical (not stripped again, `keepDebugSymbols` in `android/app/build.gradle.kts`).
The archive's `LICENSES/` texts are in `assets/licenses/` (shown in the app).

How the app runs them (see `Engines.kt`):

* Aether 2.5.0 no longer loads psiphon-tunnel-core from the current folder, and the renamed files sit
  flat in `nativeLibraryDir`, so the app always passes `--native-lib-dir <nativeLibraryDir>` and,
  for Psiphon, `--psiphon-bin <dir>/libpsiphon.so --psiphon-dir <files>/aether/psiphon`.
* Tor bridges use `--tor-pt obfs4=<dir>/liblyrebird.so --tor-pt webtunnel=… --tor-pt snowflake=…`.
* `--protocol warp` means WireGuard since 2.5.0, so MASQUE modes always pass `--masque` (+ `--h3`/`--h2`)
  and the WireGuard mode passes `--wg`.
* The exit mihomo chains to is always `127.0.0.1:10818`: `--bind` for WARP/gool/reverse/only modes,
  `--psiphon-bind` / `--tor-bind` for the "inside WARP" modes (then `--bind` moves to 10819).

Local setup (same files as CI):

    curl -LO https://github.com/CluvexStudio/Aether/releases/download/v2.5.0/aether-android-arm64.tar.gz
    echo "24e5ada7cab528da4c876c6686c3b67f3500a70e4a146139f18a620800c12c5f  aether-android-arm64.tar.gz" | sha256sum -c -
    mkdir a && tar -xzf aether-android-arm64.tar.gz -C a
    d=android/app/src/main/jniLibs/arm64-v8a
    install -m 755 a/aether $d/libaether.so
    install -m 755 a/pt/psiphon-tunnel-core $d/libpsiphon.so
    install -m 755 a/pt/lyrebird $d/liblyrebird.so

## Mihomo

    v=1.19.34
    curl -LO https://github.com/MetaCubeX/mihomo/releases/download/v$v/mihomo-android-arm64-v8-v$v.gz
    gunzip -c mihomo-android-arm64-v8-v$v.gz > android/app/src/main/jniLibs/arm64-v8a/libmihomo.so

`SHA256SUMS` / `MIHOMO_VERSION` record the reference files used for local development and tests.

## OpenVPN engine (`cores/ovpn`, v2.1.0)

Built from source (nothing prebuilt is downloaded):

    cd cores/ovpn
    go test ./...
    CGO_ENABLED=0 GOOS=android GOARCH=arm64 go build -trimpath -buildvcs=false \
      -ldflags="-s -w -buildid=" -o ../../android/app/src/main/jniLibs/arm64-v8a/libovpn.so .

The build is reproducible: the reference sha-256 in `SHA256SUMS` comes from this command with
Go 1.24.11. `third_party/minivpn` is ooni/minivpn v0.0.7 (GPL-3.0-or-later) with the fixes listed
in its `PATCHES.md` (VPN Gate / SoftEther servers: intermediate certificates, P_DATA_V1 without
peer-id, fail fast on auth errors, close on server hang-up).

How the app runs it (see `Engines.kt`): `libovpn.so --candidates <files>/openvpn/candidates.json
--dir <files>/openvpn --bind 127.0.0.1:10818 [--prefer <id>]`. The app writes the candidates
(sanitised VPN Gate configs, best first). The engine connects up to four at a time, keeps the first
whose tunnel carries a TCP handshake to 1.1.1.1 / 8.8.8.8 / 9.9.9.9:443, serves SOCKS5 on the bind
address, sends OpenVPN keepalive pings, probes the tunnel every 10 s when idle and switches to a
spare server when it stalls. Once connected it speed-checks up to 10 spares in the background
(`bestpick.go`: real sessions, staggered, at most two per /24, 256 KB / 4 s download each, measured
one at a time) 15 s after a connect or failover and every 20 min, and moves new connections to a
spare only when it is clearly faster (>= 30 % and >= 32 KB/s more, >= 64 KB/s); open connections
finish on the previous server. Flags: `--best-pick N` (0 = off), `--best-every`, `--best-first`,
`--best-bytes`, `--best-time`. Log lines: `openvpn: active=<id>`, `openvpn: speed=<bytes/s>` (of the
active server), `openvpn: tunnel validated`.
