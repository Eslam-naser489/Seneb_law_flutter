import 'package:seneb_law/app/settings/appearance_settings.dart';
import '../../../core/validation/input_rules.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:uuid/uuid.dart';
import '../../../core/database/app_repository.dart';
import '../../../core/database/database.dart';
import '../../shared/presentation/workspace_load.dart';
import '../domain/finance_models.dart';
import 'finance_forms.dart';
import '../../reports/domain/report_models.dart';
import '../../reports/data/report_pdf.dart';
import '../../reports/presentation/report_preview_screen.dart';

class ClientAccountScreen extends StatefulWidget {
  const ClientAccountScreen({super.key, required this.clientId, this.caseId});
  final String clientId;
  final String? caseId;
  @override
  State<ClientAccountScreen> createState() => _ClientAccountScreenState();
}

class _ClientAccountScreenState extends State<ClientAccountScreen> {
  ScopedAppRepository get repo =>
      context.read<AppRepository>() as ScopedAppRepository;
  late Future<ClientAccount> data = repo.clientAccount(widget.clientId);
  bool busy = false;
  void refresh() {
    if (mounted) {
      setState(() => data = repo.clientAccount(widget.clientId));
    }
  }

  Future<void> run(Future<void> Function() task) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await task();
      if (mounted) refresh();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(workspaceError(e) ?? context.bilingual('تعذرت العملية. أعد المحاولة.', 'The operation failed. Try again.')),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> receipt(ClientLedgerEntry e) async {
    final issued = await repo.issueReceipt(e.id);
    await previewReceipt(issued.number);
  }

  Future<void> previewReceipt(int number) async {
    final current = await repo.readReceipt(number);
    final entry = (await repo.clientAccount(
      widget.clientId,
    )).entries.firstWhere((e) => e.id == current.entryId);
    final prepared = await repo.prepareReport(
      ReportRequest(
        clientId: widget.clientId,
        caseId: entry.caseId,
        kind: 'RECEIPT',
        receiptNumber: number,
      ),
    );
    final bytes = await ReportPdf.build(prepared);
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            ReportPreviewScreen(repo: repo, prepared: prepared, pdf: bytes),
      ),
    );
  }

  Future<void> statement(ClientAccount a) async {
    final from = TextEditingController(),
        through = TextEditingController(text: financeDate(DateTime.now()));
    DateTime? start, end;
    try {
      final ok = await financeForm(
        context,
        validators: {
          from: (v) => financeDateError(v, optional: true),
          through: (v) {
            final error = financeDateError(v);
            if (error == null &&
                from.text.trim().isNotEmpty &&
                financeDateError(from.text) == null &&
                parseFinanceDate(from.text).isAfter(parseFinanceDate(v!))) {
              return context.bilingual('نهاية الفترة تسبق بدايتها.', 'The period end precedes its start.');
            }
            return error;
          },
        },
        title: 'فترة كشف الحساب',
        saveLabel: 'معاينة',
        fields: {
          'من YYYY-MM-DD؛ اتركه فارغًا للبداية': from,
          'حتى YYYY-MM-DD': through,
        },
        save: () async {
          start = from.text.trim().isEmpty ? null : parseFinanceDate(from.text);
          end = parseFinanceDate(through.text);
          if (start != null && start!.isAfter(end!)) {
            throw const FormatException('بداية الفترة بعد نهايتها.');
          }
        },
      );
      if (!ok) return;
    } finally {
      from.dispose();
      through.dispose();
    }
    final prepared = await repo.prepareReport(
      ReportRequest(
        clientId: widget.clientId,
        kind: 'STATEMENT',
        from: start,
        through: end,
      ),
    );
    final bytes = await ReportPdf.build(prepared);
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            ReportPreviewScreen(repo: repo, prepared: prepared, pdf: bytes),
      ),
    );
  }

  Future<void> history(ClientLedgerEntry e) =>
      financialHistoryDialog(context, repo, 'LEDGER', e.id);

  Future<void> accrue(FeeAgreement a) async {
    final minutes = TextEditingController(),
        description = TextEditingController(),
        due = TextEditingController(text: financeDate(DateTime.now()));
    final key = const Uuid().v4();
    try {
      await financeForm(
        context,
        validators: {
          due: (v) => financeDateError(v),
          minutes: (v) {
            final n = InputRules.integer(v);
            return n == null || n < 1 || n > 1000000
                ? 'أدخل عدد دقائق صحيحًا من ١ إلى ١٠٠٠٠٠٠.'
                : null;
          },
        },
        title: 'إثبات عمل بالساعة',
        fields: {
          'دقائق العمل': minutes,
          'وصف العمل': description,
          'الاستحقاق YYYY-MM-DD': due,
        },
        save: () async {
          final value = InputRules.integer(minutes.text);
          if (value == null) {
            throw const FormatException('أدخل الدقائق بالأرقام 0–9.');
          }
          await repo.accrueHours(
            a.id,
            value,
            description.text,
            parseFinanceDate(due.text),
            key,
          );
        },
      );
    } finally {
      minutes.dispose();
      description.dispose();
      due.dispose();
    }
  }

  Widget _balanceChip(String label, IconData icon, Color color) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
    decoration: BoxDecoration(
      color: Color.alphaBlend(
        color.withValues(alpha: .1),
        Theme.of(context).colorScheme.surface,
      ),
      borderRadius: BorderRadius.circular(10),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, color: color, size: 18),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            label,
            style: TextStyle(color: color, fontWeight: FontWeight.bold),
          ),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(context.bilingual('حساب الموكل', 'Client account')),
      actions: [
        IconButton(
          tooltip: context.bilingual('تحديث', 'Refresh'),
          onPressed: busy ? null : refresh,
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    body: WorkspaceLoad(
      future: data,
      retry: refresh,
      buildData: (a) => DefaultTabController(
        length: 5,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                children: [
                  Text(
                    a.client.name,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      _balanceChip(
                        '${a.balance < 0 ? context.bilingual('رصيد لصالح الموكل', 'Client credit balance') : context.bilingual('المستحق على الموكل', 'Amount due from client')}: ${moneyText(a.balance.abs())}',
                        Icons.account_balance_wallet_outlined,
                        const Color(0xff19587b),
                      ),
                      _balanceChip(
                        context.bilingual('رصيد سداد غير مخصص: ${moneyText(a.unappliedCredit)}', 'Unallocated credit: ${moneyText(a.unappliedCredit)}'),
                        Icons.payments_outlined,
                        const Color(0xff67508a),
                      ),
                    ],
                  ),
                  Wrap(
                    spacing: 16,
                    children: [
                      for (final c in a.cases)
                        Text(
                          context.bilingual('القضية ${c.caseNumber}: ${moneyText(a.caseBalance(c.id))}', 'Case ${c.caseNumber}: ${moneyText(a.caseBalance(c.id))}'),
                        ),
                    ],
                  ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      if (repo.canEdit) FilledButton(
                        onPressed: busy
                            ? null
                            : () => run(() async {
                                await ledgerDialog(
                                  context,
                                  repo,
                                  a,
                                  initialCaseId: widget.caseId,
                                );
                              }),
                        child: Text(
                          context.bilingual('إضافة حركة', 'Add transaction'),
                        ),
                      ),
                      if (repo.canEdit) OutlinedButton(
                        onPressed: busy
                            ? null
                            : () => run(() async {
                                await agreementDialog(
                                  context,
                                  repo,
                                  a,
                                  initialCaseId: widget.caseId,
                                );
                              }),
                        child: Text(
                          context.bilingual('اتفاق أتعاب', 'Fee agreement'),
                        ),
                      ),
                      if (repo.canEdit) OutlinedButton(
                        onPressed: busy
                            ? null
                            : () => run(() async {
                                await allocationDialog(context, repo, a);
                              }),
                        child: Text(
                          context.bilingual('تخصيص سداد', 'Allocate payment'),
                        ),
                      ),
                      OutlinedButton(
                        onPressed: busy ? null : () => run(() => statement(a)),
                        child: Text(
                          context.bilingual('كشف حساب PDF', 'PDF statement'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            TabBar(
              labelColor: Color(0xff142d55),
              unselectedLabelColor: Color(0xff445671),
              indicator: UnderlineTabIndicator(
                borderSide: BorderSide(width: 3, color: Color(0xff285d99)),
              ),
              isScrollable: true,
              tabs: [
                Tab(text: context.bilingual('الحركات', 'Transactions')),
                Tab(text: context.bilingual('الأقساط', 'Installments')),
                Tab(text: context.bilingual('الاتفاقات', 'Agreements')),
                Tab(text: context.bilingual('التخصيصات', 'Allocations')),
                Tab(text: context.bilingual('الإيصالات', 'Receipts')),
              ],
            ),
            Expanded(
              child: TabBarView(
                children: [
                  _list(
                    a.entries.reversed
                        .map(
                          (e) => Card(
                            child: ListTile(
                              title: Text(
                                '${financeKindLabel(context, ledgerLabels, e.kind)} — ${moneyText(e.amountMinor)}${e.voidedAt == null ? '' : ' — ملغاة'}',
                              ),
                              subtitle: Text(
                                '${e.description}\n${financeDate(e.occurredAt)}${e.voidReason == null ? '' : '\n${e.voidReason}'}',
                              ),
                              trailing: PopupMenuButton<String>(
                                enabled: !busy,
                                onSelected: (action) => run(() async {
                                  if (action == 'history') {
                                    await history(e);
                                  }
                                  if (action == 'edit' && context.mounted) {
                                    await ledgerDialog(
                                      context,
                                      repo,
                                      a,
                                      entry: e,
                                    );
                                  }
                                  if (action == 'receipt') {
                                    await receipt(e);
                                  }
                                  if (action == 'void' && context.mounted) {
                                    await financeReasonDialog(
                                      context,
                                      context.bilingual(
                                        'إلغاء الحركة وإيصالها',
                                        'Void transaction and its receipt',
                                      ),
                                      (reason) => repo.changeLedger(
                                        e.id,
                                        expectedRevision: e.revision,
                                        amountMinor: e.amountMinor,
                                        description: e.description,
                                        occurredAt: e.occurredAt,
                                        paymentMethod: e.paymentMethod,
                                        dueAt: e.dueAt,
                                        reason: reason,
                                        voidEntry: true,
                                      ),
                                    );
                                  }
                                }),
                                itemBuilder: (_) => [
                                  PopupMenuItem(
                                    value: 'history',
                                    child: Text(
                                      context.bilingual(
                                        'سجل التغييرات',
                                        'Change history',
                                      ),
                                    ),
                                  ),
                                  if (repo.canEdit && e.voidedAt == null) ...[
                                    if (e.agreementId == null ||
                                        a.agreements.any(
                                          (g) =>
                                              g.id == e.agreementId &&
                                              g.kind == 'HOURLY',
                                        ))
                                      PopupMenuItem(
                                        value: 'edit',
                                        child: Text(
                                          context.bilingual('تصحيح', 'Correct'),
                                        ),
                                      ),
                                    if (e.agreementId == null ||
                                        a.agreements.any(
                                          (g) =>
                                              g.id == e.agreementId &&
                                              g.kind == 'HOURLY',
                                        ))
                                      PopupMenuItem(
                                        value: 'void',
                                        child: Text(
                                          context.bilingual(
                                            'إلغاء الحركة',
                                            'Void transaction',
                                          ),
                                        ),
                                      ),
                                    if (['PAYMENT', 'REFUND'].contains(e.kind))
                                      PopupMenuItem(
                                        value: 'receipt',
                                        child: Text(
                                          context.bilingual(
                                            'إصدار / عرض الإيصال',
                                            'Issue or view receipt',
                                          ),
                                        ),
                                      ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                        )
                        .toList(),
                    context.bilingual(
                      'لا توجد حركات مالية. أضف اتفاق أتعاب أو دفعة.',
                      'No transactions. Add a fee agreement or payment.',
                    ),
                  ),
                  _list([
                    ListTile(
                      title: Text(
                        context.bilingual(
                          'التذكيرات محلية',
                          'Reminders on this device',
                        ),
                      ),
                      subtitle: Text(
                        context.bilingual(
                          'يظهر التنبيه قبل الاستحقاق حسب الأيام المحددة. لا تُرسل رسائل للموكل تلقائيًا.',
                          'The reminder appears before the due date. The client does not receive automatic messages.',
                        ),
                      ),
                    ),
                    for (final i in a.installments)
                      ListTile(
                        trailing: !repo.canEdit || i.voidedAt != null
                            ? null
                            : IconButton(
                                tooltip: context.bilingual(
                                  'إعادة جدولة القسط',
                                  'Reschedule installment',
                                ),
                                icon: const Icon(Icons.edit_calendar_outlined),
                                onPressed: busy
                                    ? null
                                    : () => run(() async {
                                        await installmentDialog(
                                          context,
                                          repo,
                                          i,
                                        );
                                      }),
                              ),
                        title: Text(
                          '${i.label} — ${moneyText(i.amountMinor)}${i.voidedAt == null ? '' : ' — ملغى'}',
                        ),
                        subtitle: Text(
                          'الاستحقاق ${financeDate(i.dueAt)} — المتبقي ${moneyText(a.installmentRemaining(i))}',
                        ),
                        leading: Icon(
                          i.voidedAt != null || a.installmentRemaining(i) == 0
                              ? Icons.check_circle_outline
                              : DateTime.now().isAfter(
                                  i.dueAt.subtract(
                                    Duration(days: i.reminderDays),
                                  ),
                                )
                              ? Icons.notifications_active
                              : Icons.schedule,
                        ),
                      ),
                  ], context.bilingual('لا توجد أقساط.', 'No installments.')),
                  _list(
                    a.agreements
                        .map(
                          (g) => ListTile(
                            title: Text(
                              '${financeKindLabel(context, agreementLabels, g.kind)} — ${moneyText(g.amountMinor)}${g.kind == 'HOURLY' ? ' / ساعة' : ''}${g.voidedAt == null ? '' : ' — ملغى'}',
                            ),
                            subtitle: Text(g.terms),
                            trailing: !repo.canEdit || g.voidedAt != null
                                ? null
                                : PopupMenuButton<String>(
                                    enabled: !busy,
                                    onSelected: (value) => run(() async {
                                      if (value == 'hours') {
                                        await accrue(g);
                                      } else {
                                        await financeReasonDialog(
                                          context,
                                          context.bilingual(
                                            'إلغاء الاتفاق وأتعابه وأقساطه',
                                            'Void agreement, fees and installments',
                                          ),
                                          (reason) =>
                                              repo.voidAgreement(g.id, reason),
                                        );
                                      }
                                    }),
                                    itemBuilder: (_) => [
                                      if (g.kind == 'HOURLY')
                                        PopupMenuItem(
                                          value: 'hours',
                                          child: Text(
                                            context.bilingual(
                                              'إثبات عمل',
                                              'Record work',
                                            ),
                                          ),
                                        ),
                                      PopupMenuItem(
                                        value: 'void',
                                        child: Text(
                                          context.bilingual(
                                            'إلغاء لتصحيح الاتفاق',
                                            'Void to correct agreement',
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                          ),
                        )
                        .toList(),
                    context.bilingual(
                      'لا يوجد اتفاق أتعاب.',
                      'No fee agreement.',
                    ),
                  ),
                  _list(
                    a.allocations
                        .map(
                          (allocation) => ListTile(
                            title: Text(
                              '${moneyText(allocation.amountMinor)}${allocation.voidedAt == null ? '' : ' — ملغى'}',
                            ),
                            subtitle: Text(
                              allocation.installmentId == null
                                  ? context.bilingual(
                                      'تخصيص لمستحق',
                                      'Allocation to a charge',
                                    )
                                  : context.bilingual(
                                      'تخصيص لقسط',
                                      'Allocation to an installment',
                                    ),
                            ),
                            trailing: !repo.canEdit || allocation.voidedAt != null
                                ? null
                                : IconButton(
                                    tooltip: context.bilingual(
                                      'إلغاء التخصيص',
                                      'Void allocation',
                                    ),
                                    onPressed: busy
                                        ? null
                                        : () => run(() async {
                                            await financeReasonDialog(
                                              context,
                                              context.bilingual(
                                                'إلغاء تخصيص السداد',
                                                'Void payment allocation',
                                              ),
                                              (reason) => repo.voidAllocation(
                                                allocation.id,
                                                reason,
                                              ),
                                            );
                                          }),
                                    icon: const Icon(Icons.undo),
                                  ),
                          ),
                        )
                        .toList(),
                    context.bilingual(
                      'لا توجد تخصيصات. الدفعة غير المخصصة لا تُسدد قسطًا بعينه.',
                      'No allocations. An unallocated payment is not applied to a specific installment.',
                    ),
                  ),
                  _list(
                    a.receipts
                        .map(
                          (r) => ListTile(
                            title: Text(
                              '${context.bilingual('إيصال رقم', 'Receipt no.')} ${r.number}${r.voidedAt == null ? '' : context.bilingual(' — ملغى', ' — voided')}',
                            ),
                            subtitle: Text(financeDate(r.createdAt)),
                            onTap: busy
                                ? null
                                : () => run(() => previewReceipt(r.number)),
                          ),
                        )
                        .toList(),
                    context.bilingual(
                      'لم تصدر إيصالات. اختر دفعة ثم إصدار إيصال.',
                      'No receipts issued. Choose a payment to issue a receipt.',
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
  Widget _list(List<Widget> children, String empty) => children.isEmpty
      ? Center(child: Text(empty, textAlign: TextAlign.center))
      : ListView(padding: const EdgeInsets.all(12), children: children);
}
