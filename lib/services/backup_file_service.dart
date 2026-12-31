import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';

import '../models/vault_models.dart';
import 'crypto_service.dart';

class InvalidBackupFileException implements Exception {
  const InvalidBackupFileException([
    this.message = 'Invalid .lockdx backup file',
  ]);
  final String message;

  @override
  String toString() => message;
}

class ParsedBackupFile {
  const ParsedBackupFile({
    required this.manifest,
    required this.encryptedPasswordsEnvelope,
    this.encryptedVaultFoldersEnvelope,
    this.createdAt,
  });

  final VaultManifest manifest;
  final String encryptedPasswordsEnvelope;
  final String? encryptedVaultFoldersEnvelope;
  final DateTime? createdAt;
}

/// Self-contained AES-256-GCM encrypted `.lockdx` backup file helper.
/// Zero Google Cloud Console, zero OAuth, zero login errors required.
class BackupFileService {
  static const String formatId = 'lockdx_backup_v1';

  static String generateFileName({DateTime? now}) {
    final dt = (now ?? DateTime.now()).toLocal();
    final stamp = DateFormat('yyyy-MM-dd-HHmm').format(dt);
    return 'LockDX-Backup-$stamp.lockdx';
  }

  /// Builds a single encrypted `.lockdx` JSON string containing the wrapped DEK
  /// manifest, encrypted passwords/folders/notes/Recycle Bin, and encrypted Vault
  /// custom folder metadata. Zero plaintext secrets leave the device.
  static Future<String> buildEncryptedBackupJson({
    required CryptoService crypto,
    required Uint8List dek,
    required VaultManifest manifest,
    required List<PasswordEntry> passwords,
    required List<VaultFolder> passwordFolders,
    required List<VaultFolder> vaultFolders,
    DateTime? now,
    bool useIsolate = true,
  }) async {
    final stamp = (now ?? DateTime.now()).toUtc();
    final passwordPayload = EncryptedVaultPayload(
      passwords: passwords,
      passwordFolders: passwordFolders,
      updatedAt: stamp,
    );
    final encryptedPasswords = await crypto.encryptJsonMap(
      passwordPayload.toJson(),
      dek,
      useIsolate: useIsolate,
    );
    final encryptedVaultFolders = await crypto.encryptJsonMap(
      <String, dynamic>{
        'vaultFolders': vaultFolders.map((f) => f.toJson()).toList(),
      },
      dek,
      useIsolate: useIsolate,
    );

    final bundle = <String, dynamic>{
      'format': formatId,
      'createdAt': stamp.toIso8601String(),
      'manifest': manifest.toJson(),
      'encryptedPasswords': encryptedPasswords,
      'encryptedVaultFolders': encryptedVaultFolders,
    };
    return jsonEncode(bundle);
  }

  static ParsedBackupFile parseBackupJson(String rawJson) {
    final trimmed = rawJson.trim();
    if (trimmed.isEmpty) {
      throw const InvalidBackupFileException('Backup file is empty.');
    }
    final dynamic decoded;
    try {
      decoded = jsonDecode(trimmed);
    } catch (_) {
      throw const InvalidBackupFileException(
        'File is not a valid .lockdx JSON backup.',
      );
    }
    if (decoded is! Map<String, dynamic>) {
      throw const InvalidBackupFileException();
    }
    if (decoded['format'] != formatId) {
      throw const InvalidBackupFileException('Unsupported backup file format.');
    }
    final rawManifest = decoded['manifest'];
    final rawPasswords = decoded['encryptedPasswords'];
    if (rawManifest is! Map<String, dynamic> ||
        rawPasswords is! String ||
        rawPasswords.isEmpty) {
      throw const InvalidBackupFileException(
        'Backup file is missing required encrypted data.',
      );
    }
    final manifest = VaultManifest.fromJson(rawManifest);
    if (manifest.saltBase64.isEmpty ||
        manifest.wrappedDek.isEmpty ||
        manifest.verificationToken.isEmpty) {
      throw const InvalidBackupFileException(
        'Backup encryption metadata is incomplete.',
      );
    }
    final createdStr = decoded['createdAt'] as String?;
    return ParsedBackupFile(
      manifest: manifest,
      encryptedPasswordsEnvelope: rawPasswords,
      encryptedVaultFoldersEnvelope:
          decoded['encryptedVaultFolders'] as String?,
      createdAt: createdStr == null
          ? null
          : DateTime.tryParse(createdStr)?.toUtc(),
    );
  }

  static Future<File> writeTempBackupFile({
    required String content,
    String? fileName,
  }) async {
    final tempDir = await getTemporaryDirectory();
    final name = fileName ?? generateFileName();
    final file = File('${tempDir.path}/$name');
    await file.writeAsString(content, flush: true);
    return file;
  }
}
