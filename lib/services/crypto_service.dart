import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart' as hash_crypto;
import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';

class InvalidMasterPasswordException implements Exception {
  const InvalidMasterPasswordException([
    this.message = 'Incorrect Master Password',
  ]);
  final String message;

  @override
  String toString() => message;
}

class VaultCryptoBundle {
  const VaultCryptoBundle({
    required this.dek,
    required this.saltBase64,
    required this.pbkdf2Iterations,
    required this.wrappedDek,
    required this.verificationToken,
  });

  final Uint8List dek;
  final String saltBase64;
  final int pbkdf2Iterations;
  final Map<String, dynamic> wrappedDek;
  final Map<String, dynamic> verificationToken;
}

class _Pbkdf2Request {
  const _Pbkdf2Request({
    required this.password,
    required this.salt,
    required this.iterations,
  });

  final String password;
  final Uint8List salt;
  final int iterations;
}

class _EncryptRequest {
  const _EncryptRequest({
    required this.plaintext,
    required this.keyBytes,
    required this.nonce,
  });

  final Uint8List plaintext;
  final Uint8List keyBytes;
  final Uint8List nonce;
}

class _DecryptRequest {
  const _DecryptRequest({required this.envelope, required this.keyBytes});

  final Map<String, dynamic> envelope;
  final Uint8List keyBytes;
}

Future<Uint8List> _deriveKeyWorker(_Pbkdf2Request req) async {
  final pbkdf2 = Pbkdf2(
    macAlgorithm: Hmac.sha256(),
    iterations: req.iterations,
    bits: 256,
  );
  final secretKey = await pbkdf2.deriveKeyFromPassword(
    password: req.password,
    nonce: req.salt,
  );
  final bytes = await secretKey.extractBytes();
  return Uint8List.fromList(bytes);
}

Future<Map<String, dynamic>> _aesGcmEncryptWorker(_EncryptRequest req) async {
  final algorithm = AesGcm.with256bits();
  final secretKey = SecretKey(req.keyBytes);
  final box = await algorithm.encrypt(
    req.plaintext,
    secretKey: secretKey,
    nonce: req.nonce,
  );
  return <String, dynamic>{
    'v': 1,
    'n': base64Encode(box.nonce),
    'c': base64Encode(box.cipherText),
    't': base64Encode(box.mac.bytes),
  };
}

Future<Uint8List> _aesGcmDecryptWorker(_DecryptRequest req) async {
  final algorithm = AesGcm.with256bits();
  final secretKey = SecretKey(req.keyBytes);
  final nonce = base64Decode(req.envelope['n'] as String);
  final cipherText = base64Decode(req.envelope['c'] as String);
  final macBytes = base64Decode(req.envelope['t'] as String);
  final box = SecretBox(cipherText, nonce: nonce, mac: Mac(macBytes));
  final clearBytes = await algorithm.decrypt(box, secretKey: secretKey);
  return Uint8List.fromList(clearBytes);
}

/// Client-side cryptography service implementing:
/// - PBKDF2-HMAC-SHA256 (100,000+ iterations) inside a Dart isolate
/// - Random 256-bit DEK wrapped by derived KEK
/// - AES-256-GCM with unique random 96-bit nonce per payload
class CryptoService {
  static const int defaultIterations = 120000;
  static const int keyLengthBytes = 32;
  static const int saltLengthBytes = 32;
  static const int nonceLengthBytes = 12;
  static const int isolateThresholdBytes = 16 * 1024;
  static const String verificationMarker = 'LOCKDX_VERIFIED_V1';

  final Random _secureRandom = Random.secure();

  Uint8List _randomBytes(int length) {
    final out = Uint8List(length);
    for (var i = 0; i < length; i++) {
      out[i] = _secureRandom.nextInt(256);
    }
    return out;
  }

  /// Creates a new random salt, derives a KEK in an isolate, creates a random
  /// 256-bit DEK, wraps the DEK with the KEK, and stores an encrypted check token.
  Future<VaultCryptoBundle> createVaultCrypto(
    String masterPassword, {
    int iterations = defaultIterations,
    bool useIsolate = true,
  }) async {
    final salt = _randomBytes(saltLengthBytes);
    final dek = _randomBytes(keyLengthBytes);
    final kek = await deriveKek(
      masterPassword,
      salt,
      iterations: iterations,
      useIsolate: useIsolate,
    );
    try {
      final wrappedDek = await encryptBytes(dek, kek, useIsolate: false);
      final verificationToken = await encryptBytes(
        Uint8List.fromList(utf8.encode(verificationMarker)),
        dek,
        useIsolate: false,
      );
      return VaultCryptoBundle(
        dek: dek,
        saltBase64: base64Encode(salt),
        pbkdf2Iterations: iterations,
        wrappedDek: wrappedDek,
        verificationToken: verificationToken,
      );
    } finally {
      wipeKey(kek);
    }
  }

  /// Derives a 256-bit KEK from [masterPassword] + [salt] using PBKDF2-HMAC-SHA256.
  Future<Uint8List> deriveKek(
    String masterPassword,
    Uint8List salt, {
    int iterations = defaultIterations,
    bool useIsolate = true,
  }) async {
    final req = _Pbkdf2Request(
      password: masterPassword,
      salt: salt,
      iterations: iterations,
    );
    if (useIsolate) {
      return compute(_deriveKeyWorker, req);
    }
    return _deriveKeyWorker(req);
  }

  /// Verifies [masterPassword] by unwrapping the DEK and verifying the encrypted marker.
  Future<Uint8List> unlockWithMasterPassword({
    required String masterPassword,
    required String saltBase64,
    required int iterations,
    required Map<String, dynamic> wrappedDek,
    required Map<String, dynamic> verificationToken,
    bool useIsolate = true,
  }) async {
    final salt = base64Decode(saltBase64);
    final kek = await deriveKek(
      masterPassword,
      salt,
      iterations: iterations,
      useIsolate: useIsolate,
    );
    try {
      final dek = await decryptBytes(wrappedDek, kek, useIsolate: false);
      final check = await verifyDek(dek, verificationToken);
      if (!check) {
        wipeKey(dek);
        throw const InvalidMasterPasswordException();
      }
      return dek;
    } on SecretBoxAuthenticationError {
      throw const InvalidMasterPasswordException();
    } catch (e) {
      if (e is InvalidMasterPasswordException) rethrow;
      throw const InvalidMasterPasswordException();
    } finally {
      wipeKey(kek);
    }
  }

  /// Re-wraps the existing [currentDek] under a new Master Password without
  /// re-encrypting password entries or Vault media.
  Future<VaultCryptoBundle> rewrapDek({
    required String newMasterPassword,
    required Uint8List currentDek,
    required Map<String, dynamic> verificationToken,
    int iterations = defaultIterations,
    bool useIsolate = true,
  }) async {
    final salt = _randomBytes(saltLengthBytes);
    final newKek = await deriveKek(
      newMasterPassword,
      salt,
      iterations: iterations,
      useIsolate: useIsolate,
    );
    try {
      final wrappedDek = await encryptBytes(
        currentDek,
        newKek,
        useIsolate: false,
      );
      return VaultCryptoBundle(
        dek: Uint8List.fromList(currentDek),
        saltBase64: base64Encode(salt),
        pbkdf2Iterations: iterations,
        wrappedDek: wrappedDek,
        verificationToken: verificationToken,
      );
    } finally {
      wipeKey(newKek);
    }
  }

  Future<bool> verifyDek(
    Uint8List dek,
    Map<String, dynamic> verificationToken,
  ) async {
    try {
      final bytes = await decryptBytes(
        verificationToken,
        dek,
        useIsolate: false,
      );
      return utf8.decode(bytes) == verificationMarker;
    } catch (_) {
      return false;
    }
  }

  Future<Map<String, dynamic>> encryptBytes(
    Uint8List plaintext,
    Uint8List keyBytes, {
    bool useIsolate = true,
  }) async {
    final req = _EncryptRequest(
      plaintext: plaintext,
      keyBytes: Uint8List.fromList(keyBytes),
      nonce: _randomBytes(nonceLengthBytes),
    );
    if (useIsolate && plaintext.length >= isolateThresholdBytes) {
      return compute(_aesGcmEncryptWorker, req);
    }
    return _aesGcmEncryptWorker(req);
  }

  Future<Uint8List> decryptBytes(
    Map<String, dynamic> envelope,
    Uint8List keyBytes, {
    bool useIsolate = true,
  }) async {
    final cipherB64 = envelope['c'] as String?;
    final req = _DecryptRequest(
      envelope: envelope,
      keyBytes: Uint8List.fromList(keyBytes),
    );
    if (useIsolate &&
        cipherB64 != null &&
        cipherB64.length >= isolateThresholdBytes) {
      return compute(_aesGcmDecryptWorker, req);
    }
    return _aesGcmDecryptWorker(req);
  }

  Future<String> encryptJsonMap(
    Map<String, dynamic> map,
    Uint8List dek, {
    bool useIsolate = true,
  }) async {
    final bytes = Uint8List.fromList(utf8.encode(jsonEncode(map)));
    final envelope = await encryptBytes(bytes, dek, useIsolate: useIsolate);
    return jsonEncode(envelope);
  }

  Future<Map<String, dynamic>> decryptJsonMap(
    String envelopeJson,
    Uint8List dek, {
    bool useIsolate = true,
  }) async {
    final decoded = jsonDecode(envelopeJson);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Invalid encrypted envelope format');
    }
    final clearBytes = await decryptBytes(decoded, dek, useIsolate: useIsolate);
    final payload = jsonDecode(utf8.decode(clearBytes));
    if (payload is! Map<String, dynamic>) {
      throw const FormatException('Invalid decrypted payload format');
    }
    return payload;
  }

  /// Computes a SHA-256 hex digest for lightweight unchanged-upload detection.
  String sha256HexString(String value) {
    return hash_crypto.sha256.convert(utf8.encode(value)).toString();
  }

  String encodeKeyBase64(Uint8List keyBytes) => base64Encode(keyBytes);

  Uint8List decodeKeyBase64(String encoded) =>
      Uint8List.fromList(base64Decode(encoded));

  /// Best-effort in-memory wiping when locking or signing out.
  void wipeKey(Uint8List? keyBytes) {
    if (keyBytes == null) return;
    for (var i = 0; i < keyBytes.length; i++) {
      keyBytes[i] = 0;
    }
  }
}
