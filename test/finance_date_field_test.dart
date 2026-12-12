import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:seneb_law/core/money/money.dart';
import 'package:seneb_law/features/finance/domain/finance_models.dart';
import 'package:seneb_law/features/finance/presentation/finance_forms.dart';

void main() {
  testWidgets(
    'installments track the remaining amount in piastres while adding, editing and removing rows',
    (tester) async {
      final total = TextEditingController(text: '100');
      final schedule = ValueNotifier<List<InstallmentInput>>([]);
      addTearDown(total.dispose);
      addTearDown(schedule.dispose);
      final form = GlobalKey<FormState>();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Form(
              key: form,
              child: InstallmentEditor(total: total, schedule: schedule),
            ),
          ),
        ),
      );
      expect(form.currentState!.validate(), isFalse);
      Future<void> saveAmount(String value) async {
        await tester.pumpAndSettle();
        await tester.enterText(
          find.widgetWithText(TextFormField, 'مبلغ القسط'),
          value,
        );
        await tester.tap(find.text('حفظ'));
        await tester.pumpAndSettle();
      }

      await tester.tap(find.text('إضافة قسط'));
      await saveAmount('٣٣٫٥٠');
      expect(find.text('متبقي من إجمالي الاتفاق: 66.50 ج.م'), findsOneWidget);
      await tester.tap(find.text('إضافة قسط'));
      await saveAmount('66.50');
      expect(form.currentState!.validate(), isTrue);
      await tester.tap(find.text('القسط 1'));
      await saveAmount('30');
      expect(find.text('متبقي من إجمالي الاتفاق: 3.50 ج.م'), findsOneWidget);
      await tester.tap(find.byTooltip('حذف القسط').last);
      await tester.pump();
      expect(schedule.value.single.amountMinor, 3000);
      expect(form.currentState!.validate(), isFalse);
    },
  );

  test('whole pounds omit decimals and piastres retain both digits', () {
    expect(Money.parse('1500').toInputString(), '1500');
    expect(moneyText(-150000), '-1500 ج.م');
    expect(moneyText(0), '0 ج.م');
    expect(moneyText(12350), '123.50 ج.م');
    expect(moneyText(1), '0.01 ج.م');
  });

  testWidgets('finance form validates, selects and clears calendar dates', (
    tester,
  ) async {
    final date = TextEditingController();
    final due = TextEditingController(text: '1999-11-29');
    final schedule = TextEditingController(text: '2026-11-29 | 1 | قسط');
    addTearDown(date.dispose);
    addTearDown(due.dispose);
    addTearDown(schedule.dispose);
    const scheduleLabel = 'أقساط: YYYY-MM-DD | المبلغ | الاسم';
    var saves = 0;

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            return TextButton(
              onPressed: () => financeForm(
                context,
                title: 'حركة',
                fields: {
                  'تاريخ الحركة YYYY-MM-DD': date,
                  'تاريخ الاستحقاق الاختياري YYYY-MM-DD': due,
                  scheduleLabel: schedule,
                },
                validators: {
                  date: financeDateError,
                  due: (value) => financeDateError(value, optional: true),
                },
                multilineFields: const {scheduleLabel},
                save: () async {
                  saves++;
                },
              ),
              child: const Text('فتح'),
            );
          },
        ),
      ),
    );
    await tester.tap(find.text('فتح'));
    await tester.pumpAndSettle();
    expect(find.text('تاريخ الحركة'), findsOneWidget);
    expect(
      tester.widget<TextFormField>(find.byType(TextFormField)).controller,
      schedule,
    );
    await tester.tap(find.text('حفظ'));
    await tester.pumpAndSettle();
    expect(saves, 0);
    expect(find.text(financeDateError('')!), findsOneWidget);

    await tester.tap(find.text('29/11/1999'));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<DatePickerDialog>(find.byType(DatePickerDialog))
          .initialDate,
      DateTime(1999, 11, 29),
    );
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(due.text, '1999-11-29');
    await tester.tap(find.byTooltip('مسح التاريخ'));
    await tester.pumpAndSettle();
    expect(due.text, isEmpty);

    await tester.tap(find.text('اضغط لاختيار التاريخ').first);
    await tester.pumpAndSettle();
    final initial = tester
        .widget<DatePickerDialog>(find.byType(DatePickerDialog))
        .initialDate!;
    await tester.tap(find.text('15'));
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    final selected = financeDate(DateTime(initial.year, initial.month, 15));
    expect(date.text, selected);
    expect(find.text(selected.split('-').reversed.join('/')), findsOneWidget);
    expect(find.text(financeDateError('')!), findsNothing);
    await tester.tap(find.text('حفظ'));
    await tester.pumpAndSettle();
    expect(saves, 1);
    expect(find.byType(AlertDialog), findsNothing);
  });
}
