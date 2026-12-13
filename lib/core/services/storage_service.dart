import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A clean-architecture wrapper around [SharedPreferences] for persistent
/// key-value storage.
///
/// [StorageService] is registered as a singleton in [DependencyInjection]
/// and is available app-wide via `Get.find<StorageService>()`.
///
/// **Supported Types:** `String`, `int`, `double`, `bool`, `List<String>`
///
/// **Usage:**
/// ```dart
/// final storage = Get.find<StorageService>();
///
/// // Write
/// await storage.setString(StorageKeys.userEmail, 'a@b.com');
/// await storage.setBool(StorageKeys.isLoggedIn, true);
///
/// // Read
/// final email = storage.getString(StorageKeys.userEmail);
/// final isLoggedIn = storage.getBool(StorageKeys.isLoggedIn) ?? false;
///
/// // Remove
/// await storage.remove(StorageKeys.userEmail);
///
/// // Auth token: use saveAuthToken / authToken / clearAuthToken (secure storage)
///
/// // Clear all stored data
/// await storage.clear();
/// ```
///
/// **Initialization:**
/// Called automatically via [DependencyInjection.init()] before the app runs.
/// Do not call [init] manually unless in tests.
class StorageService {
  late SharedPreferences _prefs;

  /// Initializes the underlying [SharedPreferences] instance.
  ///
  /// This is called once during app startup via [DependencyInjection.init()].
  Future<void> init() async {
    _prefs = await SharedPreferences.getInstance();
    await _initSecureSession();
  }

  // ─── Auth session (secure storage) ───────────────────────────────────────
  //
  // The auth token lives in the platform keystore (iOS Keychain / Android
  // Keystore) instead of SharedPreferences. A copy is kept in memory so the
  // Dio interceptor can read it synchronously.
  //
  // "Remember me" off → the token is held in memory only and is gone when
  // the app process ends. "Remember me" on → it is also written to secure
  // storage and restored on the next launch.

  static const FlutterSecureStorage _secure = FlutterSecureStorage();

  String? _authToken;

  /// The current session's bearer token, or null when signed out.
  String? get authToken => _authToken;

  bool get hasAuthToken => _authToken != null && _authToken!.isNotEmpty;

  Future<void> _initSecureSession() async {
    try {
      // iOS keeps Keychain items after an uninstall. A missing marker in
      // SharedPreferences (which *is* wiped) means this is a fresh install,
      // so drop any token a previous install left behind.
      if (_prefs.getBool(StorageKeys.secureStoreReady) != true) {
        await _secure.delete(key: StorageKeys.authToken);
        await _secure.delete(key: StorageKeys.refreshToken);
        await _prefs.setBool(StorageKeys.secureStoreReady, true);
      }

      // One-time migration: older builds kept the token in plain
      // SharedPreferences. Move it to secure storage and delete the copy.
      final legacy = _prefs.getString(StorageKeys.authToken);
      if (legacy != null && legacy.isNotEmpty) {
        await _secure.write(key: StorageKeys.authToken, value: legacy);
        await _prefs.setBool(StorageKeys.rememberMe, true);
      }
      await _prefs.remove(StorageKeys.authToken);
      await _prefs.remove(StorageKeys.refreshToken);

      _authToken = await _secure.read(key: StorageKeys.authToken);
    } catch (e) {
      debugPrint('Secure storage unavailable: $e');
      _authToken = null;
    }
  }

  /// Starts a session. When [persist] is false the token is not written to
  /// disk, so the user has to sign in again after the app is closed.
  Future<void> saveAuthToken(String token, {required bool persist}) async {
    _authToken = token;
    try {
      if (persist) {
        await _secure.write(key: StorageKeys.authToken, value: token);
      } else {
        await _secure.delete(key: StorageKeys.authToken);
      }
    } catch (e) {
      debugPrint('Secure storage write failed: $e');
    }
  }

  /// Ends the session in memory and on disk.
  Future<void> clearAuthToken() async {
    _authToken = null;
    try {
      await _secure.delete(key: StorageKeys.authToken);
      await _secure.delete(key: StorageKeys.refreshToken);
    } catch (e) {
      debugPrint('Secure storage delete failed: $e');
    }
  }

  // ─── String ──────────────────────────────────────────────────────────────

  Future<bool> setString(String key, String value) =>
      _prefs.setString(key, value);

  String? getString(String key) => _prefs.getString(key);

  // ─── Int ─────────────────────────────────────────────────────────────────

  Future<bool> setInt(String key, int value) => _prefs.setInt(key, value);

  int? getInt(String key) => _prefs.getInt(key);

  // ─── Double ──────────────────────────────────────────────────────────────

  Future<bool> setDouble(String key, double value) =>
      _prefs.setDouble(key, value);

  double? getDouble(String key) => _prefs.getDouble(key);

  // ─── Bool ────────────────────────────────────────────────────────────────

  Future<bool> setBool(String key, bool value) => _prefs.setBool(key, value);

  bool? getBool(String key) => _prefs.getBool(key);

  // ─── List<String> ────────────────────────────────────────────────────────

  Future<bool> setStringList(String key, List<String> value) =>
      _prefs.setStringList(key, value);

  List<String>? getStringList(String key) => _prefs.getStringList(key);

  // ─── Utility ─────────────────────────────────────────────────────────────

  /// Returns `true` if [key] exists in storage.
  bool containsKey(String key) => _prefs.containsKey(key);

  /// Removes a single [key] from storage.
  Future<bool> remove(String key) => _prefs.remove(key);

  /// Removes all stored data. Use with caution.
  Future<bool> clear() => _prefs.clear();

  /// Returns every key currently stored.
  Set<String> getKeys() => _prefs.getKeys();
}

/// Predefined key constants for [StorageService].
///
/// Always use these constants instead of raw strings to avoid typos
/// and to have a single source of truth for all storage keys.
///
/// **Usage:**
/// ```dart
/// await storage.saveAuthToken(token, persist: rememberMe);
/// final token = storage.authToken;
/// ```
///
/// Add new keys here as your feature set grows.
abstract class StorageKeys {
  StorageKeys._();

  // ─── Auth ─────────────────────────────────────────────────────────────────
  static const String authToken = 'auth_token';
  static const String refreshToken = 'refresh_token';
  static const String isLoggedIn = 'is_logged_in';
  static const String rememberMe = 'remember_me';
  static const String rememberedEmail = 'remembered_email';

  /// Set once secure storage has been initialised on this install.
  static const String secureStoreReady = 'secure_store_ready';

  // ─── User ─────────────────────────────────────────────────────────────────
  static const String userId = 'user_id';
  static const String userName = 'user_name';
  static const String userEmail = 'user_email';

  // ─── App Settings ─────────────────────────────────────────────────────────
  static const String isDarkMode = 'is_dark_mode';
  static const String selectedLanguage = 'selected_language';
  static const String isFirstLaunch = 'is_first_launch';

  // Add more keys below as needed:
  // static const String fcmToken = 'fcm_token';
  // static const String lastSyncTime = 'last_sync_time';
}
