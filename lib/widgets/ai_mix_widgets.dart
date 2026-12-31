import 'package:material_ui/material_ui.dart';

import '../models/vault_models.dart';
import '../services/password_generator_service.dart';
import '../theme/app_theme.dart';

/// Gradient wordmark (`LockDX`) using ShaderMask — zero blur layers, GPU-light.
class AiGradientText extends StatelessWidget {
  const AiGradientText(this.text, {super.key, required this.style});

  final String text;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    final c = context.aiColors;
    return ShaderMask(
      blendMode: BlendMode.srcIn,
      shaderCallback: (bounds) => c.brandGradient.createShader(
        Rect.fromLTWH(0, 0, bounds.width, bounds.height),
      ),
      child: Text(text, style: style),
    );
  }
}

/// Crisp DX logo emblem widget reusing our generated `assets/icon.png` or
/// lightweight vector fallback ring.
class DxBrandEmblem extends StatelessWidget {
  const DxBrandEmblem({super.key, this.size = 76});

  final double size;

  @override
  Widget build(BuildContext context) {
    final c = context.aiColors;
    return Container(
      width: size,
      height: size,
      padding: const EdgeInsets.all(2.5),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(size * 0.28),
        gradient: c.brandGradient,
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(size * 0.255),
        child: Container(
          color: const Color(0xFF0B0D14),
          alignment: Alignment.center,
          child: Image.asset(
            'assets/icon.png',
            width: size,
            height: size,
            fit: BoxFit.cover,
            errorBuilder: (_, _, _) => Text(
              'DX',
              style: TextStyle(
                color: Colors.white,
                fontSize: size * 0.34,
                fontWeight: FontWeight.w900,
                letterSpacing: -1,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// GPU-light gradient-bordered container (no BackdropFilter blur).
class AiGradientBorderCard extends StatelessWidget {
  const AiGradientBorderCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(14),
    this.radius = 16,
    this.strokeWidth = 1.2,
    this.margin,
    this.backgroundColor,
    this.onTap,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final double strokeWidth;
  final EdgeInsetsGeometry? margin;
  final Color? backgroundColor;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.aiColors;
    final inner = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: backgroundColor ?? c.surface,
        borderRadius: BorderRadius.circular(radius - strokeWidth),
      ),
      child: child,
    );

    final framed = Container(
      margin: margin,
      padding: EdgeInsets.all(strokeWidth),
      decoration: BoxDecoration(
        gradient: c.borderGradient,
        borderRadius: BorderRadius.circular(radius),
      ),
      child: onTap == null
          ? inner
          : Material(
              color: Colors.transparent,
              borderRadius: BorderRadius.circular(radius - strokeWidth),
              child: InkWell(
                borderRadius: BorderRadius.circular(radius - strokeWidth),
                onTap: onTap,
                child: inner,
              ),
            ),
    );

    return framed;
  }
}

/// Primary Artificial AI Mix gradient action button.
class AiGradientButton extends StatelessWidget {
  const AiGradientButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.isLoading = false,
    this.height = 50,
    this.radius = 14,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool isLoading;
  final double height;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final c = context.aiColors;
    final disabled = onPressed == null || isLoading;
    return Opacity(
      opacity: disabled ? 0.65 : 1.0,
      child: Container(
        height: height,
        decoration: BoxDecoration(
          gradient: c.buttonGradient,
          borderRadius: BorderRadius.circular(radius),
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(radius),
            onTap: disabled ? null : onPressed,
            child: Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 18),
                child: isLoading
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.2,
                          valueColor: AlwaysStoppedAnimation<Color>(
                            Colors.white,
                          ),
                        ),
                      )
                    : Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          if (icon != null) ...<Widget>[
                            Icon(icon, color: Colors.white, size: 20),
                            const SizedBox(width: 8),
                          ],
                          Flexible(
                            child: Text(
                              label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.1,
                              ),
                            ),
                          ),
                        ],
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Gradient floating action button for adding passwords or vault items.
class AiGradientFab extends StatelessWidget {
  const AiGradientFab({
    super.key,
    required this.onPressed,
    required this.tooltip,
    this.icon = Icons.add_rounded,
  });

  final VoidCallback onPressed;
  final String tooltip;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final c = context.aiColors;
    return Tooltip(
      message: tooltip,
      child: Container(
        width: 56,
        height: 56,
        decoration: BoxDecoration(
          gradient: c.brandGradient,
          borderRadius: BorderRadius.circular(18),
          boxShadow: <BoxShadow>[
            BoxShadow(
              color: c.purple.withValues(alpha: 0.32),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: onPressed,
            child: Icon(icon, color: Colors.white, size: 28),
          ),
        ),
      ),
    );
  }
}

/// Monogram gradient badge for password categories.
class CategoryMonogramBadge extends StatelessWidget {
  const CategoryMonogramBadge({
    super.key,
    required this.title,
    required this.category,
    this.size = 44,
  });

  final String title;
  final PasswordCategory category;
  final double size;

  String get _initials {
    final trimmed = title.trim();
    if (trimmed.isEmpty) return 'P';
    final words = trimmed.split(RegExp(r'\s+'));
    if (words.length >= 2 && words[0].isNotEmpty && words[1].isNotEmpty) {
      return (words[0][0] + words[1][0]).toUpperCase();
    }
    return trimmed.substring(0, trimmed.length >= 2 ? 2 : 1).toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.aiColors;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        gradient: c.categoryGradient(category),
        borderRadius: BorderRadius.circular(size * 0.30),
      ),
      alignment: Alignment.center,
      child: Text(
        _initials,
        style: TextStyle(
          color: Colors.white,
          fontSize: size * 0.34,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.4,
        ),
      ),
    );
  }
}

/// Gradient icon badge for Vault media types (Documents, Photos, Videos).
class VaultTypeBadge extends StatelessWidget {
  const VaultTypeBadge({super.key, required this.type, this.size = 44});

  final VaultItemType type;
  final double size;

  IconData get _icon {
    switch (type) {
      case VaultItemType.document:
        return Icons.description_rounded;
      case VaultItemType.photo:
        return Icons.photo_rounded;
      case VaultItemType.video:
        return Icons.videocam_rounded;
      case VaultItemType.apk:
        return Icons.android_rounded;
      case VaultItemType.other:
        return Icons.insert_drive_file_rounded;
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.aiColors;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        gradient: c.vaultTypeGradient(type),
        borderRadius: BorderRadius.circular(size * 0.30),
      ),
      alignment: Alignment.center,
      child: Icon(_icon, color: Colors.white, size: size * 0.50),
    );
  }
}

/// Password strength meter using AI Mix gradient when strong.
class AiStrengthBar extends StatelessWidget {
  const AiStrengthBar({super.key, required this.result, required this.label});

  final PasswordStrengthResult result;
  final String label;

  @override
  Widget build(BuildContext context) {
    final c = context.aiColors;
    final Gradient fillGradient;
    final Color labelColor;
    switch (result.level) {
      case PasswordStrengthLevel.weak:
        fillGradient = LinearGradient(colors: <Color>[c.danger, c.pink]);
        labelColor = c.danger;
      case PasswordStrengthLevel.fair:
        fillGradient = LinearGradient(colors: <Color>[c.warning, c.pink]);
        labelColor = c.warning;
      case PasswordStrengthLevel.good:
        fillGradient = LinearGradient(colors: <Color>[c.blue, c.cyan]);
        labelColor = c.blue;
      case PasswordStrengthLevel.strong:
      case PasswordStrengthLevel.ultra:
        fillGradient = c.brandGradient;
        labelColor = c.success;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: Container(
            height: 7,
            width: double.infinity,
            color: c.surfaceElevated,
            child: FractionallySizedBox(
              alignment: Alignment.centerLeft,
              widthFactor: result.score.clamp(0.04, 1.0),
              child: Container(
                decoration: BoxDecoration(gradient: fillGradient),
              ),
            ),
          ),
        ),
        const SizedBox(height: 6),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: <Widget>[
            Text(
              label,
              style: TextStyle(
                color: labelColor,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
            Text(
              '${result.entropyBits.round()} bits',
              style: TextStyle(color: c.textSecondary, fontSize: 11.5),
            ),
          ],
        ),
      ],
    );
  }
}

/// Crisp status chip for Drive sync status badges.
class SyncStatusBadge extends StatelessWidget {
  const SyncStatusBadge({super.key, required this.status, required this.label});

  final SyncStatus status;
  final String label;

  @override
  Widget build(BuildContext context) {
    final c = context.aiColors;
    final Color color;
    final IconData icon;
    switch (status) {
      case SyncStatus.synced:
        color = c.success;
        icon = Icons.cloud_done_rounded;
      case SyncStatus.pendingUpload:
        color = c.warning;
        icon = Icons.cloud_upload_rounded;
      case SyncStatus.cloudOnly:
        color = c.blue;
        icon = Icons.cloud_outlined;
      case SyncStatus.localOnly:
        color = c.purple;
        icon = Icons.smartphone_rounded;
      case SyncStatus.error:
        color = c.danger;
        icon = Icons.error_outline_rounded;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(icon, size: 12, color: color),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              color: color,
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

/// Quick Sun/Moon theme toggle button for top app bars.
class ThemeToggleIconButton extends StatelessWidget {
  const ThemeToggleIconButton({
    super.key,
    required this.isDark,
    required this.tooltip,
    required this.onToggle,
  });

  final bool isDark;
  final String tooltip;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final c = context.aiColors;
    return IconButton(
      tooltip: tooltip,
      onPressed: onToggle,
      icon: Icon(
        isDark ? Icons.light_mode_rounded : Icons.dark_mode_rounded,
        color: isDark ? c.cyan : c.purple,
      ),
    );
  }
}

/// Filter / Folder pill chip with crisp AI-mix gradient border when selected.
class AiFilterChip extends StatelessWidget {
  const AiFilterChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.icon,
    this.accentColor,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;
  final Color? accentColor;

  @override
  Widget build(BuildContext context) {
    final c = context.aiColors;
    final content = Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: selected ? c.surfaceElevated : c.surface,
        borderRadius: BorderRadius.circular(20),
        border: selected ? null : Border.all(color: c.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (icon != null) ...<Widget>[
            Icon(
              icon,
              size: 14,
              color: selected ? (accentColor ?? c.cyan) : c.textSecondary,
            ),
            const SizedBox(width: 5),
          ],
          Text(
            label,
            style: TextStyle(
              color: selected ? c.textPrimary : c.textSecondary,
              fontSize: 12.5,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
        ],
      ),
    );

    if (!selected) {
      return GestureDetector(onTap: onTap, child: content);
    }

    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(1.3),
        decoration: BoxDecoration(
          gradient: c.brandGradient,
          borderRadius: BorderRadius.circular(22),
        ),
        child: content,
      ),
    );
  }
}
