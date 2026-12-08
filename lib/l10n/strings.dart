// UI strings. Persian (fa, RTL) is the default language; English is selectable in settings.
// No intl/flutter_localizations dependency: the app wraps itself in a Directionality and picks
// strings from these tables.
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum AppLang { fa, en }

/// Persisted UI language (prefs key `lang`), default Persian.
class LangController extends ValueNotifier<AppLang> {
  LangController([super.value = AppLang.fa]);

  static const prefsKey = 'lang';

  Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    value = p.getString(prefsKey) == 'en' ? AppLang.en : AppLang.fa;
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
    'switchReconnects': 'با تغییر هسته، اتصال خودکار دوباره برقرار می‌شود.',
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
    'recommended': 'پیشنهادی',
    'connect': 'اتصال',
    'disconnect': 'قطع اتصال',
    'tagline': 'اینترنت آزاد، با یک لمس',
    'madeBy': 'ساخته شده توسط {}',
    'about': 'درباره',
    'aboutTitle': 'درباره‌ی برنامه',
    'maker': 'سازنده',
    'github': 'گیت‌هاب',
    'telegram': 'تلگرام',
    'aboutDesc': 'کلاینت سبک و ساده‌ی VPN با هسته‌های میهومو و سینگ‌باکس',
    'linkFailed': 'باز کردن لینک ممکن نشد',
    'connMethod': 'روش اتصال',
    'method1': 'روش مستقیم',
    'method2': 'روش دوم',
    'method3': 'روش سوم',
    'method4': 'روش چهارم',
    'ping': 'پینگ {}',
    'pingMs': '{} میلی‌ثانیه',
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
    'switchReconnects': 'Switching reconnects automatically.',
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
    'recommended': 'recommended',
    'connect': 'Connect',
    'disconnect': 'Disconnect',
    'tagline': 'Free internet, one tap away',
    'madeBy': 'Made by {}',
    'about': 'About',
    'aboutTitle': 'About',
    'maker': 'Maker',
    'github': 'GitHub',
    'telegram': 'Telegram',
    'aboutDesc': 'A simple VPN client with Mihomo and sing-box cores',
    'linkFailed': 'Could not open the link',
    'connMethod': 'Connection method',
    'method1': 'Direct',
    'method2': 'Method 2',
    'method3': 'Method 3',
    'method4': 'Method 4',
    'ping': 'Ping {}',
    'pingMs': '{} ms',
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
      context.dependOnInheritedWidgetOfExactType<Strings>()?.s ?? const S(AppLang.fa);

  @override
  bool updateShouldNotify(Strings old) => old.s.lang != s.lang;
}
