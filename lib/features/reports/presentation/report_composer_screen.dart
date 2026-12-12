import 'package:seneb_law/app/settings/appearance_settings.dart';
import 'package:seneb_law/core/validation/input_rules.dart';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:file_picker/file_picker.dart';
import '../../../core/database/app_repository.dart';
import '../../../core/database/database.dart';
import '../../shared/presentation/workspace_load.dart';
import '../domain/report_models.dart';
import '../data/report_pdf.dart';
import 'report_preview_screen.dart';

const _englishReportSections = {
  'summary': 'Case summary',
  'development': 'Latest development or decision',
  'nextSession': 'Next hearing',
  'requirements': 'What the client needs to do',
  'finance': 'Financial position',
  'note': 'Lawyer note',
};

class ReportComposerScreen extends StatefulWidget {
  const ReportComposerScreen({super.key, required this.caseId});
  final String caseId;
  @override
  State<ReportComposerScreen> createState() => _ReportComposerScreenState();
}

class _ReportComposerScreenState extends State<ReportComposerScreen> {
  ScopedAppRepository get repo =>
      context.read<AppRepository>() as ScopedAppRepository;
  final fields = {
    for (final key in reportSectionLabels.keys.where((k) => k != 'finance'))
      key: TextEditingController(),
  };
  final selected = <String>{};
  List<ReportTemplate> templates = [];
  bool busy = false;
  late Future<ReportContext> data = load();
  Future<ReportContext> load() async {
    final value = await repo.reportContext(widget.caseId);
    templates = await repo.reportTemplates();
    for (final e in value.defaults.entries) {
      fields[e.key]!.text = e.value;
      selected.add(e.key);
    }
    return value;
  }

  @override
  void dispose() {
    for (final c in fields.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> template(ReportTemplate template) async {
    final fieldKey = GlobalKey<FormFieldState<String>>();
    final field = TextEditingController();
    final ok = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(template.name),
        content: TextFormField(
          key: fieldKey,
          validator: InputRules.requiredText,
          autovalidateMode: AutovalidateMode.onUserInteraction,
          controller: field,
          autofocus: true,
          maxLines: 3,
          decoration: InputDecoration(labelText: template.fieldLabel),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(context.bilingual('رجوع', 'Back')),
          ),
          FilledButton(
            onPressed: () {
              if (fieldKey.currentState!.validate()) {
                Navigator.pop(ctx, field.text.trim());
              }
            },
            child: Text(context.bilingual('إضافة للنص', 'Add to report')),
          ),
        ],
      ),
    );
    field.dispose();
    if (ok == null || !mounted) return;
    setState(() {
      fields['development']!.text = template.body.replaceAll('{{value}}', ok);
      selected.add('development');
    });
  }

  bool attempted = false;
  String? sectionError(String value) {
    if (value.trim().isEmpty) return context.bilingual('أكمل نص القسم أو ألغِ اختياره.', 'Complete the section or clear its selection.');
    if (RegExp(r'\{\{.*?\}\}').hasMatch(value)) {
      return context.bilingual('استبدل علامات القالب بالنص المطلوب.', 'Replace template markers with the required text.');
    }
    return value.length > 10000 ? context.bilingual('الحد الأقصى للقسم ١٠٠٠٠ حرف.', 'A section can contain at most 10,000 characters.') : null;
  }

  Future<void> preview(ReportContext source) async {
    setState(() => attempted = true);
    if (selected
        .where((k) => k != 'finance')
        .any((k) => sectionError(fields[k]!.text) != null)) {
      return;
    }
    if (busy) return;
    setState(() => busy = true);
    try {
      final prepared = await repo.prepareReport(
        ReportRequest(
          clientId: source.clientId,
          caseId: source.caseId,
          includeFinance: selected.contains('finance'),
          sections: {
            for (final key in selected.where((k) => k != 'finance'))
              key: fields[key]!.text,
          },
        ),
      );
      final pdf = await ReportPdf.build(prepared);
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) =>
              ReportPreviewScreen(repo: repo, prepared: prepared, pdf: pdf),
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              workspaceError(e) ??
                  'تعذر إنشاء المعاينة. احتُفظ بالمحتوى للمحاولة مجددًا.',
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
        context.bilingual('إعداد تقرير للموكل', 'Prepare client report'),
      ),
      actions: [
        if (repo.isOwner)
          IconButton(
            tooltip: context.bilingual(
              'اسم المكتب وشعاره',
              'Office name and logo',
            ),
            icon: const Icon(Icons.business_outlined),
            onPressed: busy
                ? null
                : () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => ReportBrandingScreen(repo: repo),
                    ),
                  ),
          ),
      ],
    ),
    body: WorkspaceLoad(
      future: data,
      retry: () => setState(() => data = load()),
      buildData: (source) => ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            source.clientName,
            style: Theme.of(context).textTheme.titleLarge,
          ),
          Text(
            context.bilingual(
              'حدد المحتوى الموجه للموكل. التعديل هنا لا يغير بيانات القضية.',
              'Choose the content to share with the client. Edits here apply to the report.',
            ),
          ),
          if (source.recipient.isNotEmpty)
            Text(
              context.bilingual(
                'رقم التواصل: ${source.recipient}',
                'Contact number: ${source.recipient}',
              ),
              textDirection: TextDirection.ltr,
            ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              for (final t in templates)
                ActionChip(
                  label: Text(t.name),
                  onPressed: busy ? null : () => template(t),
                ),
            ],
          ),
          if (source.eligibleNotes.isNotEmpty)
            DropdownButtonFormField<String>(
              decoration: InputDecoration(
                labelText: context.bilingual(
                  'إضافة ملاحظة مؤهلة للتقرير باختيارك',
                  'Choose an eligible note to include',
                ),
              ),
              items: [
                for (final n in source.eligibleNotes)
                  DropdownMenuItem(
                    value: n.id,
                    child: Text(
                      n.content,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: busy
                  ? null
                  : (id) {
                      if (id != null) {
                        setState(() {
                          fields['development']!.text = source.eligibleNotes
                              .firstWhere((n) => n.id == id)
                              .content;
                          selected.add('development');
                        });
                      }
                    },
            ),
          for (final entry in reportSectionLabels.entries) ...[
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(
                context.bilingual(
                  entry.value,
                  _englishReportSections[entry.key] ?? entry.value,
                ),
              ),
              value: selected.contains(entry.key),
              subtitle: entry.key == 'finance'
                  ? Text(
                      source.financeAllowed
                          ? context.bilingual(
                              'غير محدد افتراضيًا؛ حساب هذه القضية فقط.',
                              'Optional. Includes the account for this case only.',
                            )
                          : context.bilingual(
                              'الحساب المالي خارج نطاق صلاحياتك.',
                              'You do not have access to the account.',
                            ),
                    )
                  : null,
              onChanged:
                  busy || (entry.key == 'finance' && !source.financeAllowed)
                  ? null
                  : (v) => setState(() {
                      if (v == true) {
                        selected.add(entry.key);
                      } else {
                        selected.remove(entry.key);
                      }
                    }),
            ),
            if (selected.contains(entry.key) && entry.key != 'finance')
              TextField(
                controller: fields[entry.key],
                onChanged: attempted ? (_) => setState(() {}) : null,
                enabled: !busy,
                minLines: 2,
                maxLines: 8,
                maxLength: 10000,
                decoration: InputDecoration(
                  labelText: context.bilingual(
                    entry.value,
                    _englishReportSections[entry.key] ?? entry.value,
                  ),
                  errorText: attempted
                      ? sectionError(fields[entry.key]!.text)
                      : null,
                  border: const OutlineInputBorder(),
                ),
              ),
          ],
          Text(
            context.bilingual(
              'الرقم القومي والملاحظات الداخلية لا تُضاف تلقائيًا. راجع أي نص تكتبه أو تلصقه.',
              'National ID and internal notes are excluded by default. Review any text you enter or paste.',
            ),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: busy ? null : () => preview(source),
            icon: const Icon(Icons.preview_outlined),
            label: Text(
              busy
                  ? context.bilingual(
                      'جارٍ تجهيز المعاينة…',
                      'Preparing preview…',
                    )
                  : context.bilingual('معاينة التقرير', 'Preview report'),
            ),
          ),
        ],
      ),
    ),
  );
}

class ReportBrandingScreen extends StatefulWidget {
  const ReportBrandingScreen({super.key, required this.repo});
  final ScopedAppRepository repo;
  @override
  State<ReportBrandingScreen> createState() => _ReportBrandingScreenState();
}

class _ReportBrandingScreenState extends State<ReportBrandingScreen> {
  final nameKey = GlobalKey<FormFieldState<String>>();
  final name = TextEditingController();
  Uint8List? logo;
  bool busy = false;
  late Future<void> ready = load();
  Future<void> load() async {
    final brand = await widget.repo.reportBranding();
    name.text = brand['name'] as String;
    logo = brand['logo'] == null
        ? null
        : decodeReportLogo(brand['logo'] as String);
  }

  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  Future<void> run(Future<void> Function() action) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await action();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(workspaceError(e) ?? context.bilingual('تعذر تحديث هوية المكتب.', 'Could not update office branding.')),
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
        context.bilingual('هوية المكتب في التقارير', 'Report branding'),
      ),
    ),
    body: FutureBuilder<void>(
      future: ready,
      builder: (context, s) {
        if (s.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        if (s.hasError) {
          return Center(
            child: Text(
              context.bilingual(
                'تعذر تحميل هوية المكتب.',
                'Could not load report branding.',
              ),
            ),
          );
        }
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            TextFormField(
              key: nameKey,
              validator: InputRules.name,
              autovalidateMode: AutovalidateMode.onUserInteraction,
              controller: name,
              maxLength: 150,
              decoration: InputDecoration(
                labelText: context.bilingual('اسم المكتب', 'Office name'),
              ),
            ),
            if (logo != null)
              Image.memory(
                logo!,
                height: 90,
                errorBuilder: (_, _, _) => Text(
                  context.bilingual('الصورة غير سليمة', 'Invalid image'),
                ),
              ),
            OutlinedButton(
              onPressed: busy
                  ? null
                  : () {
                      final sizeError = context.bilingual(
                        'اختر صورة لا تزيد على ١ ميجابايت.',
                        'Choose an image no larger than 1 MB.',
                      );
                      run(() async {
                        final chosen = await FilePicker.pickFiles(
                          type: FileType.custom,
                          allowedExtensions: ['png', 'jpg', 'jpeg'],
                        );
                        if (chosen.isEmpty) return;
                        final bytes = await chosen.single.readAsBytes();
                        if (bytes.length > 1000000) {
                          throw FormatException(sizeError);
                        }
                        await validateReportLogo(bytes);
                        if (!mounted) return;
                        setState(() => logo = bytes);
                      });
                    },
              child: Text(context.bilingual('اختيار الشعار', 'Choose logo')),
            ),
            TextButton(
              onPressed: busy ? null : () => setState(() => logo = null),
              child: Text(context.bilingual('إزالة الشعار', 'Remove logo')),
            ),
            Text(
              context.bilingual(
                'التقارير المحفوظة سابقًا تحتفظ بالهوية القديمة.',
                'Previously saved reports keep their original branding.',
              ),
            ),
            FilledButton(
              onPressed: busy
                  ? null
                  : () => run(() async {
                      if (!nameKey.currentState!.validate()) return;
                      await widget.repo.saveReportBranding(name.text, logo);
                      if (context.mounted) Navigator.pop(context);
                    }),
              child: Text(
                busy
                    ? context.bilingual('جارٍ الحفظ…', 'Saving…')
                    : context.bilingual('حفظ', 'Save'),
              ),
            ),
          ],
        );
      },
    ),
  );
}
