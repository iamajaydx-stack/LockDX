import 'dart:math';

enum PasswordStrengthLevel { weak, fair, good, strong, ultra }

class PasswordStrengthResult {
  const PasswordStrengthResult({
    required this.score,
    required this.entropyBits,
    required this.level,
  });

  /// Normalized score in `0.0..1.0`.
  final double score;
  final double entropyBits;
  final PasswordStrengthLevel level;
}

class PasswordGeneratorOptions {
  const PasswordGeneratorOptions({
    this.length = 20,
    this.includeUppercase = true,
    this.includeLowercase = true,
    this.includeNumbers = true,
    this.includeSymbols = true,
    this.excludeAmbiguous = false,
  });

  final int length;
  final bool includeUppercase;
  final bool includeLowercase;
  final bool includeNumbers;
  final bool includeSymbols;
  final bool excludeAmbiguous;

  PasswordGeneratorOptions copyWith({
    int? length,
    bool? includeUppercase,
    bool? includeLowercase,
    bool? includeNumbers,
    bool? includeSymbols,
    bool? excludeAmbiguous,
  }) {
    return PasswordGeneratorOptions(
      length: length ?? this.length,
      includeUppercase: includeUppercase ?? this.includeUppercase,
      includeLowercase: includeLowercase ?? this.includeLowercase,
      includeNumbers: includeNumbers ?? this.includeNumbers,
      includeSymbols: includeSymbols ?? this.includeSymbols,
      excludeAmbiguous: excludeAmbiguous ?? this.excludeAmbiguous,
    );
  }
}

class PasswordGeneratorService {
  PasswordGeneratorService({Random? random})
    : _random = random ?? Random.secure();

  static const String uppercaseChars = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ';
  static const String lowercaseChars = 'abcdefghijklmnopqrstuvwxyz';
  static const String numberChars = '0123456789';
  static const String symbolChars = '!@#\$%^&*()-_=+[]{}<>?';
  static const Set<String> ambiguousChars = <String>{
    '0',
    'O',
    'o',
    '1',
    'l',
    'I',
    '|',
  };

  static const int minLength = 8;
  static const int maxLength = 48;

  final Random _random;

  String _filterAmbiguous(String pool, bool exclude) {
    if (!exclude) return pool;
    final buf = StringBuffer();
    for (var i = 0; i < pool.length; i++) {
      final ch = pool[i];
      if (!ambiguousChars.contains(ch)) buf.write(ch);
    }
    return buf.toString();
  }

  String generate(PasswordGeneratorOptions options) {
    final targetLength = options.length.clamp(minLength, maxLength);
    final activeSets = <String>[];

    if (options.includeUppercase) {
      final s = _filterAmbiguous(uppercaseChars, options.excludeAmbiguous);
      if (s.isNotEmpty) activeSets.add(s);
    }
    if (options.includeLowercase) {
      final s = _filterAmbiguous(lowercaseChars, options.excludeAmbiguous);
      if (s.isNotEmpty) activeSets.add(s);
    }
    if (options.includeNumbers) {
      final s = _filterAmbiguous(numberChars, options.excludeAmbiguous);
      if (s.isNotEmpty) activeSets.add(s);
    }
    if (options.includeSymbols) {
      final s = _filterAmbiguous(symbolChars, options.excludeAmbiguous);
      if (s.isNotEmpty) activeSets.add(s);
    }

    if (activeSets.isEmpty) {
      activeSets.add(
        _filterAmbiguous(lowercaseChars, options.excludeAmbiguous),
      );
    }

    final combined = activeSets.join();
    final chars = <String>[];

    // Guarantee at least one character from each enabled class.
    for (final set in activeSets) {
      if (chars.length < targetLength) {
        chars.add(set[_random.nextInt(set.length)]);
      }
    }

    while (chars.length < targetLength) {
      chars.add(combined[_random.nextInt(combined.length)]);
    }

    // Fisher-Yates shuffle with secure random.
    for (var i = chars.length - 1; i > 0; i--) {
      final j = _random.nextInt(i + 1);
      final tmp = chars[i];
      chars[i] = chars[j];
      chars[j] = tmp;
    }

    return chars.join();
  }

  PasswordStrengthResult estimateStrength(String password) {
    if (password.isEmpty) {
      return const PasswordStrengthResult(
        score: 0,
        entropyBits: 0,
        level: PasswordStrengthLevel.weak,
      );
    }

    var hasLower = false;
    var hasUpper = false;
    var hasDigit = false;
    var hasSymbol = false;

    for (final code in password.runes) {
      if (code >= 97 && code <= 122) {
        hasLower = true;
      } else if (code >= 65 && code <= 90) {
        hasUpper = true;
      } else if (code >= 48 && code <= 57) {
        hasDigit = true;
      } else {
        hasSymbol = true;
      }
    }

    var pool = 0;
    if (hasLower) pool += 26;
    if (hasUpper) pool += 26;
    if (hasDigit) pool += 10;
    if (hasSymbol) pool += 26;
    if (pool == 0) pool = 10;

    final entropy = password.length * (log(pool) / ln2);
    // Slight penalty for heavily repeated characters.
    final uniqueRatio = password.runes.toSet().length / password.length;
    final adjusted = entropy * (0.65 + 0.35 * uniqueRatio);
    final normalized = (adjusted / 110.0).clamp(0.0, 1.0);

    final PasswordStrengthLevel level;
    if (adjusted < 32) {
      level = PasswordStrengthLevel.weak;
    } else if (adjusted < 52) {
      level = PasswordStrengthLevel.fair;
    } else if (adjusted < 72) {
      level = PasswordStrengthLevel.good;
    } else if (adjusted < 95) {
      level = PasswordStrengthLevel.strong;
    } else {
      level = PasswordStrengthLevel.ultra;
    }

    return PasswordStrengthResult(
      score: normalized,
      entropyBits: adjusted,
      level: level,
    );
  }
}
