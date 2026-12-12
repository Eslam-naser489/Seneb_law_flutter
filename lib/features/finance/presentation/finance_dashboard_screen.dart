import 'package:seneb_law/app/settings/appearance_settings.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import '../../../core/database/app_repository.dart';
import '../../shared/presentation/workspace_load.dart';
import '../domain/finance_models.dart';
import '../../../core/notifications/app_reminders.dart';
import 'finance_forms.dart';

class FinanceDashboardScreen extends StatefulWidget {
  const FinanceDashboardScreen({super.key});
  @override
  State<FinanceDashboardScreen> createState() => _FinanceDashboardScreenState();
}

class _FinanceDashboardScreenState extends State<FinanceDashboardScreen> {
  ScopedAppRepository get repo =>
      context.read<AppRepository>() as ScopedAppRepository;
  late Future<FinanceDashboard> data = repo.financeDashboard();
  Map<String, String> names = {};
  void refresh() {
    if (mounted) setState(() => data = repo.financeDashboard());
  }

  Future<void> act(Future<void> Function() work) async {
    try {
      await work();
      refresh();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              workspaceError(e) ??
                  context.bilingual(
                    'تعذرت العملية.',
                    'The operation could not be completed.',
                  ),
            ),
          ),
        );
      }
    }
  }

  @override
  void initState() {
    super.initState();
    repo
        .getLawyers()
        .then((rows) {
          if (mounted) {
            setState(() => names = {for (final r in rows) r.id: r.name});
          }
        })
        .catchError((_) {});
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(
        context.bilingual(
          'الخزينة وحسابات الموكلين',
          'Treasury and client accounts',
        ),
      ),
      actions: [
        IconButton(
          tooltip: context.bilingual('تحديث', 'Refresh'),
          onPressed: refresh,
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    body: WorkspaceLoad(
      future: data,
      retry: refresh,
      buildData: (d) {
        final outstanding = d.accounts.where((a) => a.balance > 0).toList()
          ..sort((a, b) => b.balance.compareTo(a.balance));
        final months = d.monthlyNet.entries.toList()
          ..sort((a, b) => b.key.compareTo(a.key));
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: const Color(0xff142d55),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.account_balance_wallet_outlined,
                        color: Color(0xffe8cf8a),
                      ),
                      SizedBox(width: 10),
                      Flexible(
                        child: Text(
                          context.bilingual(
                            'صافي الحركة النقدية',
                            'Net cash movement',
                          ),
                          style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                  Text(
                    moneyText(d.cashMovement),
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                      fontSize: 29,
                    ),
                  ),
                  Text(
                    context.bilingual(
                      'محصلة المقبوضات والمدفوعات المسجلة. تُحسب مصروفات المكتب بشكل مستقل عن أرصدة الموكلين.',
                      'Recorded receipts minus payments. Office expenses are tracked separately from client balances.',
                    ),
                    style: TextStyle(color: Color(0xffdee7f4)),
                  ),
                  Text(
                    context.bilingual(
                      'لا يشمل الرصيد الافتتاحي للبنك ولا يعبّر عن الربح.',
                      'Excludes the bank opening balance and does not represent profit.',
                    ),
                    style: TextStyle(color: Color(0xffdee7f4)),
                  ),
                ],
              ),
            ),
            _tiles([
              _metric(
                context.bilingual('المقبوض من الموكلين', 'Client receipts'),
                d.collected,
                Icons.south_west,
                const Color(0xff15654f),
              ),
              _metric(
                context.bilingual('رد مبالغ', 'Refunds'),
                d.refunded,
                Icons.undo,
                const Color(0xff6c4693),
              ),
              _metric(
                context.bilingual(
                  'تكاليف مدفوعة للموكلين',
                  'Costs paid for clients',
                ),
                d.costs,
                Icons.receipt_long_outlined,
                const Color(0xff285d99),
              ),
              _metric(
                context.bilingual('مصروفات المكتب', 'Office expenses'),
                d.officeSpent,
                Icons.storefront_outlined,
                const Color(0xff8b4925),
              ),
            ]),
            Wrap(
              spacing: 8,
              children: [
                if (repo.canEdit) FilledButton(
                  onPressed: () => act(() async {
                    await expenseDialog(context, repo);
                  }),
                  child: Text(
                    context.bilingual('إضافة مصروف مكتب', 'Add office expense'),
                  ),
                ),
                OutlinedButton(
                  onPressed: () => context.push('/finance/legacy').then((_) {
                    refresh();
                  }),
                  child: Text(
                    context.bilingual(
                      'مراجعة المعاملات القديمة',
                      'Review legacy transactions',
                    ),
                  ),
                ),
              ],
            ),
            if (d.pendingLegacy > 0)
              Card(
                child: ListTile(
                  title: Text(
                    context.bilingual(
                      '${d.pendingLegacy} حركة قديمة بانتظار التصنيف',
                      '${d.pendingLegacy} legacy transactions awaiting classification',
                    ),
                  ),
                  subtitle: Text(
                    context.bilingual(
                      'لا تدخل الحركات غير المصنفة في الأرصدة الجديدة.',
                      'Unclassified transactions are excluded from new balances.',
                    ),
                  ),
                  trailing: const Icon(Icons.chevron_left),
                  onTap: () => context.push('/finance/legacy').then((_) {
                    refresh();
                  }),
                ),
              ),
            const SizedBox(height: 16),
            Text(
              context.bilingual(
                'أعمار المستحقات غير المسددة',
                'Aging of unpaid balances',
              ),
              style: Theme.of(context).textTheme.titleLarge,
            ),
            Text(
              context.bilingual(
                'أيام التأخر من تاريخ الاستحقاق. الرصيد الدائن غير المخصص يظهر مستقلًا حتى تخصيصه.',
                'Days overdue are counted from the due date. Unallocated credit is shown separately.',
              ),
            ),
            _tiles([
              for (final e in d.aging(DateTime.now()).entries)
                _metric(
                  context.bilingual('${e.key} يوم', '${e.key} days'),
                  e.value,
                  Icons.schedule_outlined,
                  switch (e.key) {
                    '1–30' => const Color(0xff356181),
                    '31–60' => const Color(0xff75601c),
                    '61–90' => const Color(0xff984a24),
                    _ => const Color(0xff952f44),
                  },
                ),
            ]),
            const Divider(),
            Text(
              context.bilingual(
                'أكبر أرصدة مستحقة',
                'Largest outstanding balances',
              ),
              style: Theme.of(context).textTheme.titleLarge,
            ),
            if (outstanding.isEmpty)
              ListTile(
                title: Text(
                  context.bilingual(
                    'لا توجد أرصدة مستحقة.',
                    'No outstanding balances.',
                  ),
                ),
              ),
            for (final a in outstanding.take(10))
              ListTile(
                title: Text(a.client.name),
                trailing: Text(moneyText(a.balance)),
                onTap: () =>
                    context.push('/client/${a.client.id}/account').then((_) {
                      refresh();
                    }),
              ),
            ExpansionTile(
              title: Text(
                context.bilingual('كل حسابات الموكلين', 'All client accounts'),
              ),
              children: [
                for (final a in d.accounts)
                  ListTile(
                    title: Text(a.client.name),
                    trailing: Text(moneyText(a.balance)),
                    onTap: () => context
                        .push('/client/${a.client.id}/account')
                        .then((_) {
                          refresh();
                        }),
                  ),
              ],
            ),
            ExpansionTile(
              title: Text(
                context.bilingual(
                  'صافي التحصيل حسب المحامي المنسوب إليه القيد',
                  'Net collections by assigned lawyer',
                ),
              ),
              subtitle: Text(
                context.bilingual(
                  'يتضمن دفعات الأتعاب والتكاليف؛ لا يمثل أتعابًا مكتسبة.',
                  'Includes fee and cost payments. It does not represent earned fees.',
                ),
              ),
              children: [
                for (final e in d.collectedByLawyer.entries)
                  ListTile(
                    title: Text(
                      names[e.key] ??
                          context.bilingual('محامٍ سابق', 'Former lawyer'),
                    ),
                    trailing: Text(moneyText(e.value)),
                  ),
              ],
            ),
            ExpansionTile(
              title: Text(
                context.bilingual(
                  'صافي الحركة النقدية شهريًا',
                  'Monthly net cash movement',
                ),
              ),
              children: [
                for (final e in months)
                  ListTile(
                    title: Text(e.key),
                    trailing: Text(moneyText(e.value)),
                  ),
              ],
            ),
            const Divider(),
            Text(
              context.bilingual('سجل مصروفات المكتب', 'Office expense history'),
              style: Theme.of(context).textTheme.titleLarge,
            ),
            if (d.expenses.isEmpty)
              ListTile(
                title: Text(
                  context.bilingual(
                    'لا توجد مصروفات مكتب مسجلة.',
                    'No office expenses recorded.',
                  ),
                ),
              ),
            for (final e in d.expenses)
              ListTile(
                title: Text(
                  '${e.description} — ${moneyText(e.amountMinor)}${e.voidedAt == null ? '' : ' — ملغى'}',
                ),
                subtitle: Text('${e.category} — ${financeDate(e.occurredAt)}'),
                trailing: PopupMenuButton<String>(
                  onSelected: (value) => act(() async {
                    if (value == 'history') {
                      await financialHistoryDialog(
                        context,
                        repo,
                        'OFFICE_EXPENSE',
                        e.id,
                      );
                    } else if (value == 'edit') {
                      await expenseDialog(context, repo, entry: e);
                    } else {
                      await financeReasonDialog(
                        context,
                        context.bilingual(
                          'إلغاء مصروف المكتب',
                          'Void office expense',
                        ),
                        (reason) async {
                          await repo.saveOfficeExpense(
                            id: e.id,
                            expectedRevision: e.revision,
                            amountMinor: e.amountMinor,
                            description: e.description,
                            category: e.category,
                            paymentMethod: e.paymentMethod,
                            occurredAt: e.occurredAt,
                            reason: reason,
                            operationKey: e.operationKey,
                            voidEntry: true,
                          );
                        },
                      );
                    }
                  }),
                  itemBuilder: (_) => [
                    PopupMenuItem(
                      value: 'history',
                      child: Text(
                        context.bilingual('سجل التغييرات', 'Change history'),
                      ),
                    ),
                    if (repo.canEdit && e.voidedAt == null)
                      PopupMenuItem(
                        value: 'edit',
                        child: Text(context.bilingual('تصحيح', 'Correct')),
                      ),
                    if (repo.canEdit && e.voidedAt == null)
                      PopupMenuItem(
                        value: 'void',
                        child: Text(
                          context.bilingual('إلغاء المصروف', 'Void expense'),
                        ),
                      ),
                  ],
                ),
              ),
            ExpansionTile(
              leading: const Icon(Icons.notifications_outlined),
              title: Text(
                context.bilingual('تذكيرات الأقساط', 'Installment reminders'),
              ),
              children: [
                ValueListenableBuilder<String>(
                  valueListenable: AppReminders.status,
                  builder: (_, value, _) => Text(value),
                ),
                if (repo.canEdit) Wrap(
                  spacing: 8,
                  children: [
                    OutlinedButton(
                      onPressed: () {
                        final deniedMessage = context.bilingual(
                          'لم يُمنح إذن الإشعارات. راجع إعدادات الجهاز.',
                          'Notification permission was denied. Check your device settings.',
                        );
                        act(() async {
                          if (await AppReminders.requestPermission()) {
                            await repo.enableInstallmentNotifications(true);
                          } else {
                            throw FormatException(deniedMessage);
                          }
                        });
                      },
                      child: Text(
                        context.bilingual(
                          'تفعيل تذكيرات الجهاز',
                          'Enable device reminders',
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: () =>
                          act(() => repo.enableInstallmentNotifications(false)),
                      child: Text(
                        context.bilingual(
                          'إيقاف تذكيرات الجهاز',
                          'Turn off device reminders',
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ],
        );
      },
    ),
  );
  Widget _tiles(List<Widget> cards) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 12),
    child: LayoutBuilder(
      builder: (context, c) {
        final columns = c.maxWidth >= 840
            ? 4
            : c.maxWidth >= 284
            ? 2
            : 1;
        final width = (c.maxWidth - 10 * (columns - 1)) / columns;
        return Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            for (final card in cards) SizedBox(width: width, child: card),
          ],
        );
      },
    ),
  );
  Widget _metric(String title, int value, IconData icon, Color ink) =>
      Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Color.alphaBlend(
            ink.withValues(alpha: .09),
            Theme.of(context).colorScheme.surface,
          ),
          border: Border.all(color: ink.withValues(alpha: .22)),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: ink, size: 22),
            const SizedBox(height: 8),
            Text(
              title,
              style: TextStyle(color: ink, fontWeight: FontWeight.w600),
            ),
            Text(
              moneyText(value),
              style: TextStyle(
                color: ink,
                fontWeight: FontWeight.bold,
                fontSize: 20,
              ),
            ),
          ],
        ),
      );
}
