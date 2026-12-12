import 'package:seneb_law/app/settings/appearance_settings.dart';
import 'package:seneb_law/core/validation/input_rules.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter/material.dart';
import 'package:seneb_law/core/money/money.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:seneb_law/app/theme/app_colors.dart';
import 'package:seneb_law/app/theme/app_widgets.dart';
import 'package:seneb_law/core/database/app_repository.dart';
import 'package:seneb_law/core/database/database.dart';
import 'package:seneb_law/features/shared/presentation/async_save_dialog.dart';
import 'package:seneb_law/features/shared/presentation/legacy_treasury_notice.dart';
import '../cubit/case_details_cubit.dart';
import '../cubit/case_details_state.dart';
import '../../../shared/presentation/appointment_picker.dart';

// المكتبات الجديدة
import 'package:file_picker/file_picker.dart';
import 'package:open_filex/open_filex.dart';

class CaseDetailsScreen extends StatefulWidget {
  final CaseWithClient caseWithClient;

  const CaseDetailsScreen({super.key, required this.caseWithClient});

  @override
  State<CaseDetailsScreen> createState() => _CaseDetailsScreenState();
}

class _CaseDetailsScreenState extends State<CaseDetailsScreen> {
  static const _statusLabels = {
    'ACTIVE': 'جارية',
    'CLOSED': 'منتهية',
    'ON_HOLD': 'موقوفة',
    'ARCHIVED': 'مؤرشفة',
  };
  static const _englishStatusLabels = {
    'جارية': 'Active',
    'منتهية': 'Closed',
    'موقوفة': 'On hold',
    'مؤرشفة': 'Archived',
  };

  String _localizedStatus(String label) =>
      context.bilingual(label, _englishStatusLabels[label] ?? label);

  late String _statusLabel;
  String _hearingTime(BuildContext context, SessionEntity hearing) {
    final date = hearing.sessionDate;
    return hearing.timeSpecified || date.hour != 0 || date.minute != 0
        ? TimeOfDay.fromDateTime(date).format(context)
        : context.bilingual('الوقت غير محدد', 'Time not set');
  }
  late DateTime? _appointment = widget.caseWithClient.caseEntity.appointmentAt;

  Future<void> _changeAppointment(ScopedAppRepository repo, {bool clear = false}) async {
    final previous = _appointment;
    final value = clear ? null : await pickAppointment(context, previous);
    if (!mounted || (!clear && value == null)) return;
    try {
      await repo.setCaseAppointment(widget.caseWithClient.caseEntity.id, previous, value);
      if (mounted) setState(() => _appointment = value);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:
          Text(context.bilingual('تعذر حفظ الموعد. أعد فتح القضية.', 'Could not save the appointment. Reopen the case.'))));
      }
    }
  }

  @override
  void initState() {
    super.initState();
    _statusLabel =
        _statusLabels[widget.caseWithClient.caseEntity.statusCode] ??
        widget.caseWithClient.caseEntity.status;
  }

  Future<void> _showAddNoteDialog(
    BuildContext context,
    CaseDetailsCubit cubit,
  ) async {
    final controller = TextEditingController();
    await showAsyncSaveDialog(
      context: context,
      builder: (_) => AsyncSaveDialog(
        title: context.bilingual('إضافة ملاحظة جديدة', 'Add note'),
        content: TextFormField(
          validator: InputRules.requiredText,
          controller: controller,
          maxLines: 3,
          decoration: InputDecoration(
            hintText: context.bilingual(
              'اكتب تفاصيل الملاحظة أو التطورات...',
              'Enter the note or latest developments…',
            ),
            border: OutlineInputBorder(),
          ),
        ),
        validate: () => controller.text.trim().isEmpty
            ? context.bilingual('اكتب الملاحظة أولًا.', 'Enter a note first.')
            : null,
        onSave: () => cubit.addCaseNote(
          widget.caseWithClient.caseEntity.id,
          controller.text.trim(),
        ),
      ),
    );
    controller.dispose();
  }

  Future<void> _showAddPaymentDialog(
    BuildContext context,
    CaseDetailsCubit cubit,
  ) async {
    final amountController = TextEditingController();
    final titleController = TextEditingController(text: 'دفعة أتعاب');
    await showAsyncSaveDialog(
      context: context,
      builder: (_) => AsyncSaveDialog(
        title: context.bilingual('إضافة دفعة أتعاب', 'Add fee payment'),
        saveLabel: context.bilingual('حفظ الدفعة', 'Save payment'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              validator: InputRules.requiredText,
              controller: titleController,
              decoration: InputDecoration(
                labelText: context.bilingual('البيان', 'Description'),
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 16),
            TextFormField(
              validator: (v) => InputRules.amount(v),
              controller: amountController,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                labelText: context.bilingual('المبلغ (ج.م)', 'Amount (EGP)'),
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        validate: () => null,
        onSave: () => cubit.addCasePayment(
          caseId: widget.caseWithClient.caseEntity.id,
          clientId: widget.caseWithClient.client.id,
          title: titleController.text.trim(),
          amount: double.parse(
            Money.parse(amountController.text).toDecimalString(),
          ),
        ),
      ),
    );
    amountController.dispose();
    titleController.dispose();
  }

  Future<void> _pickAndSaveDocument(
    BuildContext context,
    CaseDetailsCubit cubit,
  ) async {
    try {
      final file = await FilePicker.pickFile();
      if (file == null ||
          file.path == null ||
          !context.mounted ||
          cubit.isClosed) {
        return;
      }
      final controller = TextEditingController();
      await showAsyncSaveDialog(
        context: context,
        builder: (_) => AsyncSaveDialog(
          title: context.bilingual('تسمية المستند', 'Name the document'),
          saveLabel: context.bilingual('حفظ في الأرشيف', 'Save to archive'),
          content: TextFormField(
            validator: InputRules.requiredText,
            controller: controller,
            decoration: InputDecoration(
              labelText: context.bilingual(
                'مثال: صورة التوكيل، حافظة مستندات',
                'Examples: power of attorney, document bundle',
              ),
            ),
          ),
          validate: () => controller.text.trim().isEmpty
              ? context.bilingual(
                  'اكتب اسم المستند أولًا.',
                  'Enter a document name first.',
                )
              : null,
          onSave: () => cubit.addDocument(
            caseId: widget.caseWithClient.caseEntity.id,
            title: controller.text.trim(),
            filePath: file.path!,
            fileType: file.extension?.toLowerCase() ?? 'unknown',
          ),
        ),
      );
      controller.dispose();
    } catch (_) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.bilingual(
              'تعذر اختيار المستند. حاول مرة أخرى.',
              'Could not select the document. Try again.',
            ),
          ),
        ),
      );
    }
  }

  Future<void> _showStatusDialog(BuildContext context) async {
    final controller = TextEditingController();
    var code =
        _statusLabels.entries
            .where((entry) => entry.value == _statusLabel)
            .firstOrNull
            ?.key ??
        'ACTIVE';
    final saved = await showAsyncSaveDialog(
      context: context,
      builder: (_) => AsyncSaveDialog(
        title: context.bilingual('تحديث حالة القضية', 'Update case status'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            StatefulBuilder(
              builder: (context, update) => DropdownButtonFormField<String>(
                initialValue: code,
                decoration: InputDecoration(
                  labelText: context.bilingual('حالة القضية', 'Case status'),
                ),
                items: _statusLabels.entries
                    .map(
                      (entry) => DropdownMenuItem(
                        value: entry.key,
                        child: Text(_localizedStatus(entry.value)),
                      ),
                    )
                    .toList(),
                onChanged: (value) {
                  if (value != null) update(() => code = value);
                },
              ),
            ),
            const SizedBox(height: 16),
            TextFormField(
              validator: InputRules.requiredText,
              controller: controller,
              decoration: InputDecoration(
                labelText: context.bilingual(
                  'سبب التغيير',
                  'Reason for change',
                ),
              ),
            ),
          ],
        ),
        validate: () => controller.text.trim().isEmpty
            ? context.bilingual(
                'اكتب سبب التغيير.',
                'Enter a reason for the change.',
              )
            : null,
        onSave: () async {
          await context.read<AppRepository>().updateCaseStatus(
            widget.caseWithClient.caseEntity.id,
            code,
            reason: controller.text.trim(),
          );
          return true;
        },
      ),
    );
    if (saved == true && mounted) {
      setState(() => _statusLabel = _statusLabels[code]!);
    }
    controller.dispose();
  }

  Future<void> _showDecisionDialog(
    BuildContext context,
    CaseDetailsCubit cubit,
    SessionEntity session,
  ) async {
    final decision = TextEditingController(text: session.decision);
    final reason = TextEditingController();
    await showAsyncSaveDialog(
      context: context,
      builder: (_) => AsyncSaveDialog(
        title: context.bilingual(
          'تحديث قرار الجلسة',
          'Update hearing decision',
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: decision,
              maxLines: 3,
              decoration: InputDecoration(
                labelText: context.bilingual('قرار الجلسة', 'Hearing decision'),
              ),
            ),
            const SizedBox(height: 16),
            TextFormField(
              validator: InputRules.requiredText,
              controller: reason,
              decoration: InputDecoration(
                labelText: context.bilingual(
                  'سبب التغيير',
                  'Reason for change',
                ),
              ),
            ),
          ],
        ),
        validate: () => reason.text.trim().isEmpty
            ? context.bilingual(
                'اكتب سبب التغيير.',
                'Enter a reason for the change.',
              )
            : null,
        onSave: () async {
          await context.read<AppRepository>().updateSessionDecision(
            session.id,
            decision.text.trim(),
            reason: reason.text.trim(),
          );
          await cubit.loadCaseDetails(widget.caseWithClient.caseEntity.id);
          return true;
        },
      ),
    );
    decision.dispose();
    reason.dispose();
  }

  Future<void> _openDocument(BuildContext context, String path) async {
    try {
      final resolved = await context.read<AppRepository>().resolveDocumentPath(
        path,
      );
      final result = await OpenFilex.open(resolved);
      if (!context.mounted || result.type == ResultType.done) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.bilingual(
              'تعذر فتح الملف. تحقق من توفره ومن البرنامج المناسب.',
              'Could not open the file. Check that the file and a compatible app are available.',
            ),
          ),
        ),
      );
    } catch (_) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.bilingual(
              'تعذر فتح الملف. تحقق من توفره ثم حاول مرة أخرى.',
              'Could not open the file. Check that it is available and try again.',
            ),
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final repo = context.read<AppRepository>();
    final workspace = repo is ScopedAppRepository ? repo : null;
    final finance = workspace?.canReadFinance ?? true;
    final editable = workspace?.canEdit ?? true;
    return BlocProvider(
      create: (context) =>
          CaseDetailsCubit(repo)
            ..loadCaseDetails(widget.caseWithClient.caseEntity.id),
      child: Builder(
        builder: (context) {
          final cubit = context.read<CaseDetailsCubit>();
          return DefaultTabController(
            length: finance ? 4 : 3,
            child: Scaffold(
              appBar: AppBar(
                title: Text(
                  context.bilingual(
                    'قضية: ${widget.caseWithClient.caseEntity.caseNumber}',
                    'Case: ${widget.caseWithClient.caseEntity.caseNumber}',
                  ),
                ),
                actions: [
                  if (workspace != null && finance)
                    IconButton(
                      tooltip: context.bilingual(
                        'قوالب Word والمستندات',
                        'Word templates and documents',
                      ),
                      icon: const Icon(Icons.description_outlined),
                      onPressed: () => context.push(
                        '/templates?client=${Uri.encodeComponent(widget.caseWithClient.client.id)}&case=${Uri.encodeComponent(widget.caseWithClient.caseEntity.id)}',
                      ),
                    ),
                  if (workspace != null && workspace.canEdit) ...[
                    IconButton(
                      tooltip: context.bilingual(
                        'إرسال تقرير للموكل',
                        'Send client report',
                      ),
                      icon: const Icon(Icons.send_outlined),
                      onPressed: () => context.push(
                        '/case/${Uri.encodeComponent(widget.caseWithClient.caseEntity.id)}/report',
                      ),
                    ),
                    IconButton(
                      tooltip: context.bilingual(
                        'التقارير وسجل المشاركة',
                        'Reports and sharing history',
                      ),
                      icon: const Icon(Icons.history),
                      onPressed: () => context.push(
                        '/case/${Uri.encodeComponent(widget.caseWithClient.caseEntity.id)}/reports',
                      ),
                    ),
                  ],
                  if (workspace != null && finance)
                    IconButton(
                      tooltip: context.bilingual(
                        'حساب الموكل والأتعاب',
                        'Client account and fees',
                      ),
                      icon: const Icon(Icons.account_balance_wallet_outlined),
                      onPressed: () => context.push(
                        '/client/${widget.caseWithClient.client.id}/account?case=${widget.caseWithClient.caseEntity.id}',
                      ),
                    ),
                  if (workspace != null)
                    IconButton(
                      tooltip: context.bilingual(
                        'إدارة الإسناد',
                        'Manage assignments',
                      ),
                      icon: const Icon(Icons.groups_outlined),
                      onPressed: () => context.push(
                        '/case/${Uri.encodeComponent(widget.caseWithClient.caseEntity.id)}/assignments',
                      ),
                    ),
                  if (workspace != null)
                    IconButton(
                      tooltip: context.bilingual(
                        'ملف الموكل',
                        'Client profile',
                      ),
                      icon: const Icon(Icons.person_outline),
                      onPressed: () => context.push(
                        '/client/${Uri.encodeComponent(widget.caseWithClient.client.id)}',
                      ),
                    ),
                ],
              ),
              body: Padding(
                padding: const EdgeInsets.all(12.0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AppCard(
                      child: Row(
                        children: [
                          CircleAvatar(
                            radius: 26,
                            backgroundColor: AppColors.primaryNavy.withValues(
                              alpha: 0.08,
                            ),
                            child: const Icon(
                              Icons.gavel,
                              color: AppColors.primaryNavy,
                              size: 28,
                            ),
                          ),
                          const SizedBox(width: 16),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 6,
                                  children: [
                                    Text(
                                      context.bilingual(
                                        'الموكل: ${widget.caseWithClient.client.name}',
                                        'Client: ${widget.caseWithClient.client.name}',
                                      ),
                                      style: TextStyle(
                                        fontSize: 18,
                                        fontWeight: FontWeight.bold,
                                        color: Theme.of(
                                          context,
                                        ).colorScheme.onSurface,
                                      ),
                                    ),
                                    AppStatusBadge(
                                      label: _localizedStatus(_statusLabel),
                                      color:
                                          _statusLabel == 'جارية' ||
                                              _statusLabel == 'ACTIVE'
                                          ? AppColors.success
                                          : _statusLabel == 'موقوفة' ||
                                                _statusLabel == 'ON_HOLD'
                                          ? AppColors.warning
                                          : Theme.of(
                                              context,
                                            ).colorScheme.onSurfaceVariant,
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  context.bilingual(
                                    'الخصم: ${widget.caseWithClient.caseEntity.opponentName ?? "غير مسجل"}',
                                    'Opposing party: ${widget.caseWithClient.caseEntity.opponentName ?? "Not recorded"}',
                                  ),
                                  style: TextStyle(
                                    fontSize: 14,
                                    color: Theme.of(
                                      context,
                                    ).colorScheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (editable) ...[
                            const SizedBox(width: 12),
                            if (MediaQuery.sizeOf(context).width < 600)
                              IconButton(
                                tooltip: context.bilingual(
                                  'تحديث الحالة',
                                  'Update status',
                                ),
                                onPressed: () => _showStatusDialog(context),
                                icon: const Icon(Icons.edit_outlined),
                              )
                            else
                              OutlinedButton.icon(
                                onPressed: () => _showStatusDialog(context),
                                icon: const Icon(Icons.edit_outlined, size: 16),
                                label: Text(
                                  context.bilingual(
                                    'تحديث الحالة',
                                    'Update status',
                                  ),
                                ),
                                style: OutlinedButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 8,
                                  ),
                                ),
                              ),
                          ],
                        ],
                      ),
                    ),
                    ListTile(
                      leading: const Icon(Icons.event),
                      title: Text(context.bilingual('موعد القضية', 'Case appointment')),
                      subtitle: Text(_appointment == null ? context.bilingual('غير محدد', 'Not set') : appointmentLabel(context, _appointment!)),
                      onTap: editable && workspace != null ? () => _changeAppointment(workspace) : null,
                      trailing: editable && workspace != null && _appointment != null ? IconButton(
                        tooltip: context.bilingual('مسح الموعد', 'Clear appointment'), icon: const Icon(Icons.clear),
                        onPressed: () => _changeAppointment(workspace, clear: true)) : null,
                    ),
                    Expanded(
                      child: BlocBuilder<CaseDetailsCubit, CaseDetailsState>(
                        builder: (context, state) {
                          if (state is CaseDetailsLoading) {
                            return const Center(
                              child: CircularProgressIndicator(),
                            );
                          }
                          if (state is CaseDetailsError) {
                            return Center(
                              child: Text(
                                context.bilingual(
                                  'خطأ: ${state.message}',
                                  'Error: ${state.message}',
                                ),
                              ),
                            );
                          }
                          if (state is CaseDetailsLoaded) {
                            final totalPaid = state.transactions
                                .where((item) => item.type == 'INCOME')
                                .fold(0.0, (sum, item) => sum + item.amount);

                            return Column(
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 4,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: const Color(
                                      0xFFE2E8F0,
                                    ).withValues(alpha: 0.6),
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: TabBar(
                                    isScrollable: true,
                                    tabAlignment: TabAlignment.start,
                                    padding: EdgeInsets.zero,
                                    indicatorSize: TabBarIndicatorSize.tab,
                                    indicator: BoxDecoration(
                                      color: AppColors.primaryNavy,
                                      borderRadius: BorderRadius.circular(8),
                                      boxShadow: const [
                                        BoxShadow(
                                          color: Color(0x14000000),
                                          blurRadius: 4,
                                          offset: Offset(0, 1),
                                        ),
                                      ],
                                    ),
                                    labelColor: Colors.white,
                                    unselectedLabelColor: Theme.of(
                                      context,
                                    ).colorScheme.onSurface,
                                    labelStyle: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                      fontSize: 13,
                                    ),
                                    unselectedLabelStyle: const TextStyle(
                                      fontWeight: FontWeight.w500,
                                      fontSize: 13,
                                    ),
                                    dividerColor: Colors.transparent,
                                    tabs: [
                                      Tab(
                                        height: 36,
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Icon(Icons.note_outlined, size: 16),
                                            SizedBox(width: 6),
                                            Text(
                                              context.bilingual(
                                                'الملاحظات',
                                                'Notes',
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      Tab(
                                        height: 36,
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Icon(
                                              Icons.calendar_month_outlined,
                                              size: 16,
                                            ),
                                            SizedBox(width: 6),
                                            Text(
                                              context.bilingual(
                                                'الجلسات',
                                                'Hearings',
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      if (finance)
                                        Tab(
                                          height: 36,
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Icon(
                                                Icons.attach_money,
                                                size: 16,
                                              ),
                                              SizedBox(width: 6),
                                              Text(
                                                context.bilingual(
                                                  'الماليات',
                                                  'Finances',
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      Tab(
                                        height: 36,
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Icon(
                                              Icons.folder_outlined,
                                              size: 16,
                                            ),
                                            SizedBox(width: 6),
                                            Text(
                                              context.bilingual(
                                                'الأرشيف',
                                                'Archive',
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Expanded(
                                  child: TabBarView(
                                    children: [
                                      // 1. الملاحظات
                                      state.notes.isEmpty
                                          ? Center(
                                              child: Text(
                                                context.bilingual(
                                                  'لا توجد ملاحظات.',
                                                  'No notes.',
                                                ),
                                              ),
                                            )
                                          : ListView.builder(
                                              itemCount: state.notes.length,
                                              itemBuilder: (c, i) => Card(
                                                child: ListTile(
                                                  title: Text(
                                                    state.notes[i].content,
                                                  ),
                                                  subtitle: Text(
                                                    '${state.notes[i].createdAt.year}-${state.notes[i].createdAt.month}-${state.notes[i].createdAt.day}',
                                                  ),
                                                ),
                                              ),
                                            ),
                                      // 2. الجلسات
                                      state.sessions.isEmpty
                                          ? Center(
                                              child: Text(
                                                context.bilingual(
                                                  'لا توجد جلسات.',
                                                  'No hearings.',
                                                ),
                                              ),
                                            )
                                          : ListView.builder(
                                              itemCount: state.sessions.length,
                                              itemBuilder: (c, i) => Card(
                                                child: ListTile(
                                                  leading: const Icon(
                                                    Icons.event_available,
                                                  ),
                                                  onTap: !editable || workspace == null ? null : () async {
                                                    final hearing = state.sessions[i];
                                                    final value = await pickAppointment(context, hearing.sessionDate);
                                                    if (value == null || !context.mounted) return;
                                                    try {
                                                      await workspace.setHearingAppointment(hearing, value);
                                                      if (!cubit.isClosed) await cubit.loadCaseDetails(hearing.caseId);
                                                    } catch (_) {
                                                      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.bilingual('تعذر تعديل موعد الجلسة.', 'Could not update hearing time.'))));
                                                    }
                                                  },
                                                  title: Text(
                                                    context.bilingual(
                                                      'المحكمة: ${state.sessions[i].courtLocation} · ${_hearingTime(context, state.sessions[i])}',
                                                      'Court: ${state.sessions[i].courtLocation} · ${_hearingTime(context, state.sessions[i])}',
                                                    ),
                                                  ),
                                                  subtitle: Text(
                                                    context.bilingual('${state.sessions[i].sessionDate.year}-${state.sessions[i].sessionDate.month}-${state.sessions[i].sessionDate.day}\nالدائرة: ${state.sessions[i].circleNumber ?? "غير مسجلة"}\nالقرار: ${state.sessions[i].decision ?? "غير مسجل"}', '${state.sessions[i].sessionDate.year}-${state.sessions[i].sessionDate.month}-${state.sessions[i].sessionDate.day}\nChamber: ${state.sessions[i].circleNumber ?? "Not recorded"}\nDecision: ${state.sessions[i].decision ?? "Not recorded"}'),
                                                  ),
                                                  trailing: !editable
                                                      ? null
                                                      : IconButton(
                                                          tooltip: context.bilingual(
                                                            'تحديث قرار الجلسة',
                                                            'Update hearing decision',
                                                          ),
                                                          icon: const Icon(
                                                            Icons.edit_outlined,
                                                          ),
                                                          onPressed: () =>
                                                              _showDecisionDialog(
                                                                context,
                                                                cubit,
                                                                state
                                                                    .sessions[i],
                                                              ),
                                                        ),
                                                ),
                                              ),
                                            ),
                                      // 3. الماليات
                                      if (finance)
                                        Column(
                                          children: [
                                            if (!repo.canPostLegacyTransactions)
                                              const LegacyTreasuryNotice(),
                                            Padding(
                                              padding: const EdgeInsets.all(
                                                8.0,
                                              ),
                                              child: Wrap(
                                                spacing: 12,
                                                runSpacing: 8,
                                                crossAxisAlignment:
                                                    WrapCrossAlignment.center,
                                                children: [
                                                  Text(
                                                    repo.canPostLegacyTransactions
                                                        ? context.bilingual(
                                                            'إجمالي المدفوع: $totalPaid ج.م',
                                                            'Total paid: EGP $totalPaid',
                                                          )
                                                        : context.bilingual(
                                                            'إجمالي المقبوضات القديمة: $totalPaid ج.م',
                                                            'Total legacy receipts: EGP $totalPaid',
                                                          ),
                                                    style: const TextStyle(
                                                      fontSize: 16,
                                                      fontWeight:
                                                          FontWeight.bold,
                                                      color: Colors.green,
                                                    ),
                                                  ),
                                                  ElevatedButton.icon(
                                                    onPressed:
                                                        !repo
                                                            .canPostLegacyTransactions
                                                        ? null
                                                        : () =>
                                                              _showAddPaymentDialog(
                                                                context,
                                                                cubit,
                                                              ),
                                                    icon: const Icon(Icons.add),
                                                    label: Text(
                                                      context.bilingual(
                                                        'دفعة جديدة',
                                                        'New payment',
                                                      ),
                                                    ),
                                                    style:
                                                        ElevatedButton.styleFrom(
                                                          backgroundColor:
                                                              Colors.green,
                                                          foregroundColor:
                                                              Colors.white,
                                                        ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                            const Divider(),
                                            Expanded(
                                              child: state.transactions.isEmpty
                                                  ? Center(
                                                      child: Text(
                                                        context.bilingual(
                                                          'لم يتم تسجيل أي دفعات.',
                                                          'No payments recorded.',
                                                        ),
                                                      ),
                                                    )
                                                  : ListView.builder(
                                                      itemCount: state
                                                          .transactions
                                                          .length,
                                                      itemBuilder: (c, i) {
                                                        final transaction = state
                                                            .transactions[i];
                                                        final isIncome =
                                                            transaction.type ==
                                                            'INCOME';
                                                        final color = isIncome
                                                            ? Colors.green
                                                            : Colors.red;
                                                        return Card(
                                                          child: ListTile(
                                                            leading: Icon(
                                                              Icons
                                                                  .monetization_on,
                                                              color: color,
                                                            ),
                                                            title: Text(
                                                              transaction.title,
                                                            ),
                                                            subtitle: Text(
                                                              '${transaction.transactionDate.year}-${transaction.transactionDate.month}-${transaction.transactionDate.day}',
                                                            ),
                                                            trailing: Text(
                                                              '${isIncome ? '+' : '-'}${transaction.amount} ج.م',
                                                              style: TextStyle(
                                                                fontWeight:
                                                                    FontWeight
                                                                        .bold,
                                                                color: color,
                                                                fontSize: 16,
                                                              ),
                                                            ),
                                                          ),
                                                        );
                                                      },
                                                    ),
                                            ),
                                          ],
                                        ),
                                      // 4. الأرشيف (الجديد)
                                      Column(
                                        children: [
                                          Padding(
                                            padding: const EdgeInsets.all(8.0),
                                            child: ElevatedButton.icon(
                                              onPressed: () =>
                                                  _pickAndSaveDocument(
                                                    context,
                                                    cubit,
                                                  ),
                                              icon: const Icon(
                                                Icons.upload_file,
                                              ),
                                              label: Text(
                                                context.bilingual(
                                                  'رفع مستند جديد',
                                                  'Upload document',
                                                ),
                                              ),
                                              style: ElevatedButton.styleFrom(
                                                backgroundColor: const Color(
                                                  0xFF2E49A0,
                                                ),
                                                foregroundColor: Colors.white,
                                              ),
                                            ),
                                          ),
                                          Expanded(
                                            child: state.documents.isEmpty
                                                ? Center(
                                                    child: Text(
                                                      context.bilingual(
                                                        'الأرشيف فارغ. قم برفع المستندات والتوكيلات.',
                                                        'The archive is empty. Upload documents and powers of attorney.',
                                                      ),
                                                    ),
                                                  )
                                                : ListView.builder(
                                                    itemCount:
                                                        state.documents.length,
                                                    itemBuilder: (context, index) {
                                                      final doc = state
                                                          .documents[index];
                                                      return Card(
                                                        child: ListTile(
                                                          leading: Icon(
                                                            doc.fileType ==
                                                                    'pdf'
                                                                ? Icons
                                                                      .picture_as_pdf
                                                                : Icons.image,
                                                            color:
                                                                doc.fileType ==
                                                                    'pdf'
                                                                ? Colors.red
                                                                : Colors.blue,
                                                            size: 32,
                                                          ),
                                                          title: Text(
                                                            doc.title,
                                                            style:
                                                                const TextStyle(
                                                                  fontWeight:
                                                                      FontWeight
                                                                          .bold,
                                                                ),
                                                          ),
                                                          subtitle: Text(
                                                            context.bilingual(
                                                              'تاريخ الرفع: ${doc.uploadedAt.year}-${doc.uploadedAt.month}-${doc.uploadedAt.day}',
                                                              'Uploaded: ${doc.uploadedAt.year}-${doc.uploadedAt.month}-${doc.uploadedAt.day}',
                                                            ),
                                                          ),
                                                          trailing: IconButton(
                                                            icon: const Icon(
                                                              Icons.open_in_new,
                                                              color:
                                                                  Colors.grey,
                                                            ),
                                                            tooltip: context
                                                                .bilingual(
                                                                  'فتح الملف',
                                                                  'Open file',
                                                                ),
                                                            onPressed: () =>
                                                                _openDocument(
                                                                  context,
                                                                  doc.filePath,
                                                                ),
                                                          ),
                                                        ),
                                                      );
                                                    },
                                                  ),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            );
                          }
                          return const SizedBox.shrink();
                        },
                      ),
                    ),
                  ],
                ),
              ),
              floatingActionButton: !editable
                  ? null
                  : FloatingActionButton.extended(
                      onPressed: () => _showAddNoteDialog(context, cubit),
                      icon: const Icon(Icons.add_comment),
                      label: Text(context.bilingual('ملاحظة', 'Note')),
                    ),
            ),
          );
        },
      ),
    );
  }
}
