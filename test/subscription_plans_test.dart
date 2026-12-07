import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:seneb_law/features/subscription/subscription_plans.dart';

void main() {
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
