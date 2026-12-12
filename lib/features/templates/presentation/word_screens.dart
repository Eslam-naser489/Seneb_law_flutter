import 'package:seneb_law/app/settings/appearance_settings.dart';
import 'package:seneb_law/core/validation/input_rules.dart';
import 'dart:convert';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:uuid/uuid.dart';
import '../../../core/database/app_repository.dart';
import '../../../core/database/database.dart';
import '../../reports/data/report_sharing.dart';
import '../domain/docx_engine.dart';
import '../domain/word_draft.dart';

const _englishWordFields = {
  'client_name': 'Client name',
  'client_national_id': 'National ID (sensitive)',
  'client_phone': 'Client phone',
  'client_address': 'Client address',
  'case_number': 'Case number',
  'opponent_name': 'Opposing party',
  'lawyer_name': 'Lawyer name',
};

String _wordFieldLabel(BuildContext context, String key) => context.bilingual(
  wordFieldLabels[key] ?? key,
  _englishWordFields[key] ?? key,
);

class WordLibraryScreen extends StatefulWidget {
  const WordLibraryScreen({super.key, this.clientId, this.caseId});
  final String? clientId, caseId;
  @override
  State<WordLibraryScreen> createState() => _WordLibraryState();
}

class _WordLibraryState extends State<WordLibraryScreen> {
  ScopedAppRepository get repo =>
      context.read<AppRepository>() as ScopedAppRepository;
  late Future<List<WordTemplate>> data = repo.wordTemplates();
  bool busy = false;
  String filter = '';
  void refresh() => setState(() => data = repo.wordTemplates());
  Future<void> openCopy(String id) async {
    setState(() => busy = true);
    try {
      final template = await repo.readWordTemplate(id);
      final result = await NativeShareGateway().handoffWord(
        template.bytes,
        'OPEN',
        () async {
          await repo.readWordTemplate(id);
        },
      );
      if (result.status != 'OPENED') {
        throw const TemplateFailure(
          'تعذر فتح الملف. تأكد من تثبيت برنامج يدعم DOCX.',
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('$e')));
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> import() async {
    setState(() => busy = true);
    try {
      final files = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['docx'],
      );
      if (files.isEmpty) return;
      final length = await files.single.length();
      if (length == null ||
          length > DocxEngine.maxBytes ||
          !files.single.name.toLowerCase().endsWith('.docx')) {
        throw const TemplateFailure('اختر DOCX لا يتجاوز 10 ميجابايت.');
      }
      final bytes = await files.single.readAsBytes();
      final fields = DocxEngine.inspect(bytes).toList()..sort();
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (_) => _ImportDialog(bytes: bytes, fields: fields, repo: repo),
      );
      if (mounted) refresh();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('$e')));
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(context.bilingual('قوالب Word', 'Word templates')),
      actions: [
        if (repo.isOwner && repo.canEdit)
          IconButton(
            tooltip: context.bilingual('رفع قالب Word', 'Upload Word template'),
            onPressed: busy ? null : import,
            icon: const Icon(Icons.upload_file),
          ),
      ],
    ),
    body: Column(
      children: [
        Padding(
          padding: EdgeInsets.all(16),
          child: Text(
            context.bilingual(
              'يمكن إضافة عقد DOCX عادي. افتح نسخة للتعديل في Word واختر «حفظ باسم» بعد تعديل البنود. يستطيع مالك المكتب رفع الملف المعدّل بنفس اسم القالب لحفظ إصدار جديد.',
              'You can add a regular DOCX contract. Open a copy in Word and use Save As after editing. The office owner can upload the edited file under the same template name to create a new version.',
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: TextField(
            decoration: InputDecoration(
              labelText: context.bilingual(
                'بحث بالاسم أو التصنيف',
                'Search by name or category',
              ),
            ),
            onChanged: (v) => setState(() => filter = v.trim()),
          ),
        ),
        if (widget.clientId != null)
          TextButton.icon(
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute<void>(
                builder: (_) => WordHistoryScreen(
                  clientId: widget.clientId!,
                  caseId: widget.caseId,
                ),
              ),
            ),
            icon: const Icon(Icons.folder_open),
            label: Text(
              context.bilingual('المستندات المولدة', 'Generated documents'),
            ),
          ),
        Expanded(
          child: FutureBuilder<List<WordTemplate>>(
            future: data,
            builder: (context, s) {
              if (s.hasError) {
                return Center(
                  child: TextButton(
                    onPressed: refresh,
                    child: Text(context.bilingual('${s.error}\nإعادة المحاولة', '${s.error}\nRetry')),
                  ),
                );
              }
              if (!s.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              final rows = s.data!
                  .where(
                    (t) =>
                        t.name.contains(filter) || t.category.contains(filter),
                  )
                  .toList();
              if (rows.isEmpty) {
                return Center(
                  child: Text(
                    context.bilingual(
                      'لا توجد قوالب مطابقة. يمكن للمالك رفع قالب Word.',
                      'No matching templates. The owner can upload a Word template.',
                    ),
                  ),
                );
              }
              return ListView.builder(
                itemCount: rows.length,
                itemBuilder: (_, i) {
                  final t = rows[i];
                  return ListTile(
                    title: Text(context.bilingual('${t.name} — إصدار ${t.version}', '${t.name} — version ${t.version}')),
                    subtitle: Text(
                      context.bilingual(
                        '${t.category} · تم الفحص\n${(jsonDecode(t.fieldsJson) as List).join('، ')}',
                        '${t.category} · Reviewed\n${(jsonDecode(t.fieldsJson) as List).join(', ')}',
                      ),
                    ),
                    isThreeLine: true,
                    trailing: IconButton(
                      tooltip: context.bilingual(
                        'فتح نسخة للتعديل في Word',
                        'Open an editable copy in Word',
                      ),
                      icon: const Icon(Icons.edit_document),
                      onPressed: busy ? null : () => openCopy(t.id),
                    ),
                    onTap: () => widget.clientId == null
                        ? (busy ? null : openCopy(t.id))
                        : Navigator.push(
                            context,
                            MaterialPageRoute<void>(
                              builder: (_) => WordGenerateScreen(
                                templateId: t.id,
                                clientId: widget.clientId!,
                                caseId: widget.caseId,
                              ),
                            ),
                          ),
                  );
                },
              );
            },
          ),
        ),
      ],
    ),
  );
}

class _ImportDialog extends StatefulWidget {
  const _ImportDialog({
    required this.bytes,
    required this.fields,
    required this.repo,
  });
  final Uint8List bytes;
  final List<String> fields;
  final ScopedAppRepository repo;
  @override
  State<_ImportDialog> createState() => _ImportState();
}

class _ImportState extends State<_ImportDialog> {
  final form = GlobalKey<FormState>();
  final name = TextEditingController(), category = TextEditingController();
  bool busy = false;
  String? error;
  @override
  void dispose() {
    name.dispose();
    category.dispose();
    super.dispose();
  }

  Future<void> save() async {
    if (!form.currentState!.validate()) return;
    setState(() => busy = true);
    try {
      await widget.repo.importWordTemplate(
        name.text,
        category.text,
        widget.bytes,
      );
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(
      context.bilingual('فحص وتفعيل القالب', 'Review and activate template'),
    ),
    content: SizedBox(
      width: 460,
      child: SingleChildScrollView(
        child: Form(
          key: form,
          autovalidateMode: AutovalidateMode.onUserInteraction,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                validator: (v) => InputRules.requiredText(v, limit: 120),
                controller: name,
                decoration: InputDecoration(
                  labelText: context.bilingual('اسم القالب', 'Template name'),
                ),
              ),
              TextFormField(
                validator: (v) => InputRules.requiredText(v, limit: 80),
                controller: category,
                decoration: InputDecoration(
                  labelText: context.bilingual('التصنيف', 'Category'),
                ),
              ),
              Text(
                widget.fields.isEmpty
                    ? context.bilingual(
                        'عقد عادي قابل للتعديل في Word.',
                        'A regular contract you can edit in Word.',
                      )
                    : 'الحقول المطلوبة: ${widget.fields.join('، ')}',
              ),
              Text(
                context.bilingual(
                  'تأكد أن القالب لا يحتوي بيانات موكلين حقيقية؛ يظهر للمحامين المخولين في المكتب.',
                  'Check that the template contains no real client data. Authorized lawyers in the office can see it.',
                ),
              ),
              if (error != null) Text(error!),
            ],
          ),
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: busy ? null : () => Navigator.pop(context),
        child: Text(context.bilingual('إلغاء', 'Cancel')),
      ),
      FilledButton(
        onPressed: busy ? null : save,
        child: Text(context.bilingual('حفظ القالب', 'Save template')),
      ),
    ],
  );
}

class WordGenerateScreen extends StatefulWidget {
  const WordGenerateScreen({
    super.key,
    required this.templateId,
    required this.clientId,
    this.caseId,
  });
  final String templateId, clientId;
  final String? caseId;
  @override
  State<WordGenerateScreen> createState() => _GenerateState();
}

class _GenerateState extends State<WordGenerateScreen> {
  ScopedAppRepository get repo =>
      context.read<AppRepository>() as ScopedAppRepository;
  final fields = <String, TextEditingController>{};
  late Future<WordContext> data = load();
  String operation = const Uuid().v4();
  bool busy = false, sensitive = false, reviewed = false;
  String? error;
  Future<WordContext> load() async {
    final result = await repo.wordContext(
      widget.templateId,
      widget.clientId,
      caseId: widget.caseId,
    );
    if (!mounted) return result;
    for (final e in result.values.entries) {
      fields[e.key] = TextEditingController(text: e.value);
    }
    return result;
  }

  @override
  void dispose() {
    for (final c in fields.values) {
      c.dispose();
    }
    super.dispose();
  }

  bool attempted = false;
  String? fieldError(String key, String value) {
    if (value.trim().isEmpty) {
      return context.bilingual('أكمل الحقل المطلوب: ${_wordFieldLabel(context, key)}.', 'Complete the required field: ${_wordFieldLabel(context, key)}.');
    }
    if (value.length > 5000 ||
        RegExp(r'[\x00-\x1f]').hasMatch(value) ||
        value.contains('{{') ||
        value.contains('}}')) {
      return context.bilingual('أدخل نصًا في سطر واحد دون علامات القالب وبحد أقصى ٥٠٠٠ حرف.', 'Enter one line of up to 5,000 characters without template markers.');
    }
    return switch (key) {
      'client_phone' => InputRules.phone(value),
      'client_national_id' => InputRules.nationalId(value),
      'client_name' ||
      'opponent_name' ||
      'lawyer_name' => InputRules.name(value),
      'case_number' => InputRules.caseNumber(value),
      _ => null,
    };
  }

  Future<void> generate() async {
    setState(() {
      attempted = true;
      error = null;
    });
    if (fields.entries.any((e) => fieldError(e.key, e.value.text) != null)) {
      return;
    }
    setState(() => busy = true);
    try {
      final draft = await repo.prepareWord(
        widget.templateId,
        widget.clientId,
        caseId: widget.caseId,
        values: {for (final e in fields.entries) e.key: e.value.text},
        sensitiveReviewed: sensitive,
      );
      final doc = await repo.finalizeWord(
        draft,
        operationKey: operation,
        reviewed: reviewed,
      );
      if (!mounted) return;
      await Navigator.push(
        context,
        MaterialPageRoute<void>(builder: (_) => WordDocumentScreen(id: doc.id)),
      );
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(
        context.bilingual('مراجعة بيانات المستند', 'Review document data'),
      ),
    ),
    body: FutureBuilder<WordContext>(
      future: data,
      builder: (context, s) {
        if (s.hasError) return Center(child: Text('${s.error}'));
        if (!s.hasData) return const Center(child: CircularProgressIndicator());
        return Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 800),
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text(
                  context.bilingual('${s.data!.template.name} — إصدار ${s.data!.template.version}', '${s.data!.template.name} — version ${s.data!.template.version}'),
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                Text(
                  context.bilingual(
                    'هذه مراجعة بيانات وليست معاينة لتنسيق Word. التعديلات تخص هذا المستند فقط ولا تغيّر ملف الموكل أو القضية.',
                    'Review the data here and open Word to check the layout. Edits apply only to this document.',
                  ),
                ),
                for (final e in fields.entries)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: TextField(
                      controller: e.value,
                      enabled: !busy,
                      decoration: InputDecoration(
                        labelText: _wordFieldLabel(context, e.key),
                        errorText: attempted
                            ? fieldError(e.key, e.value.text)
                            : null,
                        helperText: e.value.text == s.data!.values[e.key]
                            ? context.bilingual(
                                'من المصدر أو قيمة فارغة',
                                'Source value or blank',
                              )
                            : context.bilingual(
                                'تعديل لهذا المستند فقط',
                                'Override for this document only',
                              ),
                      ),
                      onChanged: (_) => setState(() {
                        reviewed = false;
                        sensitive = false;
                        operation = const Uuid().v4();
                      }),
                    ),
                  ),
                if (fields.containsKey('client_national_id'))
                  CheckboxListTile(
                    value: sensitive,
                    onChanged: busy
                        ? null
                        : (v) => setState(() => sensitive = v ?? false),
                    title: Text(
                      context.bilingual(
                        'راجعت الرقم القومي وأوافق على إدراجه',
                        'I reviewed the national ID and agree to include it',
                      ),
                    ),
                  ),
                CheckboxListTile(
                  value: reviewed,
                  onChanged: busy
                      ? null
                      : (v) => setState(() => reviewed = v ?? false),
                  title: Text(
                    fields.isEmpty
                        ? context.bilingual(
                            'أوافق على إنشاء نسخة من العقد',
                            'I agree to create a copy of the contract',
                          )
                        : context.bilingual(
                            'راجعت جميع البيانات والحقول المطلوبة',
                            'I reviewed the data and all required fields',
                          ),
                  ),
                ),
                if (error != null)
                  Text(
                    error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                FilledButton(
                  onPressed: busy || !reviewed ? null : generate,
                  child: Text(
                    busy
                        ? context.bilingual('جارٍ الحفظ…', 'Saving…')
                        : context.bilingual(
                            'إنشاء المستند وحفظه',
                            'Create and save document',
                          ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}

class WordHistoryScreen extends StatefulWidget {
  const WordHistoryScreen({super.key, required this.clientId, this.caseId});
  final String clientId;
  final String? caseId;
  @override
  State<WordHistoryScreen> createState() => _HistoryState();
}

class _HistoryState extends State<WordHistoryScreen> {
  late Future<List<WordDocument>> data =
      (context.read<AppRepository>() as ScopedAppRepository).wordDocuments(
        widget.clientId,
        caseId: widget.caseId,
      );
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(
        context.bilingual('المستندات المولدة', 'Generated documents'),
      ),
    ),
    body: FutureBuilder<List<WordDocument>>(
      future: data,
      builder: (context, s) {
        if (s.hasError) return Center(child: Text('${s.error}'));
        if (!s.hasData) return const Center(child: CircularProgressIndicator());
        if (s.data!.isEmpty) {
          return Center(
            child: Text(
              context.bilingual(
                'لم تُنشأ مستندات بعد. اختر قالب Word من ملف الموكل أو القضية.',
                'No documents yet. Choose a Word template from a client or case profile.',
              ),
            ),
          );
        }
        return ListView(
          children: [
            for (final d in s.data!)
              ListTile(
                title: Text(d.title),
                subtitle: Text(d.createdAt.toLocal().toString()),
                leading: const Icon(Icons.description),
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) => WordDocumentScreen(id: d.id),
                  ),
                ),
              ),
          ],
        );
      },
    ),
  );
}

class WordDocumentScreen extends StatefulWidget {
  const WordDocumentScreen({super.key, required this.id});
  final String id;
  @override
  State<WordDocumentScreen> createState() => _DocumentState();
}

class _DocumentState extends State<WordDocumentScreen> {
  ScopedAppRepository get repo =>
      context.read<AppRepository>() as ScopedAppRepository;
  late Future<WordDocument> data = repo.readWordDocument(widget.id);
  late Future<List<WordShareAttempt>> attempts = repo.wordShareHistory(
    widget.id,
  );
  bool reviewed = false, busy = false;
  String? message;
  Future<void> handoff(WordDocument doc, String channel) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(context.bilingual('مراجعة الخصوصية', 'Privacy review')),
        content: Text(
          channel == 'NATIVE'
              ? context.bilingual(
                  'تأكد من المستلم وموافقته قبل مشاركة البيانات الحساسة. فتح تطبيق المشاركة ليس إثبات إرسال.',
                  'Verify the recipient and their consent before sharing sensitive data. Opening a sharing app does not confirm delivery.',
                )
              : context.bilingual(
                  'ستخرج نسخة إلى البرنامج المختار أو مكان الحفظ. التعديلات الخارجية لا تغيّر النسخة المحفوظة في المكتب.',
                  'A copy is sent to the selected app or save location. Edits to that copy do not change the office record.',
                ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: Text(context.bilingual('إلغاء', 'Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(context.bilingual('متابعة', 'Continue')),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => busy = true);
    String? id;
    try {
      id = await repo.beginWordHandoff(
        doc.id,
        channel,
        checksum: doc.checksum,
        reviewed: reviewed,
      );
      final fresh = await repo.readWordDocument(doc.id);
      final attempt = id;
      final result = await NativeShareGateway().handoffWord(
        fresh.bytes,
        channel,
        () => repo.authorizeWordHandoff(attempt),
      );
      await repo.finishWordHandoff(id, result.status);
      if (mounted) setState(() => message = _status(result.status));
    } catch (e) {
      if (id != null) {
        try {
          await repo.finishWordHandoff(id, 'FAILED');
        } catch (_) {}
      }
      if (mounted) setState(() => message = context.bilingual('تعذر الإجراء: $e', 'Could not complete the action: $e'));
    } finally {
      if (mounted) {
        setState(() {
          busy = false;
          attempts = repo.wordShareHistory(widget.id);
        });
      }
    }
  }

  static String _status(String s) =>
      const {
        'STARTED': 'بدأت — النتيجة غير مؤكدة',
        'OPENED': 'فُتح البرنامج — ليس إثبات إرسال',
        'SAVED': 'حُفظت نسخة',
        'CANCELLED': 'أُلغيت',
        'FAILED': 'تعذر الإجراء',
        'UNAVAILABLE': 'النتيجة غير متاحة',
      }[s] ??
      s;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(
        context.bilingual(
          'مراجعة المستند ومشاركته',
          'Review and share document',
        ),
      ),
    ),
    body: FutureBuilder<WordDocument>(
      future: data,
      builder: (context, s) {
        if (s.hasError) return Center(child: Text('${s.error}'));
        if (!s.hasData) return const Center(child: CircularProgressIndicator());
        final d = s.data!;
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(d.title, style: Theme.of(context).textTheme.headlineSmall),
            Text(
              context.bilingual(
                'افتح النسخة الأصلية للمراجعة في Word أو برنامج متوافق. هذه الشاشة تعرض البيانات ولا تعرض تنسيق الصفحات. احفظ الملف للإرفاق اليدوي عند غياب تطبيق مشاركة. تحويل PDF اختياري خارج التطبيق.',
                'Open the original in Word or a compatible app to review the layout. Save the file to attach it manually if sharing is unavailable. You can convert it to PDF outside the app.',
              ),
            ),
            for (final e in (jsonDecode(d.inputJson) as Map).entries)
              ListTile(
                title: Text(_wordFieldLabel(context, e.key.toString())),
                subtitle: Text(e.value.toString()),
              ),
            Wrap(
              spacing: 8,
              children: [
                OutlinedButton(
                  onPressed: busy ? null : () => handoff(d, 'OPEN'),
                  child: Text(
                    context.bilingual(
                      'فتح المستند للمراجعة',
                      'Open document for review',
                    ),
                  ),
                ),
                OutlinedButton(
                  onPressed: busy ? null : () => handoff(d, 'SAVE'),
                  child: Text(context.bilingual('حفظ DOCX', 'Save DOCX')),
                ),
              ],
            ),
            CheckboxListTile(
              value: reviewed,
              onChanged: busy
                  ? null
                  : (v) => setState(() => reviewed = v ?? false),
              title: Text(
                context.bilingual(
                  'راجعت النسخة الأصلية ومحتواها وتنسيقها قبل المشاركة',
                  'I reviewed the original document and its layout before sharing',
                ),
              ),
            ),
            FilledButton(
              onPressed: busy || !reviewed ? null : () => handoff(d, 'NATIVE'),
              child: Text(
                context.bilingual('مشاركة المستند', 'Share document'),
              ),
            ),
            if (message != null) Text(message!),
            const Divider(),
            Text(
              context.bilingual(
                'سجل الفتح والحفظ والمشاركة',
                'Open, save and share history',
              ),
            ),
            FutureBuilder<List<WordShareAttempt>>(
              future: attempts,
              builder: (context, a) => Column(
                children: [
                  if (a.hasError) Text('${a.error}'),
                  for (final row in a.data ?? <WordShareAttempt>[])
                    ListTile(
                      title: Text(_status(row.status)),
                      subtitle: Text(
                        '${const {'OPEN': 'فتح للمراجعة', 'SAVE': 'حفظ نسخة', 'NATIVE': 'مشاركة'}[row.channel]} · ${row.createdAt.toLocal()}',
                      ),
                    ),
                ],
              ),
            ),
          ],
        );
      },
    ),
  );
}
