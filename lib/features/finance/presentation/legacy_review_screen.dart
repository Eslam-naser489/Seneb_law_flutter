import 'package:seneb_law/app/settings/appearance_settings.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../core/database/app_repository.dart';
import '../../../core/money/money.dart';
import '../../shared/presentation/workspace_load.dart';
import '../domain/finance_models.dart';
import 'finance_forms.dart';

class LegacyReviewScreen extends StatefulWidget {
  const LegacyReviewScreen({super.key});
  @override
  State<LegacyReviewScreen> createState() => _LegacyReviewScreenState();
}

class _LegacyReviewScreenState extends State<LegacyReviewScreen> {
  ScopedAppRepository get repo =>
      context.read<AppRepository>() as ScopedAppRepository;
  late Future<List<LegacyReviewItem>> data = repo.legacyReviews();
  bool busy = false;
  void refresh() {
    if (mounted) setState(() => data = repo.legacyReviews());
  }

  Future<void> classify(LegacyReviewItem item, String target) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      final review = item.review, source = item.source;
      final amount = review.proposedAmountMinor == null
          ? null
          : Money.fromMinor(review.proposedAmountMinor!).toDecimalString();
      if (target == 'EXCLUDE') {
        await financeReasonDialog(
          context,
          context.bilingual(
            'استبعاد من الدفاتر مع حفظ الأصل',
            'Exclude from accounts and retain original',
          ),
          (reason) => repo.classifyLegacy(
            review.id,
            destination: 'EXCLUDE',
            reason: reason,
          ),
        );
      } else if (target == 'OFFICE') {
        await expenseDialog(
          context,
          repo,
          initialAmount: amount,
          initialDescription: source.title,
          initialDate: source.transactionDate,
          submit: (value, category, method, reason, date, description) =>
              repo.classifyLegacy(
                review.id,
                destination: 'OFFICE',
                reason: reason,
                amountMinor: value,
                category: category,
                paymentMethod: method,
                officeDescription: description,
                officeOccurredAt: date,
              ),
        );
      } else {
        final clients = (await repo.financeDashboard()).accounts;
        if (!mounted) return;
        if (clients.isEmpty) {
          throw FormatException(
            context.bilingual(
              'أضف الموكل أولًا ثم صنّف الحركة.',
              'Add the client before classifying the transaction.',
            ),
          );
        }
        var clientId = clients.any((a) => a.client.id == source.clientId)
            ? source.clientId!
            : clients.first.client.id;
        final reason = TextEditingController();
        bool ok;
        try {
          ok = await financeForm(
            context,
            title: context.bilingual(
              'تأكيد موكل الحركة وسبب التصنيف',
              'Confirm the client and reason for classification',
            ),
            saveLabel: context.bilingual('متابعة', 'Continue'),
            fields: {'سبب التصنيف وتصحيح أي تعارض أو فرق تقريب': reason},
            extra: StatefulBuilder(
              builder: (context, update) => financeChoice('الموكل', clientId, {
                for (final a in clients) a.client.id: a.client.name,
              }, (v) => update(() => clientId = v)),
            ),
            save: () async {
              if (reason.text.trim().isEmpty) {
                throw FormatException(
                  context.bilingual(
                    'يلزم سبب التصنيف.',
                    'A classification reason is required.',
                  ),
                );
              }
            },
          );
          if (ok && mounted) {
            final account = clients.singleWhere((a) => a.client.id == clientId);
            await ledgerDialog(
              context,
              repo,
              account,
              initialAmount: amount,
              initialDescription: source.title,
              initialDate: source.transactionDate,
              initialKind: source.type == 'INCOME'
                  ? 'PAYMENT'
                  : 'EXPENSE_ADVANCE',
              initialCaseId: account.cases.any((c) => c.id == source.caseId)
                  ? source.caseId
                  : null,
              submit: (input) => repo.classifyLegacy(
                review.id,
                destination: 'LEDGER',
                reason: reason.text,
                ledger: input,
              ),
            );
          }
        } finally {
          reason.dispose();
        }
      }
      refresh();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              workspaceError(e) ??
                  context.bilingual(
                    'تعذر التصنيف. لم تُعتمد الحركة.',
                    'Could not classify the transaction.',
                  ),
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(
        context.bilingual(
          'مراجعة المعاملات القديمة',
          'Review legacy transactions',
        ),
      ),
    ),
    body: WorkspaceLoad(
      future: data,
      retry: refresh,
      buildData: (rows) => ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            context.bilingual(
              'الأصل محفوظ دون تعديل. تأكد من الموكل والقضية والمبلغ والطبيعة المحاسبية قبل التصنيف. الاستبعاد يحتاج سببًا. التصنيف لا يصدر إيصالًا تلقائيًا.',
              'The original is retained. Check the client, case, amount and transaction type before classifying it. Provide a reason to exclude it. Classification does not issue a receipt automatically.',
            ),
          ),
          Text(
            'الإجمالي ${rows.length} — قيد المراجعة ${rows.where((r) => r.classification == null).length} — مصنف ${rows.where((r) => r.classification?.destination != 'EXCLUDE' && r.classification != null).length} — مستبعد ${rows.where((r) => r.classification?.destination == 'EXCLUDE').length}',
          ),
          if (rows.isEmpty)
            ListTile(
              title: Text(
                context.bilingual(
                  'لا توجد معاملات قديمة للمراجعة.',
                  'No legacy transactions to review.',
                ),
              ),
            ),
          for (final item in rows)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.source.title,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    Text(
                      'الأصل ${item.review.sourceAmountText} جنيه — ${item.source.type == 'INCOME' ? 'وارد' : 'صادر'} — ${financeDate(item.source.transactionDate)}',
                    ),
                    Text(
                      'المقترح ${item.review.proposedAmountMinor == null ? 'غير قابل للتحويل' : moneyText(item.review.proposedAmountMinor!)} — فرق التقريب ${item.review.roundingResidual ?? 'غير معروف'} جنيه',
                    ),
                    if (item.review.ownershipMismatch)
                      Text(
                        context.bilingual(
                          'تعارض بين موكل الحركة وموكل القضية؛ صحح الإسناد عند التصنيف.',
                          'The transaction and case have different clients. Correct the assignment when classifying it.',
                        ),
                      ),
                    if (item.review.isNegative ||
                        item.review.conversionError != null)
                      Text(
                        context.bilingual(
                          'المبلغ يحتاج مراجعة خاصة. لا تعتمد الإشارة القديمة دون التحقق.',
                          'Check the amount and verify whether it should be positive or negative.',
                        ),
                      ),
                    if (item.classification != null)
                      Text(
                        'تمت المراجعة: ${item.classification!.destination == 'EXCLUDE'
                            ? 'مستبعد'
                            : item.classification!.destination == 'OFFICE'
                            ? 'مصروف مكتب'
                            : 'حساب موكل'}\n${item.classification!.reason}',
                      )
                    else if (repo.canEdit)
                      Wrap(
                        spacing: 8,
                        children: [
                          OutlinedButton(
                            onPressed: busy
                                ? null
                                : () => classify(item, 'LEDGER'),
                            child: Text(
                              context.bilingual('حساب موكل', 'Client account'),
                            ),
                          ),
                          OutlinedButton(
                            onPressed: busy
                                ? null
                                : () => classify(item, 'OFFICE'),
                            child: Text(
                              context.bilingual('مصروف مكتب', 'Office expense'),
                            ),
                          ),
                          TextButton(
                            onPressed: busy
                                ? null
                                : () => classify(item, 'EXCLUDE'),
                            child: Text(
                              context.bilingual(
                                'استبعاد مع سبب',
                                'Exclude with reason',
                              ),
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
            ),
        ],
      ),
    ),
  );
}
