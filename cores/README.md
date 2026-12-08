# Cores (arm64-v8a)

Mihomo is the only proxy core (sing-box was removed in 2.3.1+10).

* `libmihomo.so` is **not stored in git**. The build workflow resolves the latest **stable** Mihomo
  release (GitHub API, prereleases/drafts/Alpha excluded) from
  https://github.com/MetaCubeX/mihomo/releases, downloads `mihomo-android-arm64-v8-<tag>.gz`,
  verifies its SHA-256 against the digest GitHub publishes for that release asset, unpacks it to
  `android/app/src/main/jniLibs/arm64-v8a/libmihomo.so` and passes the version to the app with
  `--dart-define=MIHOMO_VERSION=<x.y.z>` (shown in Settings and About). Any download or checksum
  failure fails the build; there is no fallback to an older core.
* `libtun2socks.so` (badvpn tun2socks, v2rayNG build) is committed as-is.
* `SHA256SUMS` / `MIHOMO_VERSION` record the reference core used for local development and tests
  (mihomo 1.19.34 = official asset, sha256 of the .gz 48a71fc6…59b5). CI checks `libtun2socks.so`
  against it, and checks `libmihomo.so` against the freshly verified download.

Local setup (same core as CI for a given version):

    v=1.19.34
    curl -LO https://github.com/MetaCubeX/mihomo/releases/download/v$v/mihomo-android-arm64-v8-v$v.gz
    gunzip -c mihomo-android-arm64-v8-v$v.gz > android/app/src/main/jniLibs/arm64-v8a/libmihomo.so
