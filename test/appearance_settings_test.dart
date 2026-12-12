import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:seneb_law/app/settings/appearance_settings.dart';
import 'package:seneb_law/app/settings/settings_screen.dart';
import 'package:seneb_law/app/theme/app_theme.dart';

void main() {
  testWidgets('appearance and language update live and survive reload', (
    tester,
  ) async {
    final directory = Directory.systemTemp.createTempSync('seneb-appearance-');
    final file = File('${directory.path}/settings.json');
    final settings = AppearanceSettings(file: file);
    final previous = AppearanceSettings.current;
    AppearanceSettings.current = settings;
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
      AppearanceSettings.current = previous;
      settings.dispose();
      directory.deleteSync(recursive: true);
    });

    Future<void> openApp(AppearanceSettings settings) async {
      AppearanceSettings.current = settings;
      await tester.pumpWidget(
        ListenableBuilder(
          listenable: settings,
          builder: (_, _) => MaterialApp(
            locale: settings.locale,
            supportedLocales: AppearanceSettings.locales,
            localizationsDelegates: AppearanceSettings.delegates,
            theme: AppTheme.lightTheme,
            darkTheme: AppTheme.darkTheme,
            themeMode: settings.themeMode,
            home: const SettingsScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    await openApp(settings);
    expect(
      Directionality.of(tester.element(find.byType(ListView))),
      TextDirection.rtl,
    );

    await tester.runAsync(() => settings.update(locale: const Locale('en')));
    await tester.pumpAndSettle();
    expect(find.text('Settings'), findsOneWidget);
    expect(
      Directionality.of(tester.element(find.byType(ListView))),
      TextDirection.ltr,
    );

    await tester.runAsync(() => settings.update(themeMode: ThemeMode.dark));
    await tester.pumpAndSettle();
    expect(
      Theme.of(tester.element(find.byType(ListView))).brightness,
      Brightness.dark,
    );

    await tester.pumpWidget(const SizedBox());
    final reloaded = AppearanceSettings(file: file);
    await tester.runAsync(reloaded.load);
    expect(reloaded.locale, const Locale('en'));
    expect(reloaded.themeMode, ThemeMode.dark);
    await openApp(reloaded);
    expect(find.text('Settings'), findsOneWidget);
    expect(
      Theme.of(tester.element(find.byType(ListView))).brightness,
      Brightness.dark,
    );

    await tester.runAsync(
      () => reloaded.update(
        locale: const Locale('ar'),
        themeMode: ThemeMode.light,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('الإعدادات'), findsOneWidget);
    expect(
      Directionality.of(tester.element(find.byType(ListView))),
      TextDirection.rtl,
    );
    expect(
      Theme.of(tester.element(find.byType(ListView))).brightness,
      Brightness.light,
    );

    await tester.pumpWidget(const SizedBox());
    reloaded.dispose();
    final restored = AppearanceSettings(file: file);
    await tester.runAsync(restored.load);
    expect(restored.locale, const Locale('ar'));
    expect(restored.themeMode, ThemeMode.light);
    restored.dispose();
  });
}
