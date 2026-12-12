import 'dart:io';

import 'package:flutter/material.dart';

import 'appearance_settings.dart';
import '../../core/database/app_repository.dart';
import 'notification_settings_tile.dart';
import 'account_security.dart';
import 'office_sync_tile.dart';
import '../../features/auth/account_session.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key, this.workspace});
  final ScopedAppRepository? workspace;

  Future<void> _update(
    BuildContext context, {
    Locale? locale,
    ThemeMode? mode,
  }) async {
    try {
      await AppearanceSettings.current.update(locale: locale, themeMode: mode);
    } on FileSystemException {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.bilingual(
              'تعذر حفظ الإعدادات. حاول مرة أخرى.',
              'Could not save settings. Please try again.',
            ),
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = AppearanceSettings.current;
    final session = AccountSession.of(context);
    return ListenableBuilder(
      listenable: settings,
      builder: (context, _) => Scaffold(
        appBar: AppBar(title: Text(context.bilingual('الإعدادات', 'Settings'))),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (session != null) AccountSecurity(session: session),
            if (session?.sync case final sync?) OfficeSyncTile(sync: sync),
            Card(
              child: Column(
                children: [
                  ListTile(
                    leading: const Icon(Icons.palette_outlined),
                    title: Text(context.bilingual('المظهر', 'Appearance')),
                    trailing: DropdownButton<ThemeMode>(
                      value: settings.themeMode,
                      onChanged: settings.saving
                          ? null
                          : (value) => _update(context, mode: value),
                      items: [
                        DropdownMenuItem(
                          value: ThemeMode.light,
                          child: Text(context.bilingual('فاتح', 'Light')),
                        ),
                        DropdownMenuItem(
                          value: ThemeMode.dark,
                          child: Text(context.bilingual('داكن', 'Dark')),
                        ),
                      ],
                    ),
                  ),
                  const Divider(),
                  ListTile(
                    leading: const Icon(Icons.language),
                    title: Text(
                      context.bilingual('لغة التطبيق', 'App language'),
                    ),
                    trailing: DropdownButton<Locale>(
                      value: settings.locale,
                      onChanged: settings.saving
                          ? null
                          : (value) => _update(context, locale: value),
                      items: const [
                        DropdownMenuItem(
                          value: Locale('ar'),
                          child: Text('العربية'),
                        ),
                        DropdownMenuItem(
                          value: Locale('en'),
                          child: Text('English'),
                        ),
                      ],
                    ),
                  ),
                  if (workspace != null) ...[
                    const Divider(),
                    NotificationSettingsTile(workspace: workspace!),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
