import 'package:seneb_law/app/settings/appearance_settings.dart';
import 'package:seneb_law/core/validation/input_rules.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:open_filex/open_filex.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../core/database/app_repository.dart';
import '../../../../core/database/database.dart';
import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_widgets.dart';
import '../../../search/data/arabic_search.dart';
import '../../../shared/presentation/async_save_dialog.dart';
import '../../../shared/presentation/workspace_load.dart';
import '../../domain/client_profile.dart';

class ClientProfileScreen extends StatefulWidget {
  const ClientProfileScreen({super.key, required this.id});
  final String id;
  @override
  State<ClientProfileScreen> createState() => _ClientProfileScreenState();
}

class _ClientProfileScreenState extends State<ClientProfileScreen> {
  ScopedAppRepository get _repo =>
      context.read<AppRepository>() as ScopedAppRepository;
  late Future<ClientProfile> _data = _repo.clientProfile(widget.id);
  void _refresh() => setState(() => _data = _repo.clientProfile(widget.id));
  String _date(DateTime value) =>
      DateFormat('dd/MM/yyyy', 'en').format(value.toLocal());

  static const _consents = {
    'UNKNOWN': 'لم تُسجل الموافقة',
    'GRANTED': 'وافق الموكل',
    'WITHDRAWN': 'سحب الموكل الموافقة',
  };

  Map<String, (String, String?)> _fields(ClientEntity c) => {
    'phone': (context.bilingual('الهاتف الأساسي', 'Primary phone'), c.phone),
    'phoneSecondary': (
      context.bilingual('الهاتف الثاني', 'Secondary phone'),
      c.phoneSecondary,
    ),
    'whatsappNumber': (
      context.bilingual('رقم واتساب', 'WhatsApp number'),
      c.whatsappNumber,
    ),
    'nationalId': (
      context.bilingual('الرقم القومي', 'National ID'),
      c.nationalId,
    ),
    'address': (context.bilingual('العنوان', 'Address'), c.address),
    'email': (context.bilingual('البريد الإلكتروني', 'Email'), c.email),
    'occupation': (context.bilingual('المهنة', 'Occupation'), c.occupation),
    'referralSource': (
      context.bilingual('مصدر الإحالة', 'Referral source'),
      c.referralSource,
    ),
    'notes': (context.bilingual('ملاحظات داخلية', 'Internal notes'), c.notes),
  };

  Future<void> _edit(ClientEntity client) async {
    final name = TextEditingController(text: client.name);
    final source = TextEditingController(text: client.consentSource);
    final fields = _fields(client);
    final controllers = fields.map(
      (key, field) => MapEntry(key, TextEditingController(text: field.$2)),
    );
    var consent = client.whatsappConsentStatus;
    try {
      final saved = await showAsyncSaveDialog(
        context: context,
        builder: (_) => AsyncSaveDialog(
          title: context.bilingual(
            'تعديل بيانات الموكل',
            'Edit client details',
          ),
          errorMessage: workspaceError,
          content: StatefulBuilder(
            builder: (context, update) => SizedBox(
              width: 520,
              child: Column(
                children: [
                  TextFormField(
                    validator: InputRules.name,
                    controller: name,
                    decoration: InputDecoration(
                      labelText: context.bilingual('اسم الموكل', 'Client name'),
                    ),
                  ),
                  for (final entry in fields.entries)
                    TextFormField(
                      validator: switch (entry.key) {
                        'phone' || 'phoneSecondary' => InputRules.phone,
                        'whatsappNumber' => InputRules.whatsapp,
                        'email' => InputRules.email,
                        'nationalId' => InputRules.nationalId,
                        _ => null,
                      },
                      controller: controllers[entry.key],
                      decoration: InputDecoration(labelText: entry.value.$1),
                      textDirection:
                          [
                            'phone',
                            'phoneSecondary',
                            'whatsappNumber',
                            'nationalId',
                            'email',
                          ].contains(entry.key)
                          ? TextDirection.ltr
                          : null,
                      maxLines: entry.key == 'notes' ? 3 : 1,
                    ),
                  DropdownButtonFormField<String>(
                    initialValue: consent,
                    decoration: InputDecoration(
                      labelText: context.bilingual(
                        'الموافقة على التواصل عبر واتساب',
                        'Consent to WhatsApp contact',
                      ),
                    ),
                    items: [
                      for (final entry in _consents.entries)
                        if (entry.key != 'UNKNOWN' ||
                            client.whatsappConsentStatus == 'UNKNOWN')
                          DropdownMenuItem(
                            value: entry.key,
                            child: Text(entry.value),
                          ),
                    ],
                    onChanged: (value) => update(() {
                      if (consent != value) source.clear();
                      consent = value!;
                    }),
                  ),
                  if (consent != 'UNKNOWN')
                    TextFormField(
                      validator: InputRules.requiredText,
                      controller: source,
                      decoration: InputDecoration(
                        labelText: context.bilingual(
                          'مصدر الموافقة أو سحبها',
                          'Source of consent or withdrawal',
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          validate: () => name.text.trim().isEmpty
              ? context.bilingual('أدخل اسم الموكل.', 'Enter the client name.')
              : consent != 'UNKNOWN' && source.text.trim().isEmpty
              ? context.bilingual(
                  'أدخل مصدر الموافقة أو سحبها.',
                  'Enter the source of consent or withdrawal.',
                )
              : null,
          onSave: () async {
            await _repo.saveClientProfile(
              client.id,
              ClientEdit(
                name.text,
                controllers.map(
                  (key, controller) => MapEntry(key, controller.text),
                ),
                consent: consent,
                consentSource: source.text,
              ),
            );
            return true;
          },
        ),
      );
      if (mounted && saved == true) _refresh();
    } finally {
      for (final controller in [name, source, ...controllers.values]) {
        controller.dispose();
      }
    }
  }

  Future<void> _archive(ClientEntity client) async {
    final saved = await showAsyncSaveDialog(
      context: context,
      builder: (_) => AsyncSaveDialog(
        title: client.isArchived
            ? context.bilingual('استعادة الموكل', 'Restore client')
            : context.bilingual('أرشفة الموكل', 'Archive client'),
        content: Text(
          client.isArchived
              ? context.bilingual(
                  'سيظهر الموكل في القوائم النشطة.',
                  'The client will appear in active lists.',
                )
              : context.bilingual(
                  'سيظهر الموكل في نتائج البحث عند اختيار المؤرشفين. تبقى سجلاته محفوظة.',
                  'The client will appear in archived search results. Their records are kept.',
                ),
        ),
        validate: () => null,
        errorMessage: workspaceError,
        onSave: () async {
          await _repo.setArchived(client.id, !client.isArchived);
          return true;
        },
      ),
    );
    if (mounted && saved == true) _refresh();
  }

  Future<void> _contact(ClientEntity client, {required bool whatsapp}) async {
    final raw = whatsapp ? client.whatsappNumber : client.phone;
    if (raw == null || raw.trim().isEmpty) return;
    final local = normalizeEgyptianPhone(raw);
    final intl = local.length == 11 && local.startsWith('01')
        ? '20${local.substring(1)}'
        : local;
    if (whatsapp &&
        (client.whatsappConsentStatus != 'GRANTED' ||
            !(RegExp(r'^20[0-9]{10}$').hasMatch(intl) ||
                (raw.startsWith('+') &&
                    intl.length >= 8 &&
                    intl.length <= 15)))) {
      _message(
        context.bilingual(
          'راجع صيغة رقم واتساب الدولي والموافقة المسجلة.',
          'Check the international WhatsApp number and recorded consent.',
        ),
      );
      return;
    }
    final uri = whatsapp
        ? Uri.https('wa.me', '/$intl')
        : Uri(scheme: 'tel', path: raw.trim());
    try {
      if (await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
    } catch (_) {
      // يوفر نسخ الرقم مسارًا يدويًا على الأجهزة دون تطبيق اتصال.
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          context.bilingual(
            'تعذر فتح تطبيق التواصل.',
            'Could not open the contact app.',
          ),
        ),
        action: SnackBarAction(
          label: context.bilingual('نسخ الرقم', 'Copy number'),
          onPressed: () => Clipboard.setData(ClipboardData(text: raw)),
        ),
      ),
    );
  }

  void _message(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<void> _open(CaseDocumentEntity doc) async {
    try {
      final path = await _repo.resolveDocumentPath(doc.filePath);
      if (!mounted) return;
      final result = await OpenFilex.open(path);
      if (mounted && result.type != ResultType.done) {
        _message(
          context.bilingual('تعذر فتح الملف.', 'Could not open the file.'),
        );
      }
    } catch (_) {
      if (mounted) {
        _message(
          context.bilingual(
            'الملف غير متاح أو خارج نطاق صلاحياتك.',
            'The file is unavailable or you do not have access.',
          ),
        );
      }
    }
  }

  Widget _list(List<Widget> children, String empty) => children.isEmpty
      ? Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: AppEmptyState(
              icon: Icons.folder_open_outlined,
              title: empty,
            ),
          ),
        )
      : ListView(padding: const EdgeInsets.all(16), children: children);

  Future<void> _navigate(String location) async {
    await context.push(location);
    if (mounted) _refresh();
  }

  @override
  Widget build(BuildContext context) =>
      WorkspaceLoad(future: _data, retry: _refresh, buildData: _buildProfile);

  Widget _buildProfile(ClientProfile data) {
    final client = data.client;
    final id = Uri.encodeComponent(client.id);
    final editable = data.fullAccess && _repo.canEdit && !client.isArchived;
    final timeline = <(DateTime, String, String)>[
      for (final session in data.sessions)
        (
          session.sessionDate,
          context.bilingual(
            'جلسة: ${session.courtLocation}',
            'Hearing: ${session.courtLocation}',
          ),
          [
            if (session.circleNumber != null)
              context.bilingual(
                'الدائرة ${session.circleNumber}',
                'Chamber ${session.circleNumber}',
              ),
            session.decision ??
                context.bilingual('القرار غير مسجل', 'No decision recorded'),
          ].join(' · '),
        ),
      for (final note in data.notes)
        (
          note.createdAt,
          context.bilingual('ملاحظة داخلية', 'Internal note'),
          note.content,
        ),
    ]..sort((a, b) => b.$1.compareTo(a.$1));
    final tabs = <(String, Widget)>[
      (
        context.bilingual('القضايا', 'Cases'),
        _list(
          [
            for (final c in data.cases)
              Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  leading: CircleAvatar(
                    backgroundColor: AppColors.primaryNavy.withValues(
                      alpha: 0.08,
                    ),
                    child: const Icon(
                      Icons.gavel,
                      color: AppColors.primaryNavy,
                    ),
                  ),
                  title: Text(
                    c.caseNumber,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  subtitle: Text(
                    c.opponentName != null
                        ? context.bilingual(
                            'الخصم: ${c.opponentName}',
                            'Opposing party: ${c.opponentName}',
                          )
                        : context.bilingual(
                            'الخصم غير مسجل',
                            'Opposing party not recorded',
                          ),
                  ),
                  trailing: AppStatusBadge(
                    label: c.status,
                    color: c.status == 'جارية' || c.status == 'ACTIVE'
                        ? AppColors.success
                        : c.status == 'موقوفة' || c.status == 'ON_HOLD'
                        ? AppColors.warning
                        : Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                  onTap: () => _navigate('/case/${Uri.encodeComponent(c.id)}'),
                ),
              ),
          ],
          context.bilingual(
            'لا توجد قضايا متاحة لهذا الموكل.',
            'No cases available for this client.',
          ),
        ),
      ),
      if (_repo.canReadFinance)
        (
          context.bilingual('التقارير', 'Reports'),
          _list(
            [
              ListTile(
                leading: const Icon(Icons.history),
                title: Text(
                  context.bilingual(
                    'التقارير وسجل المشاركة',
                    'Reports and sharing history',
                  ),
                ),
                onTap: () => _navigate('/client/$id/reports'),
              ),
              for (final c in data.cases)
                ListTile(
                  leading: const Icon(Icons.send_outlined),
                  title: Text(
                    context.bilingual(
                      'إرسال تقرير — ${c.caseNumber}',
                      'Send report — ${c.caseNumber}',
                    ),
                  ),
                  onTap: () =>
                      _navigate('/case/${Uri.encodeComponent(c.id)}/report'),
                ),
            ],
            context.bilingual(
              'لا توجد قضايا لإعداد تقرير.',
              'No cases available to report on.',
            ),
          ),
        ),
      if (data.fullAccess)
        (
          context.bilingual('البيانات', 'Details'),
          _list(
            [
              for (final entry in _fields(client).entries)
                ListTile(
                  title: Text(entry.value.$1),
                  subtitle: Text(
                    entry.key == 'nationalId' && client.nationalId != null
                        ? '•••• ${client.nationalId!.length > 4 ? client.nationalId!.substring(client.nationalId!.length - 4) : client.nationalId}'
                        : entry.value.$2 ??
                              context.bilingual('غير مسجل', 'Not recorded'),
                    textDirection:
                        [
                              'phone',
                              'phoneSecondary',
                              'whatsappNumber',
                              'nationalId',
                              'email',
                            ].contains(entry.key) &&
                            entry.value.$2 != null
                        ? TextDirection.ltr
                        : null,
                  ),
                ),
              ListTile(
                title: Text(
                  context.bilingual(
                    'الموافقة على التواصل عبر واتساب',
                    'Consent to WhatsApp contact',
                  ),
                ),
                subtitle: Text(
                  [
                    _consents[client.whatsappConsentStatus] ??
                        _consents['UNKNOWN']!,
                    if (client.consentSource != null) client.consentSource!,
                    if (client.consentRecordedAt != null)
                      _date(client.consentRecordedAt!),
                  ].join(' · '),
                ),
              ),
            ],
            context.bilingual(
              'لا توجد بيانات إضافية.',
              'No additional details.',
            ),
          ),
        ),
      (
        context.bilingual('التطورات', 'Updates'),
        _list(
          [
            for (final item in timeline)
              ListTile(
                title: Text(item.$2),
                subtitle: Text('${_date(item.$1)}\n${item.$3}'),
              ),
          ],
          context.bilingual(
            'لا توجد جلسات أو ملاحظات مسجلة.',
            'No hearings or notes recorded.',
          ),
        ),
      ),
      (
        context.bilingual('المستندات', 'Documents'),
        _list(
          [
            if (data.fullAccess && _repo.canReadFinance) ...[
              if (_repo.canEdit) ListTile(
                title: Text(
                  context.bilingual(
                    'إنشاء مستند من قالب Word',
                    'Create document from Word template',
                  ),
                ),
                leading: const Icon(Icons.note_add_outlined),
                onTap: () =>
                    _navigate('/templates?client=${Uri.encodeComponent(id)}'),
              ),
              ListTile(
                title: Text(
                  context.bilingual('المستندات المولدة', 'Generated documents'),
                ),
                leading: const Icon(Icons.folder_open),
                onTap: () => _navigate(
                  '/client/${Uri.encodeComponent(id)}/word-documents',
                ),
              ),
            ],
            for (final d in data.documents)
              ListTile(
                leading: const Icon(Icons.description_outlined),
                title: Text(d.title),
                subtitle: Text(
                  d.storageStatus == 'AVAILABLE'
                      ? _date(d.uploadedAt)
                      : context.bilingual('الملف غير متاح', 'File unavailable'),
                ),
                onTap: d.storageStatus == 'AVAILABLE' ? () => _open(d) : null,
              ),
          ],
          context.bilingual(
            'لا توجد مستندات محفوظة لهذا الموكل.',
            'No saved documents for this client.',
          ),
        ),
      ),
      if (data.fullAccess)
        (
          context.bilingual('المحامون', 'Lawyers'),
          _list(
            [
              ListTile(
                leading: const Icon(Icons.groups_outlined),
                title: Text(
                  context.bilingual(
                    'عرض سجل الإسناد',
                    'View assignment history',
                  ),
                ),
                onTap: () => _navigate('/client/$id/assignments'),
              ),
              for (final a in data.assignments.where((a) => a.endedAt == null))
                ListTile(
                  title: Text(a.name),
                  subtitle: Text(
                    context.bilingual('مسؤول عن الموكل', 'Assigned to client'),
                  ),
                ),
            ],
            context.bilingual(
              'لا توجد إسنادات مسجلة.',
              'No assignments recorded.',
            ),
          ),
        ),
      if (data.history != null)
        (
          context.bilingual('الحركات القديمة', 'Legacy transactions'),
          _list(
            [
              ListTile(
                title: Text(
                  context.bilingual(
                    'سجل تاريخي للعرض فقط',
                    'Read-only historical log',
                  ),
                ),
                subtitle: Text(
                  context.bilingual(
                    'الحركات المعروضة لا تمثل رصيد الموكل.',
                    'These transactions do not represent the client balance.',
                  ),
                ),
              ),
              if (data.history!.isEmpty)
                ListTile(
                  title: Text(
                    context.bilingual(
                      'لا توجد حركات قديمة مرتبطة بهذا الموكل.',
                      'No legacy transactions for this client.',
                    ),
                  ),
                ),
              for (final t in data.history!)
                ListTile(
                  title: Text(t.title),
                  subtitle: Text(_date(t.transactionDate)),
                  trailing: Text('${t.amount} ج.م'),
                ),
            ],
            context.bilingual(
              'لا توجد حركات مسجلة.',
              'No transactions recorded.',
            ),
          ),
        ),
    ];
    return DefaultTabController(
      length: tabs.length,
      child: Scaffold(
        appBar: AppBar(
          title: Text(client.name),
          actions: [
            if (editable)
              IconButton(
                tooltip: context.bilingual('تعديل البيانات', 'Edit details'),
                onPressed: () => _edit(client),
                icon: const Icon(Icons.edit_outlined),
              ),
            if (_repo.isOwner && _repo.canEdit)
              IconButton(
                tooltip: client.isArchived
                    ? context.bilingual('استعادة الموكل', 'Restore client')
                    : context.bilingual('أرشفة الموكل', 'Archive client'),
                onPressed: () => _archive(client),
                icon: Icon(
                  client.isArchived
                      ? Icons.unarchive_outlined
                      : Icons.archive_outlined,
                ),
              ),
          ],
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(52),
            child: Container(
              color: Theme.of(context).colorScheme.surfaceContainerLow,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              alignment: AlignmentDirectional.centerStart,
              child: TabBar(
                isScrollable: true,
                tabAlignment: TabAlignment.start,
                padding: EdgeInsets.zero,
                splashBorderRadius: BorderRadius.circular(8),
                indicatorSize: TabBarIndicatorSize.tab,
                indicator: BoxDecoration(
                  color: AppColors.primaryNavy,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: AppColors.primaryNavy, width: 2),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x1A000000),
                      blurRadius: 4,
                      offset: Offset(0, 1),
                    ),
                  ],
                ),
                labelColor: Colors.white,
                unselectedLabelColor: AppColors.primaryNavy,
                labelStyle: const TextStyle(
                  fontWeight: FontWeight.w600,
                  fontSize: 14,
                ),
                unselectedLabelStyle: const TextStyle(
                  fontWeight: FontWeight.w500,
                  fontSize: 14,
                  color: AppColors.primaryNavy,
                ),
                dividerColor: Colors.transparent,
                overlayColor: WidgetStateProperty.resolveWith<Color?>((states) {
                  if (states.contains(WidgetState.hovered)) {
                    return AppColors.primaryNavy.withValues(alpha: 0.12);
                  }
                  if (states.contains(WidgetState.focused)) {
                    return AppColors.primaryNavy.withValues(alpha: 0.18);
                  }
                  return null;
                }),
                tabs: [
                  for (final tab in tabs)
                    Tab(
                      height: 38,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        child: Text(tab.$1),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
        body: Column(
          children: [
            if (client.isArchived || !data.fullAccess)
              ListTile(
                dense: true,
                title: Text(
                  client.isArchived
                      ? context.bilingual(
                          'هذا الموكل مؤرشف.',
                          'This client is archived.',
                        )
                      : context.bilingual(
                          'العرض يقتصر على القضايا المسندة إليك.',
                          'Only cases assigned to you are shown.',
                        ),
                ),
              ),
            if (data.fullAccess)
              Container(
                margin: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surface,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x08000000),
                      blurRadius: 4,
                      offset: Offset(0, 1),
                    ),
                  ],
                ),
                child: Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  children: [
                    if (_repo.canEdit && data.cases.isNotEmpty)
                      OutlinedButton.icon(
                        icon: const Icon(Icons.send_outlined),
                        label: Text(
                          context.bilingual('إرسال تقرير', 'Send report'),
                        ),
                        onPressed: () async {
                          final selected = data.cases.length == 1
                              ? data.cases.single.id
                              : await showDialog<String>(
                                  context: context,
                                  builder: (ctx) => SimpleDialog(
                                    title: Text(
                                      context.bilingual(
                                        'اختر القضية',
                                        'Choose a case',
                                      ),
                                    ),
                                    children: [
                                      for (final c in data.cases)
                                        SimpleDialogOption(
                                          onPressed: () =>
                                              Navigator.pop(ctx, c.id),
                                          child: Text(c.caseNumber),
                                        ),
                                    ],
                                  ),
                                );
                          if (selected != null && mounted) {
                            await _navigate(
                              '/case/${Uri.encodeComponent(selected)}/report',
                            );
                          }
                        },
                      ),
                    if (_repo.canReadFinance)
                      FilledButton.icon(
                        onPressed: () => _navigate('/client/$id/account'),
                        icon: const Icon(Icons.account_balance_wallet_outlined),
                        label: Text(
                          context.bilingual(
                            'الحساب وإضافة دفعة',
                            'Account and payments',
                          ),
                        ),
                      ),
                    if (client.phone != null)
                      OutlinedButton.icon(
                        onPressed: () => _contact(client, whatsapp: false),
                        icon: const Icon(Icons.call_outlined),
                        label: Text(context.bilingual('اتصال', 'Call')),
                      ),
                    if (client.whatsappNumber != null &&
                        client.whatsappConsentStatus == 'GRANTED')
                      OutlinedButton.icon(
                        onPressed: () => _contact(client, whatsapp: true),
                        icon: const Icon(Icons.chat_outlined),
                        label: Text(context.bilingual('واتساب', 'WhatsApp')),
                      ),
                    if (editable)
                      FilledButton.icon(
                        onPressed: () => _navigate('/add-case?client=$id'),
                        icon: const Icon(Icons.add),
                        label: Text(
                          context.bilingual('إضافة قضية', 'Add case'),
                        ),
                      ),
                  ],
                ),
              ),
            Expanded(
              child: TabBarView(children: [for (final tab in tabs) tab.$2]),
            ),
          ],
        ),
      ),
    );
  }
}
