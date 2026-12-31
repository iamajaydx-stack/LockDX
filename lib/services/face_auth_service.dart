import 'package:flutter/services.dart';
import 'package:local_auth/local_auth.dart';
import 'package:local_auth_android/local_auth_android.dart';

import 'security_service.dart';

enum FaceAuthStatus {
  success,
  canceled,
  unavailable,
  notEnrolled,
  lockedOut,
  osRestricted,
  failed,
}

class FaceAuthResult {
  const FaceAuthResult({required this.status, this.detail});

  final FaceAuthStatus status;
  final String? detail;

  bool get isSuccess => status == FaceAuthStatus.success;
}

/// Strictly Face Lock authentication service (zero fingerprint UI or prompts).
/// Uses `local_auth` v3.x combined with Kotlin `BiometricManager` + `FEATURE_FACE`
/// checks for honest, reliable fallback when Android/HyperOS restricts 2D Face Unlock.
class FaceAuthService {
  FaceAuthService({
    required this._securityService,
    LocalAuthentication? localAuth,
  }) : _localAuth = localAuth ?? LocalAuthentication();

  final SecurityService _securityService;
  final LocalAuthentication _localAuth;

  Future<FaceAuthCapabilities> inspectCapabilities() async {
    return _securityService.getFaceAuthCapabilities();
  }

  Future<FaceAuthResult> authenticateFace({
    required String localizedReason,
    required String promptHint,
    required String cancelLabel,
  }) async {
    final caps = await _securityService.getFaceAuthCapabilities();

    // If the device only exposes fingerprint hardware (no face feature) and the
    // user asked strictly for Face Lock, report honestly rather than showing a
    // broken fingerprint prompt.
    if (caps.hasFingerprintFeature &&
        !caps.hasFaceFeature &&
        !caps.hasIrisFeature) {
      return const FaceAuthResult(status: FaceAuthStatus.osRestricted);
    }

    try {
      final supported = await _localAuth.isDeviceSupported();
      final canCheck = await _localAuth.canCheckBiometrics;
      if (!supported && !canCheck && !caps.canAuthenticateWeak) {
        return const FaceAuthResult(status: FaceAuthStatus.unavailable);
      }

      final available = await _localAuth.getAvailableBiometrics();
      final hasFaceBiometric =
          available.contains(BiometricType.face) ||
          available.contains(BiometricType.iris) ||
          (available.contains(BiometricType.weak) && caps.hasFaceFeature);

      if (!hasFaceBiometric && !caps.hasFaceFeature) {
        if (caps.weakStatus == 'none_enrolled') {
          return const FaceAuthResult(status: FaceAuthStatus.notEnrolled);
        }
        return const FaceAuthResult(status: FaceAuthStatus.osRestricted);
      }

      final ok = await _localAuth.authenticate(
        localizedReason: localizedReason,
        authMessages: <AuthMessages>[
          AndroidAuthMessages(
            signInTitle: 'Face Lock',
            signInHint: promptHint,
            cancelButton: cancelLabel,
          ),
        ],
        biometricOnly: true,
        sensitiveTransaction: false,
        persistAcrossBackgrounding: true,
      );

      return FaceAuthResult(
        status: ok ? FaceAuthStatus.success : FaceAuthStatus.failed,
      );
    } on LocalAuthException catch (e) {
      switch (e.code) {
        case LocalAuthExceptionCode.userCanceled:
        case LocalAuthExceptionCode.systemCanceled:
        case LocalAuthExceptionCode.userRequestedFallback:
        case LocalAuthExceptionCode.timeout:
          return FaceAuthResult(
            status: FaceAuthStatus.canceled,
            detail: e.description,
          );
        case LocalAuthExceptionCode.noBiometricsEnrolled:
        case LocalAuthExceptionCode.noCredentialsSet:
          return FaceAuthResult(
            status: FaceAuthStatus.notEnrolled,
            detail: e.description,
          );
        case LocalAuthExceptionCode.noBiometricHardware:
        case LocalAuthExceptionCode.biometricHardwareTemporarilyUnavailable:
          return FaceAuthResult(
            status: FaceAuthStatus.unavailable,
            detail: e.description,
          );
        case LocalAuthExceptionCode.temporaryLockout:
        case LocalAuthExceptionCode.biometricLockout:
          return FaceAuthResult(
            status: FaceAuthStatus.lockedOut,
            detail: e.description,
          );
        case LocalAuthExceptionCode.uiUnavailable:
        case LocalAuthExceptionCode.authInProgress:
        case LocalAuthExceptionCode.deviceError:
        default:
          return FaceAuthResult(
            status: FaceAuthStatus.failed,
            detail: e.description,
          );
      }
    } on PlatformException catch (e) {
      return FaceAuthResult(status: FaceAuthStatus.failed, detail: e.message);
    } catch (e) {
      return FaceAuthResult(
        status: FaceAuthStatus.failed,
        detail: e.toString(),
      );
    }
  }
}
