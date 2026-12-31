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

/// Pure password strength estimator (no password generator).
class PasswordStrengthEstimator {
  const PasswordStrengthEstimator._();

  static PasswordStrengthResult estimate(String password) {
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
