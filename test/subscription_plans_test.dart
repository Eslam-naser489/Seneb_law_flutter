import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:seneb_law/features/subscription/subscription_plans.dart';
import 'package:seneb_law/features/subscription/subscription_controller.dart';
import 'package:seneb_law/features/subscription/subscription_service.dart';
import 'package:seneb_law/features/subscription/subscription_ui.dart';

class _TestController extends SubscriptionController {
  _TestController(SubscriptionService service)
    : super(service: service, staffId: 'test');

  void confirmEmail() {
    email = 'test@example.com';
    notifyListeners();
  }
}

void main() {
  testWidgets('subscription page keeps login and activation above the plans', (
    tester,
  ) async {
    final service = SubscriptionService(
      directory: Directory.current,
      enabled: true,
    );
    final controller = _TestController(service);
    addTearDown(service.close);
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: SubscriptionBanner(
              controller: controller,
              onOpen: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => SubscriptionScreen(controller: controller),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.textContaining('الباقات والاشتراكات'));
    await tester.pumpAndSettle();
    expect(find.text('إرسال كود الدخول'), findsOneWidget);
    final field = find.widgetWithText(TextField, 'كود تفعيل الاشتراك');
    final activate = find.widgetWithText(FilledButton, 'تفعيل الاشتراك');
    expect(find.text('الباقات والاشتراكات'), findsOneWidget);
    expect(field.hitTestable(), findsOneWidget);
    expect(tester.widget<FilledButton>(activate).onPressed, isNull);
    await tester.enterText(field, '12345678');
    controller.confirmEmail();
    await tester.pump();
    expect(tester.widget<TextField>(field).controller!.text, '12345678');
    await tester.tap(activate);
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
