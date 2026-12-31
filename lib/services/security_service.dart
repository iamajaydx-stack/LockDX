import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Manages Android `FLAG_SECURE`, Keystore-backed session DEK storage
/// (for App Lock OFF mode), signing SHA-1 diagnostics, and auto-clearing clipboard.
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
  Timer? _clipboardTimer;
  String? _lastCopiedValue;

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

  Future<void> wipeAllKeystoreSecrets() async {
    await wipeSessionDek();
  }

  Future<void> copyToClipboard(
    String value, {
    required int clearAfterSeconds,
    bool sensitive = true,
  }) async {
    _clipboardTimer?.cancel();
    _clipboardTimer = null;

    await Clipboard.setData(ClipboardData(text: value));
    if (!sensitive || clearAfterSeconds <= 0) {
      _lastCopiedValue = null;
      return;
    }

    _lastCopiedValue = value;
    _clipboardTimer = Timer(Duration(seconds: clearAfterSeconds), () async {
      final expected = _lastCopiedValue;
      _lastCopiedValue = null;
      _clipboardTimer = null;
      if (expected == null) return;
      try {
        final current = await Clipboard.getData(Clipboard.kTextPlain);
        // On Android 13+ background reads may return null; still clear if matching or null.
        if (current?.text == expected || current?.text == null) {
          await Clipboard.setData(const ClipboardData(text: ''));
        }
      } catch (_) {
        // Ignore clipboard errors gracefully on restricted background states.
      }
    });
  }

  void dispose() {
    _clipboardTimer?.cancel();
    _clipboardTimer = null;
    _lastCopiedValue = null;
  }
}
