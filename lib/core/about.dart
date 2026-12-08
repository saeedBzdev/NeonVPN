// About / maker info (v2.2.0). The maker's GitHub and Telegram ids are the same: saeedbzdev.
const String kAppVersion = '2.3.0';
const int kAppBuild = 7;
const String kMakerId = 'saeedbzdev';
const String kTelegramUrl = 'https://t.me/saeedbzdev';
const String kGithubUrl = 'https://github.com/saeedBzdev';

/// Display forms of the links (no scheme).
String linkLabel(String url) => url.replaceFirst(RegExp(r'^https?://'), '');
