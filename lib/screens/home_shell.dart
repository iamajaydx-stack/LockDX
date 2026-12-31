import 'package:material_ui/material_ui.dart';

import '../controllers/vault_controller.dart';
import '../theme/app_theme.dart';
import '../widgets/ai_mix_widgets.dart';
import '../widgets/google_account_widgets.dart';
import 'passwords_tab.dart';
import 'settings_tab.dart';
import 'vault_tab.dart';

class HomeShell extends StatefulWidget {
  const HomeShell({super.key, required this.controller});

  final VaultController controller;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _tabIndex = 0;

  @override
  Widget build(BuildContext context) {
    final c = context.aiColors;
    final ctrl = widget.controller;
    final s = ctrl.strings;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      appBar: AppBar(
        title: const Row(
          children: <Widget>[
            DxBrandEmblem(size: 30),
            SizedBox(width: 10),
            AiGradientText(
              'LockDX',
              style: TextStyle(
                fontSize: 21,
                fontWeight: FontWeight.w900,
                letterSpacing: -0.5,
              ),
            ),
          ],
        ),
        actions: <Widget>[
          ThemeToggleIconButton(
            isDark: isDark,
            tooltip: s.switchThemeTooltip,
            onToggle: () =>
                ctrl.toggleLightDarkTheme(Theme.of(context).brightness),
          ),
          GoogleAccountAvatarButton(controller: ctrl),
          const SizedBox(width: 4),
        ],
      ),
      body: IndexedStack(
        index: _tabIndex,
        children: <Widget>[
          PasswordsTab(controller: ctrl),
          VaultTab(controller: ctrl),
          SettingsTab(controller: ctrl),
        ],
      ),
      bottomNavigationBar: DecoratedBox(
        decoration: BoxDecoration(
          color: c.surface,
          border: Border(top: BorderSide(color: c.border, width: 1)),
        ),
        child: NavigationBar(
          height: 66,
          backgroundColor: c.surface,
          elevation: 0,
          indicatorColor: c.purple.withValues(alpha: isDark ? 0.24 : 0.14),
          selectedIndex: _tabIndex,
          onDestinationSelected: (idx) => setState(() => _tabIndex = idx),
          destinations: <NavigationDestination>[
            NavigationDestination(
              icon: const Icon(Icons.password_outlined),
              selectedIcon: Icon(Icons.password_rounded, color: c.cyan),
              label: s.tabPasswords,
            ),
            NavigationDestination(
              icon: const Icon(Icons.folder_outlined),
              selectedIcon: Icon(Icons.folder_rounded, color: c.cyan),
              label: s.tabVault,
            ),
            NavigationDestination(
              icon: const Icon(Icons.settings_outlined),
              selectedIcon: Icon(Icons.settings_rounded, color: c.cyan),
              label: s.tabSettings,
            ),
          ],
        ),
      ),
    );
  }
}
