part of 'finance_forms.dart';

class _FinanceDateField extends StatelessWidget {
  const _FinanceDateField({
    required this.label,
    required this.optional,
    required this.controller,
    required this.validator,
  });

  final String label;
  final bool optional;
  final TextEditingController controller;
  final FormFieldValidator<String>? validator;

  @override
  Widget build(BuildContext context) => FormField<String>(
    initialValue: controller.text,
    validator: validator ?? (v) => InputRules.requiredText(v, limit: 2000),
    builder: (field) {
      final value = field.value ?? '';
      final date = DateTime.tryParse(PinHasher.normalize(value.trim()));
      final display = date != null && financeDateError(value) == null
          ? financeDate(date).split('-').reversed.join('/')
          : value;

      void update(String value) {
        controller.text = value;
        field.didChange(value);
      }

      Future<void> pick() async {
        final initial = date ?? DateTime.now();
        final first = DateTime(2000);
        final last = DateTime(2100, 12, 31);
        final picked = await showDatePicker(
          context: context,
          initialDate: initial,
          firstDate: initial.isBefore(first) ? initial : first,
          lastDate: initial.isAfter(last) ? initial : last,
        );
        if (picked != null && field.mounted) update(financeDate(picked));
      }

      return InkWell(
        onTap: pick,
        child: InputDecorator(
          decoration: InputDecoration(
            labelText: label,
            errorText: field.errorText,
            suffixIcon: optional && value.isNotEmpty
                ? IconButton(
                    tooltip: context.bilingual('مسح التاريخ', 'Clear date'),
                    icon: const Icon(Icons.clear),
                    onPressed: () => update(''),
                  )
                : const Icon(Icons.calendar_today),
          ),
          child: Text(
            display.isEmpty
                ? context.bilingual(
                    'اضغط لاختيار التاريخ',
                    'Tap to choose a date',
                  )
                : display,
          ),
        ),
      );
    },
  );
}
