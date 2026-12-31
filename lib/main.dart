import 'package:material_ui/material_ui.dart';

import 'controllers/vault_controller.dart';
import 'models/vault_models.dart';
import 'screens/home_shell.dart';
import 'screens/setup_screen.dart';
import 'screens/unlock_screen.dart';
import 'services/vault_storage_service.dart';
import 'theme/app_theme.dart';

/// Ultra-fast cold start: reads ONLY minimal boot flags before `runApp()`.
/// Zero network calls, zero Google Sign-In refreshes, zero PBKDF2 on main thread.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final storage = VaultStorageService();
  final bootFlags = await storage.loadBootFlags();
  final controller = VaultController(
    initialBootFlags: bootFlags,
    storageService: storage,
  );
  runApp(LockDXApp(controller: controller));
}

class LockDXApp extends StatefulWidget {
  const LockDXApp({super.key, required this.controller});

  final VaultController controller;

  @override
  State<LockDXApp> createState() => _LockDXAppState();
}

class _LockDXAppState extends State<LockDXApp> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      widget.controller.performPostFirstFrameInit();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive) {
      if (state == AppLifecycleState.paused) {
        widget.controller.onAppPaused();
      }
    } else if (state == AppLifecycleState.resumed) {
      widget.controller.onAppResumed();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  ThemeMode _resolveThemeMode(AppThemeModePref pref) {
    switch (pref) {
      case AppThemeModePref.dark:
        return ThemeMode.dark;
      case AppThemeModePref.light:
        return ThemeMode.light;
      case AppThemeModePref.system:
        return ThemeMode.system;
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.controller,
      builder: (context, _) {
        final ctrl = widget.controller;
        return MaterialApp(
          title: 'LockDX',
          debugShowCheckedModeBanner: false,
          theme: AppTheme.lightTheme,
          darkTheme: AppTheme.darkTheme,
          themeMode: _resolveThemeMode(ctrl.bootFlags.themeMode),
          home: switch (ctrl.gate) {
            AppAuthGate.needsSetup => SetupScreen(controller: ctrl),
            AppAuthGate.locked => UnlockScreen(controller: ctrl),
            AppAuthGate.unlocked => HomeShell(controller: ctrl),
          },
        );
      },
    );
  }
}
