# Third-party notices

Neon VPN is licensed under the **GNU Affero General Public License v3.0** (see `LICENSE`).
Source code: https://github.com/saeedBzdev/NeonVPN

The Android APK bundles the following programs. Each keeps its own licence; the corresponding
source code is available at the links below (exact versions and checksums are recorded in
`cores/README.md` and `.github/workflows/build.yml`). The licence and notice texts that ship with
the binaries are bundled in the app (`assets/licenses/`, Settings → Licence) and in this repository.

| Component | Licence | Source | In the APK |
|---|---|---|---|
| **Mihomo** (MetaCubeX) v1.19.34 | GPL-3.0 | https://github.com/MetaCubeX/mihomo | `lib/arm64-v8a/libmihomo.so` (official release binary, checksum-verified) |
| **Aether** (CluvexStudio) v2.5.0 | AGPL-3.0-only | https://github.com/CluvexStudio/Aether | `lib/arm64-v8a/libaether.so` — the author's official prebuilt `aether-android-arm64.tar.gz` (built with the `tor` feature, includes the Arti Tor client), unmodified |
| **psiphon-tunnel-core** (Psiphon Inc.) | GPL-3.0 | https://github.com/Psiphon-Labs/psiphon-tunnel-core | `lib/arm64-v8a/libpsiphon.so` — `pt/psiphon-tunnel-core` from the same Aether 2.5.0 release, unmodified |
| **lyrebird** (The Tor Project; obfs4 by Yawning Angel) | BSD-3-Clause (lyrebird), GPL-3.0 (as distributed, see `lyrebird-LICENSE-GPL3.txt` of the release) | https://gitlab.torproject.org/tpo/anti-censorship/pluggable-transports/lyrebird | `lib/arm64-v8a/liblyrebird.so` — `pt/lyrebird` from the same Aether 2.5.0 release, unmodified (Tor bridges: obfs4, webtunnel, snowflake) |
| **neon-ovpn** (this repository, `cores/ovpn`) | AGPL-3.0 (Neon VPN's code) combined with GPL-3.0-or-later parts | https://github.com/saeedBzdev/NeonVPN/tree/main/cores/ovpn | `lib/arm64-v8a/libovpn.so` — the OpenVPN engine (v2.1.0), built from source in CI with Go |
| **minivpn** (OONI) v0.0.7, patched | GPL-3.0-or-later | https://github.com/ooni/minivpn | inside `libovpn.so`; patched copy in `cores/ovpn/third_party/minivpn` (changes listed in its `PATCHES.md`) |
| **wireguard-go** `tun/netstack` (WireGuard LLC) and **gVisor** netstack (Google) | MIT / Apache-2.0 | https://git.zx2c4.com/wireguard-go, https://github.com/google/gvisor | inside `libovpn.so` (userspace TCP/IP stack) |
| **tun2socks** (badvpn, Ambroz Bizjak; v2rayNG build) | BSD-3-Clause | https://github.com/ambrop72/badvpn, https://github.com/2dust/v2rayNG | `lib/arm64-v8a/libtun2socks.so` |
| Flutter engine and framework | BSD-3-Clause | https://github.com/flutter/flutter | `libflutter.so`, `libapp.so` |
| Vazirmatn font (Saber Rastikerdar) | SIL OFL-1.1 | https://github.com/rastikerdar/vazirmatn | `assets/fonts/` |

Aether links the Rust standard library and about 400 Rust crates (Arti, BoringSSL via `boring`,
quiche, tokio, rustls, ...) under MIT / Apache-2.0 / BSD / ISC and similar licences;
psiphon-tunnel-core and lyrebird link Go modules under MIT / BSD and similar licences. Their
notices are reproduced verbatim from the `LICENSES/` folder of the Aether 2.5.0 release:

* `assets/licenses/aether-LICENSE.txt` — Aether's licence (AGPL-3.0)
* `assets/licenses/aether-THIRD-PARTY-NOTICES.txt` — Aether's crates (release `THIRD-PARTY-NOTICES.txt`)
* `assets/licenses/GPL-3.0.txt` — psiphon-tunnel-core's licence (also covers Mihomo and lyrebird's GPL-3.0 text)
* `assets/licenses/psiphon-tunnel-core-THIRD-PARTY-NOTICES.txt`
* `assets/licenses/lyrebird-LICENSE.txt`, `assets/licenses/lyrebird-THIRD-PARTY-NOTICES.txt`

The binaries are not stored in git: the build workflow downloads the release asset, checks its
SHA-256 against the pinned value and GitHub's published digest, and checks each binary against its
own pinned SHA-256 before packaging.

GPL-3.0-or-later code (minivpn) may be combined with AGPL-3.0 code: section 13 of both licences
allows it, and the combined `libovpn.so` is distributed under the AGPL-3.0 with the GPL-3.0 parts
keeping their licence. `libovpn.so` also links Go modules (refraction-networking/utls, x/crypto,
x/net, x/sys, x/time, apex/log, klauspost/compress, andybalholm/brotli, google/btree, pkg/errors)
under BSD / MIT / Apache-2.0 licences; their texts are in
`assets/licenses/neon-ovpn-THIRD-PARTY-NOTICES.txt` (shown in the app).

## Server lists (OpenVPN engine, downloaded at runtime, not bundled)

| Source | Licence | Used for |
|---|---|---|
| VPN Gate (University of Tsukuba), https://www.vpngate.net | public list of volunteer servers | the servers themselves; `http://www.vpngate.net/api/iphone/` is the last-resort list |
| GeorgeXie2333/vpngate-list-mirror, https://github.com/GeorgeXie2333/vpngate-list-mirror | MIT | primary list: `pool/servers.json` (session-verified pool, re-probed every 30 minutes) and `pool/configs/`, via GitHub raw and jsDelivr |
| 0x1381/ovpn-pipeline, https://github.com/0x1381/ovpn-pipeline | none stated (data only) | secondary list: `json/servers.json` and `configs/` |

The configs are treated as data: only an allow-list of OpenVPN client directives is kept
(`lib/core/openvpn.dart`, `cores/ovpn/sanitize.go`); script hooks, plugins, management, file and
route directives are removed. VPN Gate servers are run by volunteers: the app says so in its
README; do not send sensitive traffic without end-to-end encryption.

## Licence texts

* AGPL-3.0: `LICENSE`, `assets/licenses/AGPL-3.0.txt` (also https://www.gnu.org/licenses/agpl-3.0.txt)
* GPL-3.0: `assets/licenses/GPL-3.0.txt` (also https://www.gnu.org/licenses/gpl-3.0.txt)
* BSD-3-Clause: https://opensource.org/license/bsd-3-clause
* SIL OFL-1.1: https://openfontlicense.org
