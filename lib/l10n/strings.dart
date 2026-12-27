// UI strings. English is the default language (since 1.0.0); Persian (fa, RTL) is selectable in settings.
// No intl/flutter_localizations dependency: the app wraps itself in a Directionality and picks
// strings from these tables.
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum AppLang { fa, en }

/// Persisted UI language (prefs key `lang`), default English.
class LangController extends ValueNotifier<AppLang> {
  LangController([super.value = AppLang.en]);

  static const prefsKey = 'lang';

  Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    value = p.getString(prefsKey) == 'fa' ? AppLang.fa : AppLang.en;
  }

  Future<void> set(AppLang l) async {
    value = l;
    final p = await SharedPreferences.getInstance();
    await p.setString(prefsKey, l.name);
  }
}

const _faDigits = '۰۱۲۳۴۵۶۷۸۹';

/// Western → Persian digits (and '.' → Persian decimal separator '٫' between digits).
String toFaDigits(String s) {
  final b = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    final c = s.codeUnitAt(i);
    if (c >= 48 && c <= 57) {
      b.write(_faDigits[c - 48]);
    } else if (s[i] == '.' && i > 0 && i < s.length - 1 && _isDigit(s.codeUnitAt(i - 1)) && _isDigit(s.codeUnitAt(i + 1))) {
      b.write('٫');
    } else {
      b.write(s[i]);
    }
  }
  return b.toString();
}

bool _isDigit(int c) => c >= 48 && c <= 57;

/// Message ids the controller emits for the small line under the status.
enum Msg {
  none,
  raw, // arg = native/raw text
  preparing,
  permissionRequired,
  updatingServers,
  noServers,
  startingCore, // arg = core label
  apiNoResponse, // arg = core label
  findingFastest,
  noServerReachable,
  securing,
  tryingAnother,
  failed, // arg = error
  timedOut,
  stopped,
  reconnecting, // v2.0.0: network changed, cores restarting
  startingTor, // arg = engine label
}

class S {
  const S(this.lang);
  final AppLang lang;

  bool get fa => lang == AppLang.fa;
  TextDirection get dir => fa ? TextDirection.rtl : TextDirection.ltr;

  static const _fa = <String, String>{
    'appName': 'نئون وی‌پی‌ان',
    'disconnected': 'قطع شد',
    'connecting': 'در حال اتصال…',
    'connected': 'وصل شد',
    'disconnecting': 'در حال قطع…',
    'tapToConnect': 'برای اتصال روی کره بزنید',
    'via': 'از طریق {}',
    'checkingIp': 'در حال بررسی IP…',
    'upload': 'آپلود',
    'download': 'دانلود',
    'core': 'هسته',
    'servers': 'سرورها: خودکار · {} سرور در دسترس',
    'updated': 'به‌روزرسانی: {}',
    'update': 'به‌روزرسانی',
    'language': 'زبان',
    'version': 'نسخه‌ی {}',
    'never': 'هرگز',
    'justNow': 'همین الان',
    'minAgo': '{} دقیقه پیش',
    'hAgo': '{} ساعت پیش',
    'dAgo': '{} روز پیش',
    'copyLog': 'کپی گزارش فنی',
    'logCopied': 'گزارش در کلیپ‌بورد کپی شد',
    'connect': 'اتصال',
    'disconnect': 'قطع اتصال',
    'tagline': 'اینترنت آزاد، با یک لمس',
    'madeBy': 'ساخته شده توسط {}',
    'about': 'درباره',
    'aboutTitle': 'درباره‌ی برنامه',
    'maker': 'سازنده',
    'github': 'گیت‌هاب',
    'telegram': 'تلگرام',
    'getUpdates': 'دریافت اپدیت',
    'aboutDesc': 'کلاینت سبک و ساده‌ی VPN با میهومو، اتر (وارپ، سایفون، تور) و OpenVPN',
    'linkFailed': 'باز کردن لینک ممکن نشد',
    'connMethod': 'روش اتصال',
    'method1': 'روش مستقیم',
    'method2': 'روش دوم',
    'method3': 'روش سوم',
    'method4': 'روش چهارم',
    'ping': 'پینگ {}',
    'pingMs': '{} میلی‌ثانیه',
    // v2.0.0
    'reconnecting': 'در حال اتصال دوباره…',
    'waitingNetwork': 'در انتظار اینترنت…',
    'connEngine': 'هسته‌ی اتصال',
    'engineHint_mihomo': 'لیست سرورها',
    'engineHint_aether': 'هسته‌ی اتر: وارپ، گول، سایفون و تور',
    'engineHint_warp_h3': 'وارپ کلودفلر با MASQUE روی HTTP/3',
    'engineHint_warp_h2': 'وارپ با MASQUE روی HTTP/2 (TCP 443)',
    'engineHint_wireguard': 'وارپ کلاسیک با وایرگارد',
    'engineHint_gool': 'وایرگارد درون MASQUE با خروجی NAT64',
    'engineHint_psiphon_inside': 'وارپ › سایفون › اینترنت',
    'engineHint_psiphon_reverse': 'سایفون › وارپ؛ شبکه وارپ را نمی‌بیند',
    'engineHint_psiphon_only': 'فقط سایفون، بدون وارپ',
    'engineHint_tor_inside': 'وارپ › تور؛ تور پنهان درون تونل',
    'engineHint_tor_reverse': 'تور › وارپ، با پل‌های obfs4 · webtunnel · snowflake',
    'engineHint_tor_only': 'فقط تور، با پل‌های obfs4 · webtunnel · snowflake',
    'engineHint_openvpn': 'سرورهای عمومی وی‌پی‌ان گیت، به‌روزرسانی خودکار',
    'ovpnActive': 'OpenVPN · {}',
    'ovpnSpeed': 'سرعت {}',
    'ovpnServers': 'سرورهای OpenVPN: {} سرور (وی‌پی‌ان گیت)',
    'mode_warp_h3': 'HTTP/3',
    'mode_warp_h2': 'HTTP/2',
    'mode_wireguard': 'WireGuard',
    'mode_gool': 'وارپ در وارپ',
    'mode_psiphon_inside': 'درون وارپ',
    'mode_psiphon_reverse': 'وارپ از سایفون',
    'mode_psiphon_only': 'فقط سایفون',
    'mode_tor_inside': 'درون وارپ',
    'mode_tor_reverse': 'وارپ از تور',
    'mode_tor_only': 'فقط تور',
    'aetherSettings': 'تنظیمات اتر',
    'aetherSettingsDesc': 'گزینه‌های اتر ۲٫۵ (در اتصال بعدی اعمال می‌شود)',
    'nat64': 'خروجی NAT64 گول',
    'nat64_auto': 'خودکار',
    'nat64_off': 'خاموش',
    'handshakeVia': 'دست‌دادن از طریق سایفون (فقط HTTP/3)',
    'handshake_off': 'خاموش',
    'masqueSni': 'SNI ماسک',
    'masqueSniHint': 'خالی = پیش‌فرض اتر؛ چند نام با ویرگول',
    'torBridges': 'پل‌های تور',
    'bridges_auto': 'خودکار',
    'bridges_now': 'همیشه',
    'bridges_off': 'هرگز',
    'torBridgesDesc': 'پل‌ها خودکار دریافت می‌شوند و با lyrebird اجرا می‌شوند',
    'torBridgeLine': 'خط پل دلخواه (اختیاری)',
    'save': 'ذخیره',
    'splitTunnel': 'تونل‌زنی جداگانه',
    'splitOff': 'همه‌ی برنامه‌ها',
    'splitInclude': 'فقط برنامه‌های انتخابی',
    'splitExclude': 'به‌جز برنامه‌های انتخابی',
    'splitDescOff': 'همه‌ی برنامه‌ها از VPN استفاده می‌کنند',
    'splitDescInclude': 'فقط برنامه‌هایی که انتخاب می‌کنید از VPN استفاده می‌کنند',
    'splitDescExclude': 'برنامه‌هایی که انتخاب می‌کنید بدون VPN وصل می‌شوند',
    'splitSummaryOff': 'خاموش',
    'splitSummaryInclude': 'فقط {} برنامه',
    'splitSummaryExclude': '{} برنامه بدون VPN',
    'searchApps': 'جستجوی برنامه‌ها',
    'showSystem': 'نمایش برنامه‌های سیستمی',
    'selectedCount': '{} انتخاب شده',
    'noApps': 'برنامه‌ای پیدا نشد',
    'loadingApps': 'در حال بارگذاری برنامه‌ها…',
    'clearSelection': 'پاک کردن',
    'splitApplyHint': 'تغییرات از اتصال بعدی اعمال می‌شود',
    'licence': 'مجوز',
    'licenceDesc': 'نئون وی‌پی‌ان نرم‌افزار آزاد تحت مجوز عمومی همگانی اَفرو گنو (نسخه‌ی ۳) است. کد منبع:',
    'thirdParty': 'اجزای شخص ثالث',
    'tileHint': 'کاشی «تنظیمات سریع» را برای اتصال با یک لمس اضافه کنید',
    'securitySection': 'امنیت',
    'iranDirect': 'مسیر مستقیم ایران',
    'iranDirectDesc': 'سایت‌های ایرانی بدون VPN و مستقیم باز می‌شوند',
    'killSwitch': 'کلید قطع اضطراری',
    'killSwitchDesc': 'اگر VPN قطع شود، اینترنت هم قطع می‌شود (در تنظیمات سیستم اندروید تنظیم می‌شود)',
    'autoConnectBoot': 'اتصال خودکار پس از روشن‌شدن',
    'autoConnectBootDesc': 'اگر آخرین وضعیت متصل بود، پس از بوت وصل می‌شود',
    'autoConnectWifi': 'اتصال خودکار روی وای‌فای ناامن',
    'autoConnectWifiDesc': 'وقتی به وای‌فای بدون رمز وصل می‌شوید، خودکار وصل می‌شود',
  };

  static const _en = <String, String>{
    'appName': 'Neon VPN',
    'disconnected': 'Disconnected',
    'connecting': 'Connecting…',
    'connected': 'Connected',
    'disconnecting': 'Disconnecting…',
    'tapToConnect': 'Tap the globe to connect',
    'via': 'via {}',
    'checkingIp': 'Checking IP…',
    'upload': 'Upload',
    'download': 'Download',
    'core': 'Core',
    'servers': 'Servers: automatic · {} available',
    'updated': 'Updated {}',
    'update': 'Update',
    'language': 'Language',
    'version': 'Neon VPN v{}',
    'never': 'never',
    'justNow': 'just now',
    'minAgo': '{} min ago',
    'hAgo': '{} h ago',
    'dAgo': '{} d ago',
    'copyLog': 'Copy diagnostics log',
    'logCopied': 'Log copied to clipboard',
    'connect': 'Connect',
    'disconnect': 'Disconnect',
    'tagline': 'Free internet, one tap away',
    'madeBy': 'Made by {}',
    'about': 'About',
    'aboutTitle': 'About',
    'maker': 'Maker',
    'github': 'GitHub',
    'telegram': 'Telegram',
    'getUpdates': 'Get updates',
    'aboutDesc': 'A simple VPN client with Mihomo, Aether (WARP, Psiphon, Tor) and OpenVPN',
    'linkFailed': 'Could not open the link',
    'connMethod': 'Connection method',
    'method1': 'Direct',
    'method2': 'Method 2',
    'method3': 'Method 3',
    'method4': 'Method 4',
    'ping': 'Ping {}',
    'pingMs': '{} ms',
    // v2.0.0
    'reconnecting': 'Reconnecting…',
    'waitingNetwork': 'Waiting for network…',
    'connEngine': 'Connection engine',
    'engineHint_mihomo': 'Server lists',
    'engineHint_aether': 'Aether: WARP, gool, Psiphon and Tor',
    'engineHint_warp_h3': 'Cloudflare WARP, MASQUE over HTTP/3',
    'engineHint_warp_h2': 'WARP, MASQUE over HTTP/2 (TCP 443)',
    'engineHint_wireguard': 'Classic WARP over WireGuard',
    'engineHint_gool': 'WireGuard inside MASQUE, NAT64 exit',
    'engineHint_psiphon_inside': 'WARP › Psiphon › internet',
    'engineHint_psiphon_reverse': 'Psiphon › WARP; the network never sees WARP',
    'engineHint_psiphon_only': 'Plain Psiphon, no WARP',
    'engineHint_tor_inside': 'WARP › Tor; Tor hidden inside the tunnel',
    'engineHint_tor_reverse': 'Tor › WARP, bridges obfs4 · webtunnel · snowflake',
    'engineHint_tor_only': 'Plain Tor, bridges obfs4 · webtunnel · snowflake',
    'engineHint_openvpn': 'Public VPN Gate servers, updated automatically',
    'ovpnActive': 'OpenVPN · {}',
    'ovpnSpeed': 'speed {}',
    'ovpnServers': 'OpenVPN servers: {} (VPN Gate)',
    'mode_warp_h3': 'HTTP/3',
    'mode_warp_h2': 'HTTP/2',
    'mode_wireguard': 'WireGuard',
    'mode_gool': 'WARP-in-WARP',
    'mode_psiphon_inside': 'Inside WARP',
    'mode_psiphon_reverse': 'WARP via Psiphon',
    'mode_psiphon_only': 'Psiphon only',
    'mode_tor_inside': 'Inside WARP',
    'mode_tor_reverse': 'WARP via Tor',
    'mode_tor_only': 'Tor only',
    'aetherSettings': 'Aether settings',
    'aetherSettingsDesc': 'Aether 2.5 options (apply on the next connect)',
    'nat64': 'gool NAT64 exit',
    'nat64_auto': 'Auto',
    'nat64_off': 'Off',
    'handshakeVia': 'Handshake via Psiphon (HTTP/3 only)',
    'handshake_off': 'Off',
    'masqueSni': 'MASQUE SNI',
    'masqueSniHint': 'Empty = Aether default; several names with commas',
    'torBridges': 'Tor bridges',
    'bridges_auto': 'Auto',
    'bridges_now': 'Always',
    'bridges_off': 'Never',
    'torBridgesDesc': 'Bridges are fetched automatically and run through lyrebird',
    'torBridgeLine': 'Own bridge line (optional)',
    'save': 'Save',
    'splitTunnel': 'Split tunneling',
    'splitOff': 'All apps',
    'splitInclude': 'Only selected apps',
    'splitExclude': 'Bypass selected apps',
    'splitDescOff': 'Every app uses the VPN',
    'splitDescInclude': 'Only the apps you pick use the VPN',
    'splitDescExclude': 'The apps you pick connect without the VPN',
    'splitSummaryOff': 'Off',
    'splitSummaryInclude': 'Only {} apps',
    'splitSummaryExclude': '{} apps bypass',
    'searchApps': 'Search apps',
    'showSystem': 'Show system apps',
    'selectedCount': '{} selected',
    'noApps': 'No apps found',
    'loadingApps': 'Loading apps…',
    'clearSelection': 'Clear',
    'splitApplyHint': 'Changes apply on the next connect',
    'licence': 'Licence',
    'licenceDesc': 'Neon VPN is free software under the GNU AGPL-3.0. Source code:',
    'thirdParty': 'Third-party components',
    'tileHint': 'Add the Quick Settings tile to connect with one tap',
    'securitySection': 'Security',
    'iranDirect': 'Iran direct routing',
    'iranDirectDesc': 'Iranian sites open directly, without the VPN',
    'killSwitch': 'Kill switch',
    'killSwitchDesc': 'Blocks the internet if the VPN drops (configured in the Android system settings)',
    'autoConnectBoot': 'Auto-connect on boot',
    'autoConnectBootDesc': 'Connects after boot when the last state was connected',
    'autoConnectWifi': 'Auto-connect on unsafe Wi-Fi',
    'autoConnectWifiDesc': 'Connects automatically when you join an open (unencrypted) Wi-Fi network',
  };

  static const _faMsg = <Msg, String>{
    Msg.none: '',
    Msg.raw: '{}',
    Msg.preparing: 'در حال آماده‌سازی…',
    Msg.permissionRequired: 'برای اتصال، اجازه‌ی VPN لازم است',
    Msg.updatingServers: 'در حال به‌روزرسانی سرورها…',
    Msg.noServers: 'سروری در دسترس نیست – اینترنت را بررسی کنید',
    Msg.startingCore: 'در حال راه‌اندازی {}…',
    Msg.apiNoResponse: '{} پاسخ نداد',
    Msg.findingFastest: 'در حال یافتن سریع‌ترین سرور…',
    Msg.noServerReachable: 'فعلاً هیچ سروری در دسترس نیست',
    Msg.securing: 'در حال ایمن‌سازی اتصال…',
    Msg.tryingAnother: 'در حال امتحان سرور دیگر…',
    Msg.failed: 'اتصال ناموفق بود: {}',
    Msg.timedOut: 'زمان اتصال تمام شد',
    Msg.stopped: 'اتصال متوقف شد',
    Msg.reconnecting: 'شبکه عوض شد، در حال اتصال دوباره…',
    Msg.startingTor: 'در حال راه‌اندازی {} (ممکن است یک دقیقه طول بکشد)…',
  };

  static const _enMsg = <Msg, String>{
    Msg.none: '',
    Msg.raw: '{}',
    Msg.preparing: 'Preparing…',
    Msg.permissionRequired: 'VPN permission is required',
    Msg.updatingServers: 'Updating servers…',
    Msg.noServers: 'No servers available – check your internet',
    Msg.startingCore: 'Starting {}…',
    Msg.apiNoResponse: '{} API did not respond',
    Msg.findingFastest: 'Finding the fastest server…',
    Msg.noServerReachable: 'No server is reachable right now',
    Msg.securing: 'Securing connection…',
    Msg.tryingAnother: 'Trying another server…',
    Msg.failed: 'Connection failed: {}',
    Msg.timedOut: 'Timed out',
    Msg.stopped: 'Stopped',
    Msg.reconnecting: 'Network changed, reconnecting…',
    Msg.startingTor: 'Starting {} (this can take a minute)…',
  };

  static Map<String, String> table(AppLang l) => l == AppLang.fa ? _fa : _en;
  static Map<Msg, String> msgTable(AppLang l) => l == AppLang.fa ? _faMsg : _enMsg;

  String t(String key, [Object? arg]) {
    final s = (fa ? _fa : _en)[key] ?? _en[key] ?? key;
    return arg == null ? s : s.replaceAll('{}', digits(arg.toString()));
  }

  String msg(Msg m, [String arg = '']) {
    final s = (fa ? _faMsg : _enMsg)[m] ?? '';
    // free text (errors, core names) keeps its own digits
    return s.replaceAll('{}', arg);
  }

  /// Localised digits for numbers shown in the UI.
  String digits(String s) => fa ? toFaDigits(s) : s;

  String ago(DateTime? t, {DateTime? now}) {
    if (t == null) return this.t('never');
    final d = (now ?? DateTime.now()).difference(t);
    if (d.inMinutes < 1) return this.t('justNow');
    if (d.inHours < 1) return this.t('minAgo', d.inMinutes);
    if (d.inDays < 1) return this.t('hAgo', d.inHours);
    return this.t('dAgo', d.inDays);
  }
}

/// Makes the current [S] available below the app root.
class Strings extends InheritedWidget {
  const Strings({super.key, required this.s, required super.child});
  final S s;

  static S of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<Strings>()?.s ?? const S(AppLang.en);

  @override
  bool updateShouldNotify(Strings old) => old.s.lang != s.lang;
}
