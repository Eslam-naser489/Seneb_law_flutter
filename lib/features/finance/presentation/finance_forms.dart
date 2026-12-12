import 'package:seneb_law/app/settings/appearance_settings.dart';
import '../../../core/validation/input_rules.dart';
import '../../../core/security/pin_hasher.dart';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';
import '../../../core/database/app_repository.dart';
import '../../../core/database/database.dart';
import '../../../core/money/money.dart';
import '../../shared/presentation/async_save_dialog.dart';
import '../../shared/presentation/workspace_load.dart';
import '../domain/finance_models.dart';

part 'finance_date_field.dart';
part 'installment_editor.dart';

String financeDate(DateTime value) =>
    '${value.year}-${value.month.toString().padLeft(2, '0')}-${value.day.toString().padLeft(2, '0')}';
DateTime parseFinanceDate(String text) {
  text = PinHasher.normalize(text.trim());
  final date = DateTime.tryParse(text);
  if (date == null || financeDate(date) != text.trim()) {
    throw const FormatException('أدخل التاريخ بصيغة YYYY-MM-DD.');
  }
  return date;
}

String? financeDateError(String? value, {bool optional = false}) {
  if (optional && (value ?? '').trim().isEmpty) return null;
  try {
    parseFinanceDate(value ?? '');
    return null;
  } on FormatException {
    return 'أدخل تاريخًا صحيحًا بصيغة سنة-شهر-يوم، مثل ٢٠٢٦-٠٣-١٥.';
  }
}

String? _reminderError(String? text) {
  final days = InputRules.integer(text);
  return days == null || days > 30
      ? 'أدخل عددًا صحيحًا من ٠ إلى ٣٠ يومًا.'
      : null;
}

const _financeFormLabels = <String, String>{
  'سبب التغيير': 'Reason for change',
  'إضافة حركة لحساب الموكل': 'Add client transaction',
  'تصحيح حركة مالية': 'Correct transaction',
  'المبلغ بالجنيه؛ التسوية تقبل السالب':
      'Amount (EGP; adjustments can be negative)',
  'البيان': 'Description',
  'تاريخ الحركة': 'Transaction date',
  'تاريخ الاستحقاق الاختياري': 'Due date (optional)',
  'سبب التصحيح': 'Reason for correction',
  'المحامي المنسوب إليه التحصيل': 'Lawyer credited with collection',
  'نوع الحركة': 'Transaction type',
  'القضية': 'Case',
  'طريقة الدفع': 'Payment method',
  'إعادة جدولة القسط': 'Reschedule installment',
  'الاسم': 'Name',
  'الاستحقاق': 'Due date',
  'التذكير قبل الاستحقاق بالأيام': 'Days before due date to remind',
  'اتفاق أتعاب': 'Fee agreement',
  'الإجمالي أو سعر الساعة بالجنيه': 'Total or hourly rate (EGP)',
  'شروط الاتفاق': 'Agreement terms',
  'نوع الاتفاق': 'Agreement type',
  'تخصيص دفعة أو خصم': 'Allocate a payment or discount',
  'المبلغ بالجنيه': 'Amount (EGP)',
  'سبب التخصيص': 'Reason for allocation',
  'الدفعة أو الرصيد': 'Payment or credit',
  'المستحق': 'Charge',
  'القسط': 'Installment',
  'مصروف مكتب مستقل': 'Office expense',
  'تصحيح مصروف مكتب': 'Correct office expense',
  'الفئة (إيجار، رواتب، ...)': 'Category (rent, salaries, etc.)',
  'التاريخ': 'Date',
  'سبب التسجيل أو التصحيح': 'Reason for recording or correcting',
  'فترة كشف الحساب': 'Statement period',
  'من (اختياري)': 'From (optional)',
  'حتى': 'Through',
  'معاينة': 'Preview',
  'إثبات عمل بالساعة': 'Record hourly work',
  'دقائق العمل': 'Minutes worked',
  'وصف العمل': 'Description of work',
};

String _financeLabel(BuildContext context, String text) =>
    context.bilingual(text, _financeFormLabels[text] ?? text);

const _financeKindsEnglish = {
  'FEE': 'Fee due',
  'PAYMENT': 'Payment received',
  'EXPENSE_ADVANCE': 'Expense paid for client',
  'DISCOUNT': 'Discount',
  'REFUND': 'Client refund',
  'ADJUSTMENT': 'Adjustment',
  'CASH': 'Cash',
  'BANK': 'Bank transfer',
  'INSTAPAY': 'InstaPay',
  'CHEQUE': 'Cleared cheque',
  'FIXED': 'Fixed fee',
  'HOURLY': 'Hourly',
  'MILESTONE': 'Milestone-based',
};

String financeKindLabel(
  BuildContext context,
  Map<String, String> labels,
  String key,
) {
  final label = labels[key] ?? key;
  return context.bilingual(label, _financeKindsEnglish[key] ?? label);
}

Widget financeChoice(
  String label,
  String value,
  Map<String, String> choices,
  ValueChanged<String> update,
) => Builder(
  builder: (context) => DropdownButtonFormField<String>(
    key: ValueKey('$label/$value'),
    initialValue: value,
    isExpanded: true,
    decoration: InputDecoration(labelText: _financeLabel(context, label)),
    items: choices.entries
        .map(
          (e) => DropdownMenuItem(
            value: e.key,
            child: Text(
              identical(choices, ledgerLabels) ||
                      identical(choices, agreementLabels) ||
                      identical(choices, methodLabels)
                  ? financeKindLabel(context, choices, e.key)
                  : e.value,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        )
        .toList(),
    onChanged: (value) {
      if (value != null) update(value);
    },
  ),
);

Future<bool> financeForm(
  BuildContext context, {
  required String title,
  required Map<String, TextEditingController> fields,
  Map<TextEditingController, FormFieldValidator<String>> validators = const {},
  Widget? extra,
  Widget? footer,
  Set<String> multilineFields = const {},
  required Future<void> Function() save,
  String saveLabel = 'حفظ',
}) async =>
    await showAsyncSaveDialog(
      context: context,
      builder: (context) => AsyncSaveDialog(
        title: _financeLabel(context, title),
        saveLabel: _financeLabel(context, saveLabel),
        content: SizedBox(
          width: 520,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ?extra,
              for (final f in fields.entries)
                Padding(
                  padding: const EdgeInsetsDirectional.only(bottom: 10),
                  child:
                      f.key.contains('YYYY-MM-DD') &&
                          !multilineFields.contains(f.key)
                      ? _FinanceDateField(
                          label: _financeLabel(
                            context,
                            f.key
                                .replaceAll(' YYYY-MM-DD', '')
                                .replaceAll(
                                  '؛ اتركه فارغًا للبداية',
                                  ' (اختياري)',
                                ),
                          ),
                          optional:
                              f.key.contains('اختياري') ||
                              f.key.contains('اتركه فارغًا'),
                          controller: f.value,
                          validator: validators[f.value],
                        )
                      : TextFormField(
                          validator:
                              validators[f.value] ??
                              (v) => InputRules.requiredText(v, limit: 2000),
                          controller: f.value,
                          minLines: multilineFields.contains(f.key) ? 3 : 1,
                          maxLines: multilineFields.contains(f.key) ? 6 : 1,
                          decoration: InputDecoration(
                            labelText: _financeLabel(context, f.key),
                          ),
                        ),
                ),
              ?footer,
            ],
          ),
        ),
        validate: () => null,
        errorMessage: workspaceError,
        onSave: () async {
          await save();
          return true;
        },
      ),
    ) ==
    true;

Future<bool> financeReasonDialog(
  BuildContext context,
  String title,
  Future<void> Function(String) action,
) async {
  final reason = TextEditingController();
  try {
    return await financeForm(
      context,
      title: title,
      fields: {'سبب التغيير': reason},
      save: () => action(reason.text),
    );
  } finally {
    reason.dispose();
  }
}

Future<bool> ledgerDialog(
  BuildContext context,
  ScopedAppRepository repo,
  ClientAccount account, {
  ClientLedgerEntry? entry,
  String? initialCaseId,
  String? initialKind,
  Future<void> Function(LedgerInput)? submit,
  String? initialAmount,
  String? initialDescription,
  DateTime? initialDate,
}) async {
  final lawyers = entry == null && repo.isOwner
      ? await repo.getLawyers()
      : <OfficeLawyerEntity>[];
  if (!context.mounted) return false;
  final amount = TextEditingController(
    text: entry == null
        ? initialAmount
        : Money.fromMinor(entry.amountMinor).toInputString(),
  );
  final description = TextEditingController(
    text: entry?.description ?? initialDescription,
  );
  final date = TextEditingController(
    text: financeDate(entry?.occurredAt ?? initialDate ?? DateTime.now()),
  );
  final due = TextEditingController(
    text: entry?.dueAt == null ? '' : financeDate(entry!.dueAt!),
  );
  final reason = TextEditingController();
  var kind = entry?.kind ?? initialKind ?? 'PAYMENT';
  var method = entry?.paymentMethod ?? 'CASH';
  var caseId = entry?.caseId ?? initialCaseId ?? '';
  var attributedLawyer = repo.staff.id;
  final key = const Uuid().v4();
  try {
    return await financeForm(
      context,
      validators: {
        amount: (v) => InputRules.amount(v, signed: kind == 'ADJUSTMENT'),
        date: (v) => financeDateError(v),
        due: (v) => financeDateError(v, optional: true),
      },
      title: entry == null ? 'إضافة حركة لحساب الموكل' : 'تصحيح حركة مالية',
      fields: {
        'المبلغ بالجنيه؛ التسوية تقبل السالب': amount,
        'البيان': description,
        'تاريخ الحركة YYYY-MM-DD': date,
        'تاريخ الاستحقاق الاختياري YYYY-MM-DD': due,
        if (entry != null) 'سبب التصحيح': reason,
      },
      extra: StatefulBuilder(
        builder: (context, update) => Column(
          children: [
            Text(account.client.name),
            if (entry == null && repo.isOwner)
              financeChoice('المحامي المنسوب إليه التحصيل', attributedLawyer, {
                for (final lawyer in lawyers) lawyer.id: lawyer.name,
              }, (value) => update(() => attributedLawyer = value)),
            if (entry == null)
              financeChoice(
                'نوع الحركة',
                kind,
                ledgerLabels,
                (v) => update(() => kind = v),
              ),
            if (entry == null)
              financeChoice('القضية', caseId, {
                '': 'حساب الموكل العام',
                for (final c in account.cases) c.id: c.caseNumber,
              }, (v) => update(() => caseId = v)),
            financeChoice(
              'طريقة الدفع',
              method,
              methodLabels,
              (v) => update(() => method = v),
            ),
            Text(context.bilingual(
              'الأتعاب والمصروفات تزيد المستحق، والدفعات والخصومات تخفضه. رد المبلغ يزيد المستحق. لا يسدد القسط حتى تخصيص الدفعة له.',
              'Fees and expenses increase the balance due; payments and discounts reduce it. A refund increases the balance due. An installment is not settled until a payment is allocated to it.',
            )),
          ],
        ),
      ),
      save: () async {
        final input = LedgerInput(
          clientId: account.client.id,
          caseId: caseId.isEmpty ? null : caseId,
          kind: kind,
          amountMinor: Money.parse(amount.text).amountMinor,
          description: description.text,
          attributedLawyerId: attributedLawyer,
          occurredAt: parseFinanceDate(date.text),
          dueAt: due.text.trim().isEmpty ? null : parseFinanceDate(due.text),
          paymentMethod: ['PAYMENT', 'REFUND', 'EXPENSE_ADVANCE'].contains(kind)
              ? method
              : null,
        );
        if (submit != null) {
          await submit(input);
        } else if (entry == null) {
          await repo.postLedger(input, operationKey: key);
        } else {
          await repo.changeLedger(
            entry.id,
            expectedRevision: entry.revision,
            amountMinor: input.amountMinor,
            description: input.description,
            occurredAt: input.occurredAt,
            paymentMethod: input.paymentMethod,
            dueAt: input.dueAt,
            reason: reason.text,
          );
        }
      },
    );
  } finally {
    for (final c in [amount, description, date, due, reason]) {
      c.dispose();
    }
  }
}

Future<bool> installmentDialog(
  BuildContext context,
  ScopedAppRepository repo,
  Installment installment,
) async {
  final label = TextEditingController(text: installment.label),
      due = TextEditingController(text: financeDate(installment.dueAt)),
      days = TextEditingController(text: '${installment.reminderDays}'),
      reason = TextEditingController();
  try {
    return await financeForm(
      context,
      validators: {due: (v) => financeDateError(v), days: _reminderError},
      title: 'إعادة جدولة القسط',
      fields: {
        'الاسم': label,
        'الاستحقاق YYYY-MM-DD': due,
        'التذكير قبل الاستحقاق بالأيام': days,
        'سبب التغيير': reason,
      },
      save: () async {
        final reminder = InputRules.integer(days.text);
        if (reminder == null) {
          throw const FormatException('أدخل عدد أيام صحيحًا من 0 إلى 30.');
        }
        await repo.rescheduleInstallment(
          installment.id,
          expectedRevision: installment.revision,
          label: label.text,
          dueAt: parseFinanceDate(due.text),
          reminderDays: reminder,
          reason: reason.text,
        );
      },
    );
  } finally {
    for (final c in [label, due, days, reason]) {
      c.dispose();
    }
  }
}

Future<void> financialHistoryDialog(
  BuildContext context,
  ScopedAppRepository repo,
  String entityType,
  String id,
) async {
  final rows = await repo.financialHistory(entityType, id);
  final people = {
    for (final person in await repo.getLawyers()) person.id: person.name,
  };
  if (!context.mounted) return;
  String details(String? json) {
    if (json == null) return 'لا يوجد';
    final data = jsonDecode(json) as Map<String, dynamic>;
    final fields = {
      'amountMinor': 'المبلغ',
      'description': 'البيان',
      'category': 'الفئة',
      'label': 'اسم القسط',
      'kind': 'النوع',
      'paymentMethod': 'طريقة الدفع',
      'occurredAt': 'تاريخ الحركة',
      'dueAt': 'الاستحقاق',
      'voidedAt': 'تاريخ الإلغاء',
      'voidReason': 'سبب الإلغاء',
      'reminderDays': 'أيام التذكير',
      'revision': 'المراجعة',
    };
    return fields.entries
        .where((f) => data[f.key] != null)
        .map((f) {
          final value = data[f.key];
          final display = f.key == 'amountMinor'
              ? moneyText(value as int)
              : f.key == 'paymentMethod'
              ? methodLabels[value] ?? value
              : f.key == 'kind'
              ? ledgerLabels[value] ?? value
              : f.key.endsWith('At')
              ? financeDate(DateTime.fromMillisecondsSinceEpoch(value as int))
              : value;
          return '${f.value}: $display';
        })
        .join('\n');
  }

  const actions = {
    'CREATE': 'تسجيل',
    'EDIT': 'تصحيح',
    'VOID': 'إلغاء',
    'RESCHEDULE': 'إعادة جدولة',
    'ISSUE': 'إصدار',
  };
  await showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(context.bilingual('سجل التغييرات', 'Change history')),
      content: SizedBox(
        width: 600,
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final row in rows)
              ListTile(
                title: Text(
                  '${actions[row.action] ?? row.action} — ${row.reason}',
                ),
                subtitle: SelectableText(
                  '${financeDate(row.createdAt)} — المستخدم: ${people[row.actorId] ?? row.actorId ?? 'النظام'}\nقبل:\n${details(row.beforeJson)}\nبعد:\n${details(row.afterJson)}',
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(context.bilingual('إغلاق', 'Close')),
        ),
      ],
    ),
  );
}

Future<bool> agreementDialog(
  BuildContext context,
  ScopedAppRepository repo,
  ClientAccount account, {
  String? initialCaseId,
}) async {
  if (account.cases.isEmpty) return false;
  final amount = TextEditingController(), terms = TextEditingController();
  final schedule = ValueNotifier<List<InstallmentInput>>([]);
  final kind = ValueNotifier('FIXED');
  final reminders = TextEditingController(text: '1');
  var caseId = initialCaseId ?? account.cases.first.id;
  final key = const Uuid().v4();
  try {
    return await financeForm(
      context,
      validators: {amount: (v) => InputRules.amount(v)},
      title: 'اتفاق أتعاب',
      fields: {'الإجمالي أو سعر الساعة بالجنيه': amount, 'شروط الاتفاق': terms},
      footer: ValueListenableBuilder<String>(
        valueListenable: kind,
        builder: (_, type, _) => type == 'HOURLY'
            ? const SizedBox.shrink()
            : Column(
                children: [
                  InstallmentEditor(total: amount, schedule: schedule),
                  TextFormField(
                    controller: reminders,
                    validator: _reminderError,
                    decoration: const InputDecoration(
                      labelText: 'التذكير قبل الاستحقاق بعدد أيام (٠–٣٠)',
                    ),
                  ),
                ],
              ),
      ),
      extra: StatefulBuilder(
        builder: (context, update) => Column(
          children: [
            financeChoice('القضية', caseId, {
              for (final c in account.cases) c.id: c.caseNumber,
            }, (v) => update(() => caseId = v)),
            financeChoice(
              'نوع الاتفاق',
              kind.value,
              agreementLabels,
              (v) => update(() => kind.value = v),
            ),
            Text(context.bilingual(
              'اتفاق الساعة لا ينشئ دينًا حتى إثبات العمل. الأقساط لا تكرر قيد الأتعاب. أتعاب النجاح والنسبة تحتاج تحققًا قانونيًا ولم تُفعّل.',
              'An hourly agreement creates no charge until work is recorded. Installments do not duplicate the fee entry. Success and percentage fees require legal validation and are not enabled.',
            )),
          ],
        ),
      ),
      save: () async {
        final items = kind.value == 'HOURLY'
            ? <InstallmentInput>[]
            : [
                for (final i in schedule.value)
                  InstallmentInput(
                    i.label,
                    i.amountMinor,
                    i.dueAt,
                    reminderDays: InputRules.integer(reminders.text)!,
                  ),
              ];
        await repo.createAgreement(
          caseId: caseId,
          kind: kind.value,
          amountMinor: Money.parse(amount.text).amountMinor,
          terms: terms.text,
          schedule: items,
          operationKey: key,
        );
      },
    );
  } finally {
    kind.dispose();
    schedule.dispose();
    for (final c in [amount, terms, reminders]) {
      c.dispose();
    }
  }
}

Future<bool> allocationDialog(
  BuildContext context,
  ScopedAppRepository repo,
  ClientAccount account,
) async {
  final credits = account.entries
      .where(
        (e) => isCredit(e) && e.amountMinor.abs() > account.allocated(e.id),
      )
      .toList();
  final charges = account.entries
      .where((e) => isCharge(e) && e.amountMinor > account.allocated(e.id))
      .toList();
  if (credits.isEmpty || charges.isEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(context.bilingual('يلزم رصيد غير مخصص ومستحق غير مسدد.', 'An unallocated credit and an unpaid charge are required.'))),
    );
    return false;
  }
  var payment = credits.first.id, charge = charges.first.id, installment = '';
  final amount = TextEditingController(),
      reason = TextEditingController(text: 'تخصيص سداد');
  final key = const Uuid().v4();
  try {
    return await financeForm(
      context,
      validators: {amount: (v) => InputRules.amount(v)},
      title: 'تخصيص دفعة أو خصم',
      fields: {'المبلغ بالجنيه': amount, 'سبب التخصيص': reason},
      extra: StatefulBuilder(
        builder: (context, update) => Column(
          children: [
            financeChoice('الدفعة أو الرصيد', payment, {
              for (final e in credits)
                e.id:
                    '${e.description} (${moneyText(e.amountMinor.abs() - account.allocated(e.id))})',
            }, (v) => update(() => payment = v)),
            financeChoice(
              'المستحق',
              charge,
              {
                for (final e in charges)
                  e.id:
                      '${e.description} (${moneyText(e.amountMinor - account.allocated(e.id))})',
              },
              (v) => update(() {
                charge = v;
                installment = '';
              }),
            ),
            financeChoice('القسط', installment, {
              '': 'دون قسط',
              for (final i in account.installments.where(
                (i) => i.chargeId == charge && i.voidedAt == null,
              ))
                i.id:
                    '${i.label} (${moneyText(account.installmentRemaining(i))})',
            }, (v) => update(() => installment = v)),
          ],
        ),
      ),
      save: () async {
        await repo.allocatePayment(
          paymentId: payment,
          chargeId: charge,
          installmentId: installment.isEmpty ? null : installment,
          amountMinor: Money.parse(amount.text).amountMinor,
          reason: reason.text,
          operationKey: key,
        );
      },
    );
  } finally {
    amount.dispose();
    reason.dispose();
  }
}

Future<bool> expenseDialog(
  BuildContext context,
  ScopedAppRepository repo, {
  OfficeExpense? entry,
  Future<void> Function(int, String, String, String, DateTime, String)? submit,
  String? initialAmount,
  String? initialDescription,
  DateTime? initialDate,
}) async {
  final amount = TextEditingController(
    text: entry == null
        ? initialAmount
        : Money.fromMinor(entry.amountMinor).toInputString(),
  );
  final description = TextEditingController(
        text: entry?.description ?? initialDescription,
      ),
      category = TextEditingController(text: entry?.category);
  final reason = TextEditingController(),
      date = TextEditingController(
        text: financeDate(entry?.occurredAt ?? initialDate ?? DateTime.now()),
      );
  var method = entry?.paymentMethod ?? 'CASH';
  final key = const Uuid().v4();
  try {
    return await financeForm(
      context,
      validators: {
        amount: (v) => InputRules.amount(v),
        date: (v) => financeDateError(v),
      },
      title: entry == null ? 'مصروف مكتب مستقل' : 'تصحيح مصروف مكتب',
      fields: {
        'المبلغ بالجنيه': amount,
        'البيان': description,
        'الفئة (إيجار، رواتب، ...)': category,
        'التاريخ YYYY-MM-DD': date,
        'سبب التسجيل أو التصحيح': reason,
      },
      extra: StatefulBuilder(
        builder: (context, update) => financeChoice(
          'طريقة الدفع',
          method,
          methodLabels,
          (v) => update(() => method = v),
        ),
      ),
      save: () async {
        final value = Money.parse(amount.text).amountMinor;
        if (submit != null) {
          await submit(
            value,
            category.text,
            method,
            reason.text,
            parseFinanceDate(date.text),
            description.text,
          );
        } else {
          await repo.saveOfficeExpense(
            id: entry?.id,
            expectedRevision: entry?.revision,
            amountMinor: value,
            description: description.text,
            category: category.text,
            paymentMethod: method,
            occurredAt: parseFinanceDate(date.text),
            reason: reason.text,
            operationKey: key,
          );
        }
      },
    );
  } finally {
    for (final c in [amount, description, category, reason, date]) {
      c.dispose();
    }
  }
}
