import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:seneb_law/app/theme/app_theme.dart';
import 'package:seneb_law/features/backup/presentation/vault_unlock.dart';
import 'package:seneb_law/main.dart' show StartupSplashApp;

void main() {
  for (final setup in [false, true]) {
    testWidgets('vault validation, failed unlock and retry (setup=$setup)', (
      tester,
    ) async {
      final pending = Completer<void>();
      var attempts = 0;
      await tester.pumpWidget(const StartupSplashApp());
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpWidget(
        MaterialApp(
          key: const ValueKey('startup-vault'),
          theme: AppTheme.lightTheme,
          locale: const Locale('ar'),
          supportedLocales: const [Locale('ar')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: VaultUnlock(
            setup: setup,
            restore: setup ? (_, _) async {} : null,
            unlock: (_) async {
              attempts++;
              if (attempts == 1) await pending.future;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(
        find.text(setup ? 'تأمين بيانات المكتب' : 'فتح قاعدة المكتب'),
        findsOneWidget,
      );
      expect(attempts, 0);
      final submit = find.widgetWithText(FilledButton, 'متابعة');
      await tester.tap(submit);
      await tester.pumpAndSettle();
      expect(attempts, 0);
      for (final field in find.byType(TextFormField).evaluate().toList()) {
        await tester.enterText(
          find.byWidget(field.widget),
          'sample phrase 12345',
        );
      }
      await tester.tap(submit);
      await tester.pumpAndSettle();
      expect(find.text('جارٍ الفتح…'), findsOneWidget);
      pending.completeError(const FormatException('خطأ تجريبي'));
      await tester.pumpAndSettle();
      expect(find.text('خطأ تجريبي'), findsOneWidget);
      await tester.tap(submit);
      await tester.pumpAndSettle();
      expect(attempts, 2);
      expect(tester.takeException(), isNull);
    });
  }
}
