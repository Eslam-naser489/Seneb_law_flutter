import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:seneb_law/features/subscription/subscription_plans.dart';
import 'package:seneb_law/features/subscription/subscription_controller.dart';
import 'package:seneb_law/features/subscription/subscription_service.dart';
import 'package:seneb_law/features/subscription/subscription_ui.dart';

void main() {
  testWidgets('subscription page keeps login and activation above the plans', (
    tester,
  ) async {
    final service = SubscriptionService(
      directory: Directory.current,
      enabled: true,
    );
    final controller = SubscriptionController(
      service: service,
      staffId: 'test',
    );
    addTearDown(service.close);
    addTearDown(controller.dispose);
    Widget screen() =>
        MaterialApp(home: SubscriptionScreen(controller: controller));
    await tester.pumpWidget(screen());
    expect(find.text('إرسال كود الدخول'), findsOneWidget);
    controller.email = 'test@example.com';
    await tester.pumpWidget(screen());
    await tester.enterText(find.byType(TextField), '12345678');
    await tester.tap(find.widgetWithText(FilledButton, 'تفعيل الاشتراك'));
    await tester.pumpAndSettle();
    expect(find.textContaining('ده كود تأكيد البريد'), findsOneWidget);
    expect(find.byType(SubscriptionPlans), findsOneWidget);
  });

  testWidgets(
    'each package shows its own amount and recipient for both payment options',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(child: SubscriptionPlans()),
          ),
        ),
      );
      for (final amount in [300, 1500, 3000]) {
        final card = find.ancestor(
          of: find.text('$amount ج.م'),
          matching: find.byType(Card),
        );
        expect(card, findsOneWidget);
        for (final method in ['إنستا باي', 'فودافون كاش']) {
          final button = find.descendant(of: card, matching: find.text(method));
          await tester.ensureVisible(button);
          await tester.tap(button);
          await tester.pumpAndSettle();
          expect(find.text('المبلغ المطلوب: $amount جنيه'), findsOneWidget);
          expect(
            find.text(
              method == 'إنستا باي'
                  ? 'eslam_nasser123@instapay'
                  : '01003445139',
            ),
            findsOneWidget,
          );
          await tester.tap(find.text('إغلاق'));
          await tester.pumpAndSettle();
        }
      }
    },
  );
}
