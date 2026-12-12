part of 'finance_forms.dart';

class InstallmentEditor extends StatelessWidget {
  const InstallmentEditor({
    super.key,
    required this.total,
    required this.schedule,
  });

  final TextEditingController total;
  final ValueNotifier<List<InstallmentInput>> schedule;

  BigInt? _remaining(List<InstallmentInput> items) {
    if (InputRules.amount(total.text) != null) return null;
    return items.fold<BigInt>(
      BigInt.from(Money.parse(total.text).amountMinor),
      (left, item) => left - BigInt.from(item.amountMinor),
    );
  }

  Future<void> _edit(
    FormFieldState<List<InstallmentInput>> field,
    int? index,
  ) async {
    final items = field.value!;
    final item = index == null ? null : items[index];
    final date = TextEditingController(
      text: financeDate(item?.dueAt ?? DateTime.now()),
    );
    final label = TextEditingController(
      text: item?.label ?? 'القسط ${items.length + 1}',
    );
    final left = _remaining(items);
    final proposed =
        item?.amountMinor ??
        (left != null && left > BigInt.zero ? left.toInt() : null);
    final amount = TextEditingController(
      text: proposed == null ? '' : Money.fromMinor(proposed).toInputString(),
    );
    try {
      final saved = await financeForm(
        field.context,
        title: item == null
            ? field.context.bilingual('إضافة قسط', 'Add installment')
            : field.context.bilingual('تعديل القسط', 'Edit installment'),
        fields: {
          'تاريخ الاستحقاق YYYY-MM-DD': date,
          'مبلغ القسط': amount,
          'اسم القسط': label,
        },
        validators: {
          date: financeDateError,
          amount: (v) => InputRules.amount(v),
        },
        save: () async {},
      );
      if (!saved || !field.mounted) return;
      final result = InstallmentInput(
        label.text.trim(),
        Money.parse(amount.text).amountMinor,
        parseFinanceDate(date.text),
      );
      final next = [...items];
      if (index == null) {
        next.add(result);
      } else {
        next[index] = result;
      }
      schedule.value = next;
      field.didChange(next);
    } finally {
      date.dispose();
      amount.dispose();
      label.dispose();
    }
  }

  @override
  Widget build(
    BuildContext context,
  ) => ValueListenableBuilder<TextEditingValue>(
    valueListenable: total,
    builder: (_, _, _) => FormField<List<InstallmentInput>>(
      initialValue: schedule.value,
      validator: (items) {
        if (items == null || items.isEmpty) {
          return context.bilingual(
            'أدخل قسطًا واحدًا على الأقل.',
            'Enter at least one installment.',
          );
        }
        final left = _remaining(items);
        return left == null || left == BigInt.zero
            ? null
            : context.bilingual(
                'مجموع الأقساط يجب أن يساوي إجمالي الأتعاب.',
                'The installments must add up to the total fee.',
              );
      },
      builder: (field) {
        final items = field.value!;
        final left = _remaining(items);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (index, item) in items.indexed)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(item.label),
                subtitle: Text(
                  '${moneyText(item.amountMinor)} · ${financeDate(item.dueAt).split('-').reversed.join('/')}',
                ),
                onTap: () => _edit(field, index),
                trailing: IconButton(
                  tooltip: context.bilingual('حذف القسط', 'Remove installment'),
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () {
                    final next = [...items]..removeAt(index);
                    schedule.value = next;
                    field.didChange(next);
                  },
                ),
              ),
            OutlinedButton.icon(
              onPressed: () => _edit(field, null),
              icon: const Icon(Icons.add),
              label: Text(context.bilingual('إضافة قسط', 'Add installment')),
            ),
            if (left != null)
              Text(
                left.isNegative
                    ? context.bilingual(
                        'الأقساط تتجاوز إجمالي الاتفاق.',
                        'The installments exceed the agreement total.',
                      )
                    : context.bilingual(
                        'متبقي من إجمالي الاتفاق: ${moneyText(left.toInt())}',
                        'Remaining agreement amount: ${moneyText(left.toInt())}',
                      ),
              ),
            if (field.errorText != null)
              Text(
                field.errorText!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
          ],
        );
      },
    ),
  );
}
