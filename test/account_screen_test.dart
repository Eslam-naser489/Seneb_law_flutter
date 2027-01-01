import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:seneb_law/app/settings/appearance_settings.dart';
import 'package:seneb_law/features/auth/account_auth.dart';
import 'package:seneb_law/features/auth/account_screen.dart';
import 'package:seneb_law/features/subscription/subscription_service.dart';

void main() {
  testWidgets(
    'registration sends OTP and a rejected code cannot open an office',
    (tester) async {
      tester.view.physicalSize = const Size(360, 740);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final calls = <String>[];
      final auth = AccountAuth(
        configured: true,
        api: (path, body, {bearer}) async {
          calls.add(path);
          if (path == 'auth/v1/otp') {
            expect(body['create_user'], isTrue);
            return {};
          }
          expect(body['token'], '12345678');
          throw AuthRejected(403, 'expired');
        },
      );
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('ar'),
          supportedLocales: AppearanceSettings.locales,
          localizationsDelegates: AppearanceSettings.delegates,
          home: AccountScreen(
            root: Directory.systemTemp,
            restoreSession: false,
            auth: auth,
            onOpen: (_, _, _) => fail('Invalid code accepted'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('فتح قاعدة المكتب'), findsNothing);
      expect(find.text('المتابعة باستخدام Google'), findsOneWidget);
      await tester.tap(find.text('إنشاء حساب'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, 'alice@example.org');
      await tester.tap(find.text('إرسال كود التأكيد'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('otp')), '١٢٣٤٥٦٧٨');
      await tester.tap(find.text('إنشاء حساب'));
      await tester.pumpAndSettle();
      expect(calls, ['auth/v1/otp', 'auth/v1/verify']);
      expect(find.textContaining('تعذر التحقق'), findsOneWidget);
    },
  );
}
