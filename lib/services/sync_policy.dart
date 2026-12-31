import 'dart:async';

import '../models/vault_models.dart';

/// Pure, testable low-battery / low-data synchronization policy helpers.
class SyncPolicy {
  SyncPolicy._();

  static const Duration unlockSyncCooldown = Duration(minutes: 5);
  static const Duration editDebounceDelay = Duration(seconds: 4);

  /// Only sync after unlock if no successful sync occurred within [cooldown].
  static bool shouldRunUnlockSync({
    required DateTime? lastSyncedAt,
    required DateTime now,
    Duration cooldown = unlockSyncCooldown,
  }) {
    if (lastSyncedAt == null) return true;
    return now.difference(lastSyncedAt) >= cooldown;
  }

  /// Skips redundant encrypted uploads when local payload hash matches Drive.
  static bool hasPayloadChanged({
    required String newHash,
    required String? lastUploadedHash,
  }) {
    if (lastUploadedHash == null || lastUploadedHash.isEmpty) return true;
    return newHash != lastUploadedHash;
  }

  /// Evaluates whether a Vault media upload should proceed under current policy.
  static bool canUploadMedia({
    required VaultMediaItem item,
    required bool isAutoSync,
    required bool wifiOnlyEnabled,
    required bool onUnmeteredNetwork,
  }) {
    if (item.sizeBytes > VaultMediaItem.maxSingleFileBytes) return false;
    if (isAutoSync && !item.isAutoSyncEligible) return false;
    if (wifiOnlyEnabled &&
        !onUnmeteredNetwork &&
        item.type != VaultItemType.document) {
      return false;
    }
    if (wifiOnlyEnabled &&
        !onUnmeteredNetwork &&
        item.sizeBytes > VaultMediaItem.autoSyncDocumentMaxBytes) {
      return false;
    }
    return true;
  }
}

/// Debounces edits (default 4 seconds) and cleanly pauses on app background
/// so LockDX never fires background timers or wastes battery.
class SyncDebouncer {
  SyncDebouncer({this.delay = SyncPolicy.editDebounceDelay});

  final Duration delay;
  Timer? _timer;
  void Function()? _pendingAction;
  bool _isPaused = false;

  bool get hasPending => _pendingAction != null;
  bool get isPaused => _isPaused;

  void schedule(void Function() action) {
    _pendingAction = action;
    _timer?.cancel();
    _timer = null;
    if (_isPaused) return;
    _timer = Timer(delay, () {
      _timer = null;
      final run = _pendingAction;
      _pendingAction = null;
      run?.call();
    });
  }

  void pause() {
    _isPaused = true;
    _timer?.cancel();
    _timer = null;
  }

  void resume() {
    _isPaused = false;
    if (_pendingAction != null && _timer == null) {
      _timer = Timer(delay, () {
        _timer = null;
        final run = _pendingAction;
        _pendingAction = null;
        run?.call();
      });
    }
  }

  void cancel() {
    _timer?.cancel();
    _timer = null;
    _pendingAction = null;
  }
}
