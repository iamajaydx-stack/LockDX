import 'package:uuid/uuid.dart';

import '../models/vault_models.dart';

class CsvImportPreview {
  const CsvImportPreview({
    required this.entries,
    required this.duplicateIndices,
    required this.skippedRows,
    required this.totalRows,
    this.errorMessage,
  });

  final List<PasswordEntry> entries;
  final Set<int> duplicateIndices;
  final int skippedRows;
  final int totalRows;
  final String? errorMessage;

  bool get hasError => errorMessage != null;
  int get duplicateCount => duplicateIndices.length;
  int get uniqueCount => entries.length - duplicateIndices.length;
}

/// RFC-4180 CSV parser tailored for Chrome / Google Passwords exports
/// (`name,url,username,password,note`) with flexible header casing.
class CsvImportService {
  static const Uuid _uuid = Uuid();

  /// Parses raw RFC-4180 CSV into rows of string fields, preserving quoted
  /// commas, escaped double quotes (`""`), and embedded newlines.
  List<List<String>> parseRfc4180(String rawCsv) {
    // Strip UTF-8 BOM if present.
    var input = rawCsv;
    if (input.startsWith('\uFEFF')) {
      input = input.substring(1);
    }

    final rows = <List<String>>[];
    var currentRow = <String>[];
    final field = StringBuffer();
    var inQuotes = false;

    for (var i = 0; i < input.length; i++) {
      final ch = input[i];
      if (inQuotes) {
        if (ch == '"') {
          if (i + 1 < input.length && input[i + 1] == '"') {
            field.write('"');
            i++;
          } else {
            inQuotes = false;
          }
        } else {
          field.write(ch);
        }
      } else {
        if (ch == '"') {
          inQuotes = true;
        } else if (ch == ',') {
          currentRow.add(field.toString());
          field.clear();
        } else if (ch == '\r') {
          if (i + 1 < input.length && input[i + 1] == '\n') {
            i++;
          }
          currentRow.add(field.toString());
          field.clear();
          rows.add(currentRow);
          currentRow = <String>[];
        } else if (ch == '\n') {
          currentRow.add(field.toString());
          field.clear();
          rows.add(currentRow);
          currentRow = <String>[];
        } else {
          field.write(ch);
        }
      }
    }

    // Flush trailing field/row.
    if (field.isNotEmpty || currentRow.isNotEmpty) {
      currentRow.add(field.toString());
      rows.add(currentRow);
    }

    // Drop completely empty trailing lines.
    rows.removeWhere((row) => row.length == 1 && row.first.trim().isEmpty);
    return rows;
  }

  CsvImportPreview parseChromePasswordsCsv({
    required String rawCsv,
    required List<PasswordEntry> existingEntries,
    String? targetFolderId,
  }) {
    final rows = parseRfc4180(rawCsv);
    if (rows.isEmpty) {
      return const CsvImportPreview(
        entries: <PasswordEntry>[],
        duplicateIndices: <int>{},
        skippedRows: 0,
        totalRows: 0,
        errorMessage: 'CSV file is empty.',
      );
    }

    final header = rows.first.map((h) => h.trim().toLowerCase()).toList();
    int findCol(List<String> aliases) {
      for (final alias in aliases) {
        final idx = header.indexOf(alias);
        if (idx >= 0) return idx;
      }
      return -1;
    }

    final nameCol = findCol(const <String>['name', 'title', 'app', 'site']);
    final urlCol = findCol(const <String>[
      'url',
      'uri',
      'website',
      'login_uri',
    ]);
    final userCol = findCol(const <String>[
      'username',
      'user',
      'email',
      'login_username',
    ]);
    final passCol = findCol(const <String>[
      'password',
      'pass',
      'login_password',
    ]);
    final noteCol = findCol(const <String>[
      'note',
      'notes',
      'comment',
      'comments',
    ]);

    if (passCol < 0 && urlCol < 0 && nameCol < 0) {
      return const CsvImportPreview(
        entries: <PasswordEntry>[],
        duplicateIndices: <int>{},
        skippedRows: 0,
        totalRows: 0,
        errorMessage:
            'Missing required columns (name, url, username, password).',
      );
    }

    final existingSignatures = <String>{
      for (final e in existingEntries.where((x) => !x.isDeleted))
        _signatureFor(e),
    };
    final seenInFile = <String>{};

    final now = DateTime.now().toUtc();
    final entries = <PasswordEntry>[];
    final duplicateIndices = <int>{};
    var skipped = 0;

    for (var r = 1; r < rows.length; r++) {
      final row = rows[r];
      String cell(int col) =>
          (col >= 0 && col < row.length) ? row[col].trim() : '';

      final rawName = cell(nameCol);
      final url = cell(urlCol);
      final username = cell(userCol);
      final password = cell(passCol);
      final notes = cell(noteCol);

      if (rawName.isEmpty &&
          url.isEmpty &&
          username.isEmpty &&
          password.isEmpty) {
        skipped++;
        continue;
      }
      if (password.isEmpty) {
        skipped++;
        continue;
      }

      final title = rawName.isNotEmpty
          ? rawName
          : _deriveTitleFromUrl(
              url,
              fallback: username.isNotEmpty ? username : 'Imported',
            );
      final category = PasswordCategory.inferFromText(title, url);

      final entry = PasswordEntry(
        id: _uuid.v4(),
        title: title,
        url: url,
        username: username,
        password: password,
        notes: notes,
        folderId: targetFolderId,
        category: category,
        createdAt: now,
        updatedAt: now,
      );

      final sig = _signatureFor(entry);
      if (existingSignatures.contains(sig) || seenInFile.contains(sig)) {
        duplicateIndices.add(entries.length);
      } else {
        seenInFile.add(sig);
      }
      entries.add(entry);
    }

    return CsvImportPreview(
      entries: entries,
      duplicateIndices: duplicateIndices,
      skippedRows: skipped,
      totalRows: rows.length - 1,
    );
  }

  String _signatureFor(PasswordEntry e) {
    final host = _normalizeHost(e.url);
    final key = host.isNotEmpty ? host : e.title.trim().toLowerCase();
    return '$key|${e.username.trim().toLowerCase()}|${e.password}';
  }

  String _normalizeHost(String url) {
    if (url.trim().isEmpty) return '';
    final candidate = url.contains('://')
        ? url.trim()
        : 'https://${url.trim()}';
    final uri = Uri.tryParse(candidate);
    if (uri == null || uri.host.isEmpty) return url.trim().toLowerCase();
    return uri.host.toLowerCase().replaceFirst(RegExp(r'^www\.'), '');
  }

  String _deriveTitleFromUrl(String url, {required String fallback}) {
    final host = _normalizeHost(url);
    if (host.isEmpty) return fallback;
    final parts = host.split('.');
    final base = parts.isNotEmpty ? parts.first : host;
    if (base.isEmpty) return fallback;
    return base[0].toUpperCase() + base.substring(1);
  }
}
