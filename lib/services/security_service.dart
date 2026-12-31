import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Manages Android `FLAG_SECURE`, Keystore-backed session DEK storage
/// (for App Lock OFF mode), signing SHA-1 diagnostics, plain clipboard copy,
/// and MediaStore Downloads saving via the native MethodChannel.
class SecurityService {
  SecurityService({FlutterSecureStorage? secureStorage})
    : _secureStorage =
          secureStorage ??
          const FlutterSecureStorage(
            aOptions: AndroidOptions(
              resetOnError: true,
              migrateOnAlgorithmChange: true,
              storageNamespace: 'lockdx_keystore',
            ),
          );

  static const MethodChannel _channel = MethodChannel(
    'com.ajaydx.lockdx/security',
  );
  static const String _sessionDekKey = 'lockdx_session_dek';

  final FlutterSecureStorage _secureStorage;

  Future<void> setFlagSecure(bool enabled) async {
    try {
      await _channel.invokeMethod<bool>('setScreenshotBlock', <String, dynamic>{
        'enabled': enabled,
      });
    } on PlatformException {
      // Safe no-op on platforms without handler (e.g., widget tests).
    } on MissingPluginException {
      // Safe no-op in unit/widget tests.
    }
  }

  Future<String> getSigningSha1() async {
    try {
      return (await _channel.invokeMethod<String>('getSigningSha1')) ?? '';
    } on PlatformException {
      return '';
    } on MissingPluginException {
      return '';
    }
  }

  /// Copies [sourcePath] into the public Android `Downloads` folder using
  /// `MediaStore.Downloads` on API 29+ (safe fallback on API 24-28).
  /// Returns a map with `uri`, `path`, and `displayName` on success, or `null`.
  Future<Map<String, String>?> saveFileToPublicDownloads({
    required String sourcePath,
    required String fileName,
    required String mimeType,
  }) async {
    try {
      final res = await _channel.invokeMapMethod<String, dynamic>(
        'saveToDownloads',
        <String, dynamic>{
          'sourcePath': sourcePath,
          'fileName': fileName,
          'mimeType': mimeType,
        },
      );
      if (res == null) return null;
      return <String, String>{
        'uri': (res['uri'] as String?) ?? '',
        'path': (res['path'] as String?) ?? '',
        'displayName': (res['displayName'] as String?) ?? fileName,
      };
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  Future<void> saveSessionDek(String encodedDek) async {
    await _secureStorage.write(key: _sessionDekKey, value: encodedDek);
  }

  Future<String?> readSessionDek() async {
    try {
      return await _secureStorage.read(key: _sessionDekKey);
    } catch (_) {
      return null;
    }
  }

  Future<void> wipeSessionDek() async {
    try {
      await _secureStorage.delete(key: _sessionDekKey);
    } catch (_) {
      // Ignore cleanup errors.
    }
  }

  Future<void> copyToClipboard(String value) async {
    await Clipboard.setData(ClipboardData(text: value));
  }

  void dispose() {}
}
