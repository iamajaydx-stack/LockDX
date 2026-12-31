import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../controllers/vault_controller.dart';
import '../models/vault_models.dart';
import '../theme/app_theme.dart';
import 'ai_mix_widgets.dart';

/// Shows a sleek, copyable error dialog for Google Sign-In / Drive errors.
Future<void> showDriveErrorDialog(
  BuildContext context,
  VaultController controller,
  String errorMessage,
) async {
  final s = controller.strings;
  await showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(s.driveErrorTitle),
      content: SelectableText(
        errorMessage,
        style: const TextStyle(fontSize: 12.5, height: 1.4),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () async {
            await controller.copySensitive(errorMessage, sensitive: false);
            if (ctx.mounted) Navigator.of(ctx).pop();
          },
          child: Text(s.copy),
        ),
        FilledButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: Text(s.ok),
        ),
      ],
    ),
  );
}

/// Opens the Gmail-style Google Account bottom sheet.
Future<void> showGoogleAccountSheet(
  BuildContext context,
  VaultController controller,
) async {
  if (controller.isDriveConnected) {
    controller.refreshAccountQuota();
  }
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => AnimatedBuilder(
      animation: controller,
      builder: (ctx, _) => GoogleAccountSheet(controller: controller),
    ),
  );
}

/// Top-right circular Google Account button (minimum 44dp tap target).
class GoogleAccountAvatarButton extends StatelessWidget {
  const GoogleAccountAvatarButton({super.key, required this.controller});

  final VaultController controller;

  @override
  Widget build(BuildContext context) {
    final s = controller.strings;
    final connected = controller.isDriveConnected;
    final label = connected
        ? (controller.googleEmail ?? s.googleAccount)
        : s.signInWithGoogle;

    return Tooltip(
      message: label,
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: () async {
          if (connected) {
            await showGoogleAccountSheet(context, controller);
          } else {
            final err = await controller.connectGoogleDrive();
            if (err != null && context.mounted) {
              await showDriveErrorDialog(context, controller, err);
            }
          }
        },
        child: SizedBox(
          width: 44,
          height: 44,
          child: Center(
            child: connected
                ? _SignedInAvatarCircle(
                    photoUrl: controller.googlePhotoUrl,
                    displayName: controller.googleDisplayName,
                    email: controller.googleEmail,
                    size: 34,
                  )
                : const _SignedOutGoogleBadge(size: 34),
          ),
        ),
      ),
    );
  }
}

class _SignedOutGoogleBadge extends StatelessWidget {
  const _SignedOutGoogleBadge({required this.size});
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = context.aiColors;
    return Container(
      width: size,
      height: size,
      padding: const EdgeInsets.all(1.6),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: c.brandGradient,
      ),
      child: Container(
        decoration: BoxDecoration(color: c.surface, shape: BoxShape.circle),
        alignment: Alignment.center,
        child: const _GoogleGMark(size: 17),
      ),
    );
  }
}

class _GoogleGMark extends StatelessWidget {
  const _GoogleGMark({required this.size});
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = context.aiColors;
    return ShaderMask(
      blendMode: BlendMode.srcIn,
      shaderCallback: (bounds) => LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: <Color>[
          const Color(0xFF4285F4),
          const Color(0xFFEA4335),
          const Color(0xFFFBBC05),
          c.cyan,
        ],
      ).createShader(bounds),
      child: Text(
        'G',
        style: TextStyle(
          fontSize: size,
          fontWeight: FontWeight.w900,
          height: 1.0,
        ),
      ),
    );
  }
}

class _SignedInAvatarCircle extends StatelessWidget {
  const _SignedInAvatarCircle({
    required this.photoUrl,
    required this.displayName,
    required this.email,
    required this.size,
  });

  final String? photoUrl;
  final String? displayName;
  final String? email;
  final double size;

  String get _initial {
    final source = (displayName?.trim().isNotEmpty == true)
        ? displayName!.trim()
        : (email?.trim().isNotEmpty == true ? email!.trim() : 'G');
    return source[0].toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.aiColors;
    final url = photoUrl;
    final fallback = Container(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: c.buttonGradient,
      ),
      alignment: Alignment.center,
      child: Text(
        _initial,
        style: TextStyle(
          color: Colors.white,
          fontSize: size * 0.44,
          fontWeight: FontWeight.w800,
        ),
      ),
    );

    return Container(
      width: size,
      height: size,
      padding: const EdgeInsets.all(1.8),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: c.brandGradient,
      ),
      child: ClipOval(
        child: (url != null && url.isNotEmpty)
            ? Image.network(
                url,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => fallback,
              )
            : fallback,
      ),
    );
  }
}

/// Gmail-style Google Account bottom sheet with Drive storage quota bar,
/// last sync info, Sync Now, Switch Account, and Sign Out.
class GoogleAccountSheet extends StatelessWidget {
  const GoogleAccountSheet({super.key, required this.controller});

  final VaultController controller;

  String _formatLastSync(DateTime? dt) {
    final s = controller.strings;
    if (dt == null) return s.neverSynced;
    final local = dt.toLocal();
    return '${s.lastSyncedLabel}: ${DateFormat('MMM d, h:mm a').format(local)}';
  }

  @override
  Widget build(BuildContext context) {
    final c = context.aiColors;
    final s = controller.strings;
    final connected = controller.isDriveConnected;
    final quota = controller.driveQuota;
    final error = controller.lastDriveError;

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Center(
              child: Container(
                width: 38,
                height: 4,
                margin: const EdgeInsets.only(bottom: 14),
                decoration: BoxDecoration(
                  color: c.border,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ),
            if (!connected) ...<Widget>[
              Center(child: const _SignedOutGoogleBadge(size: 56)),
              const SizedBox(height: 12),
              Text(
                s.notConnected,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: c.textPrimary,
                  fontWeight: FontWeight.w700,
                  fontSize: 16,
                ),
              ),
              const SizedBox(height: 14),
              AiGradientButton(
                label: s.signInWithGoogle,
                icon: Icons.login_rounded,
                isLoading: controller.isBusy,
                onPressed: () async {
                  final err = await controller.connectGoogleDrive();
                  if (err != null && context.mounted) {
                    await showDriveErrorDialog(context, controller, err);
                  }
                },
              ),
            ] else ...<Widget>[
              AiGradientBorderCard(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        _SignedInAvatarCircle(
                          photoUrl: controller.googlePhotoUrl,
                          displayName: controller.googleDisplayName,
                          email: controller.googleEmail,
                          size: 54,
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text(
                                controller.googleDisplayName?.isNotEmpty == true
                                    ? controller.googleDisplayName!
                                    : s.googleAccount,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: c.textPrimary,
                                  fontSize: 16,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                controller.googleEmail ?? '',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: c.textSecondary,
                                  fontSize: 12.5,
                                ),
                              ),
                              const SizedBox(height: 6),
                              SyncStatusBadge(
                                status: error != null
                                    ? SyncStatus.error
                                    : (controller.isSyncing
                                          ? SyncStatus.pendingUpload
                                          : SyncStatus.synced),
                                label: error != null
                                    ? s.syncError
                                    : (controller.isSyncing
                                          ? s.syncing
                                          : s.synced),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    const Divider(),
                    const SizedBox(height: 12),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: <Widget>[
                        Text(
                          s.driveStorage,
                          style: TextStyle(
                            color: c.textSecondary,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          quota?.formattedSummary ?? '—',
                          style: TextStyle(
                            color: c.textPrimary,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: Container(
                        height: 8,
                        width: double.infinity,
                        color: c.surfaceElevated,
                        child: FractionallySizedBox(
                          alignment: Alignment.centerLeft,
                          widthFactor: (quota?.fraction ?? 0.0).clamp(
                            0.02,
                            1.0,
                          ),
                          child: Container(
                            decoration: BoxDecoration(
                              gradient: c.brandGradient,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      _formatLastSync(controller.bootFlags.lastSyncedAt),
                      style: TextStyle(color: c.textSecondary, fontSize: 11.5),
                    ),
                  ],
                ),
              ),
              if (error != null) ...<Widget>[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: c.danger.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: c.danger.withValues(alpha: 0.4)),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Icon(
                        Icons.error_outline_rounded,
                        color: c.danger,
                        size: 18,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          error,
                          maxLines: 4,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: c.danger, fontSize: 12),
                        ),
                      ),
                      TextButton(
                        onPressed: () => controller.syncNow(force: true),
                        child: Text(s.retry),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 14),
              AiGradientButton(
                label: controller.isSyncing ? s.syncing : s.syncNow,
                icon: Icons.sync_rounded,
                isLoading: controller.isSyncing,
                onPressed: controller.isSyncing
                    ? null
                    : () async {
                        final res = await controller.syncNow(force: true);
                        if (!context.mounted) return;
                        if (!res.success && !res.skipped) {
                          await showDriveErrorDialog(
                            context,
                            controller,
                            res.message,
                          );
                        } else {
                          ScaffoldMessenger.of(
                            context,
                          ).showSnackBar(SnackBar(content: Text(res.message)));
                        }
                      },
              ),
              const SizedBox(height: 10),
              Row(
                children: <Widget>[
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: c.textPrimary,
                        side: BorderSide(color: c.border),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                      onPressed: controller.isBusy
                          ? null
                          : () async {
                              final err = await controller
                                  .switchGoogleAccount();
                              if (err != null && context.mounted) {
                                await showDriveErrorDialog(
                                  context,
                                  controller,
                                  err,
                                );
                              }
                            },
                      icon: const Icon(Icons.switch_account_outlined, size: 18),
                      label: Text(s.switchAccount),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: c.danger,
                        side: BorderSide(
                          color: c.danger.withValues(alpha: 0.45),
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                      onPressed: () async {
                        await controller.signOutGoogleDrive();
                        if (context.mounted) Navigator.of(context).pop();
                      },
                      icon: const Icon(Icons.logout_rounded, size: 18),
                      label: Text(s.signOut),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
