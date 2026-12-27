// Secure key/value storage for credentials: subscription bodies (may embed
// user/password) and the mihomo API secret. Backed by EncryptedSharedPreferences
// in MainActivity ("neon_secure") over the 'neonvpn/vpn' method channel.
//
// Migration: on first [read] a legacy plaintext SharedPreferences value is moved
// into secure storage and the old key is deleted. The legacy key is only
// deleted when the secure write actually succeeded.
//
// Tests on the host VM have no Android platform: a MissingPluginException falls
// back to SharedPreferences (mock values), so existing tests keep working.
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

class SecureStore {
  static const MethodChannel _ch = MethodChannel('neonvpn/vpn');

  /// Reads [key] from secure storage, with one-time plaintext migration.
  static Future<String?> read(String key) async {
    String? v;
    var haveSecure = false;
    try {
      final r = await _ch.invokeMethod<dynamic>('secureGet', {'key': key});
      v = r == null ? null : (r['value'] as String?);
      haveSecure = true;
    } on MissingPluginException {
      // Host VM (tests) / non-Android: legacy storage is the only backend.
      final p = await SharedPreferences.getInstance();
      return p.getString(key);
    } catch (_) {
      // A broken secure store (e.g. corrupted keystore) must never break the
      // connection: treat as absent; do NOT fall back to plaintext here.
      return null;
    }
    if (v != null) return v;
    // One-time migration from the pre-secure plaintext key.
    final p = await SharedPreferences.getInstance();
    final legacy = p.getString(key);
    if (legacy == null) return null;
    final ok = await _writeRaw(key, legacy);
    if (ok) await p.remove(key);
    return legacy;
  }

  /// Writes [value] to secure storage and removes any legacy plaintext copy.
  static Future<void> write(String key, String value) async {
    final ok = await _writeRaw(key, value);
    final p = await SharedPreferences.getInstance();
    if (ok && p.get(key) != null) await p.remove(key);
  }

  /// Returns true when the value reached secure storage; false when it only
  /// landed in legacy plaintext storage (host VM / secure-store failure).
  static Future<bool> _writeRaw(String key, String value) async {
    try {
      await _ch.invokeMethod<dynamic>('securePut', {'key': key, 'value': value});
      return true;
    } on MissingPluginException {
      final p = await SharedPreferences.getInstance();
      await p.setString(key, value);
      return false;
    } catch (_) {
      // Secure write failed (keystore issue): keep the old plaintext behaviour
      // so connecting still works; plaintext beats a broken session.
      final p = await SharedPreferences.getInstance();
      await p.setString(key, value);
      return false;
    }
  }

  /// Deletes both the secure entry and any legacy plaintext copy.
  static Future<void> delete(String key) async {
    try {
      await _ch.invokeMethod<dynamic>('secureDelete', {'key': key});
    } on MissingPluginException {
      // fall through: still clear the legacy key
    } catch (_) {}
    final p = await SharedPreferences.getInstance();
    await p.remove(key);
  }
}
