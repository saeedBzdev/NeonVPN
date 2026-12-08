// About / maker info (v2.2.0). The maker's GitHub and Telegram ids are the same: saeedbzdev.
const String kAppVersion = '1.0.0';
const int kAppBuild = 11;

/// Bundled Mihomo core version. CI resolves the latest stable Mihomo release, bundles it and passes
/// its version with `--dart-define=MIHOMO_VERSION=x.y.z`; local builds/tests use the default
/// (the version in cores/SHA256SUMS).
const String kMihomoVersion = String.fromEnvironment('MIHOMO_VERSION', defaultValue: '1.19.34');

/// Mihomo is the only core since v2.3.1+10 (sing-box was removed).
const String kCoreLabel = 'Mihomo';
const String kMakerId = 'saeedbzdev';
const String kTelegramUrl = 'https://t.me/saeedbzdev';
const String kGithubUrl = 'https://github.com/saeedBzdev';

/// Display forms of the links (no scheme).
String linkLabel(String url) => url.replaceFirst(RegExp(r'^https?://'), '');
