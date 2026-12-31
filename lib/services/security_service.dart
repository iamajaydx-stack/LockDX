import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class FaceAuthCapabilities {
  const FaceAuthCapabilities({
    this.hasFaceFeature = false,
    this.hasIrisFeature = false,
    this.hasFingerprintFeature = false,
    this.canAuthenticateWeak = false,
    this.canAuthenticateStrong = false,
    this.weakStatus = 'unknown',
    this.strongStatus = 'unknown',
    this.manufacturer = '',
    this.model = '',
    this.sdkInt = 0,
  });

  final bool hasFaceFeature;
  final bool hasIrisFeature;
  final bool hasFingerprintFeature;
  final bool canAuthenticateWeak;
  final bool canAuthenticateStrong;
  final String weakStatus;
  final String strongStatus;
  final String manufacturer;
  final String model;
  final int sdkInt;

  bool get isXiaomiFamily {
    final m = manufacturer.toLowerCase();
    return m.contains('xiaomi') || m.contains('redmi') || m.contains('poco');
  }

  /// True when Android reports a usable weak/face biometric prompt to apps.
  bool get supportsAppFacePrompt =>
      canAuthenticateWeak && (hasFaceFeature || !hasFingerprintFeature);

  factory FaceAuthCapabilities.fromMap(Map<Object?, Object?> map) {
    return FaceAuthCapabilities(
      hasFaceFeature: (map['hasFaceFeature'] as bool?) ?? false,
      hasIrisFeature: (map['hasIrisFeature'] as bool?) ?? false,
      hasFingerprintFeature: (map['hasFingerprintFeature'] as bool?) ?? false,
      canAuthenticateWeak: (map['canAuthenticateWeak'] as bool?) ?? false,
      canAuthenticateStrong: (map['canAuthenticateStrong'] as bool?) ?? false,
      weakStatus: (map['weakStatus'] as String?) ?? 'unknown',
      strongStatus: (map['strongStatus'] as String?) ?? 'unknown',
      manufacturer: (map['manufacturer'] as String?) ?? '',
      model: (map['model'] as String?) ?? '',
      sdkInt: (map['sdkInt'] as num?)?.toInt() ?? 0,
    );
  }
}

/// Manages Android `FLAG_SECURE`, Keystore-backed DEK storage (v11 API),
/// Face Lock capability detection, and auto-clearing clipboard.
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
  static const String _faceDekKey = 'lockdx_face_dek';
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

  Future<FaceAuthCapabilities> getFaceAuthCapabilities() async {
    try {
      final raw = await _channel.invokeMapMethod<Object?, Object?>(
        'getFaceAuthCapabilities',
      );
      if (raw != null) {
        return FaceAuthCapabilities.fromMap(raw);
      }
    } on PlatformException {
      // Return safe default below.
    } on MissingPluginException {
      // Return safe default below.
    }
    return const FaceAuthCapabilities();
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

  Future<void> saveFaceDek(String encodedDek) async {
    await _secureStorage.write(key: _faceDekKey, value: encodedDek);
  }

  Future<String?> readFaceDek() async {
    try {
      return await _secureStorage.read(key: _faceDekKey);
    } catch (_) {
      return null;
    }
  }

  Future<void> wipeFaceDek() async {
    try {
      await _secureStorage.delete(key: _faceDekKey);
    } catch (_) {
      // Ignore cleanup errors.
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
    await wipeFaceDek();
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
