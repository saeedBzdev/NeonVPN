// About / maker info: maker id (GitHub) and the Neon apps Telegram channel.
const String kAppVersion = '2.2.0';
const int kAppBuild = 15;

/// Bundled Mihomo core version. CI resolves the latest stable Mihomo release, bundles it and passes
/// its version with `--dart-define=MIHOMO_VERSION=x.y.z`; local builds/tests use the default
/// (the version in cores/SHA256SUMS).
const String kMihomoVersion = String.fromEnvironment('MIHOMO_VERSION', defaultValue: '1.19.34');

/// Mihomo is always the front core; v2.0.0 adds Aether (WARP, gool, Psiphon, Tor) behind it and
/// v2.1.0 the OpenVPN engine (VPN Gate servers); v2.2.0 adds your own servers (Add servers).
const String kCoreLabel = 'Mihomo';
const String kMakerId = 'saeedbzdev';
const String kTelegramUrl = 'https://t.me/neonappsupdate';
/// Bundled Aether release (CluvexStudio/Aether, official prebuilt).
const String kAetherVersion = '2.5.0';
const String kGithubUrl = 'https://github.com/saeedBzdev';

/// Display forms of the links (no scheme).
String linkLabel(String url) => url.replaceFirst(RegExp(r'^https?://'), '');
