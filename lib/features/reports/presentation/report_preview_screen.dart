import 'package:seneb_law/app/settings/appearance_settings.dart';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';
import '../../../core/database/app_repository.dart';
import '../../shared/presentation/workspace_load.dart';
import '../domain/report_models.dart';
import '../data/report_pdf.dart';
import '../data/report_sharing.dart';
import '../../finance/presentation/finance_preview.dart';

Uint8List decodeReportLogo(String value) => base64Decode(value);
Future<void> validateReportLogo(Uint8List bytes) async {
  final codec = await ui.instantiateImageCodec(
    bytes,
    targetWidth: 1200,
    targetHeight: 1200,
  );
  final frame = await codec.getNextFrame();
  frame.image.dispose();
  codec.dispose();
}

class ReportPreviewScreen extends StatefulWidget {
  const ReportPreviewScreen({
    super.key,
    required this.repo,
    this.prepared,
    this.pdf,
    this.stored,
    this.gateway,
  });
  final ScopedAppRepository repo;
  final PreparedReport? prepared;
  final Uint8List? pdf;
  final ReportBundle? stored;
  final ShareGateway? gateway;
  @override
  State<ReportPreviewScreen> createState() => _ReportPreviewScreenState();
}

class _ReportPreviewScreenState extends State<ReportPreviewScreen> {
  final operationKey = const Uuid().v4();
  late ReportBundle? bundle = widget.stored;
  late final Uint8List pdf = widget.pdf ?? widget.stored!.pdf;
  late List<Uint8List> images = widget.stored?.images ?? [];
  String format = 'TEXT', recipient = '';
  bool reviewed = false, busy = false;
  String get text => bundle?.report.textContent ?? widget.prepared!.text;
  late Future<void> ready = load();
  Future<void> load() async {
    if (bundle != null) {
      bundle = await widget.repo.readReport(bundle!.report.id);
      recipient = await widget.repo.reportRecipient(bundle!.report.id);
    } else {
      final req = widget.prepared!.request;
      final profile = await widget.repo.clientProfile(req.clientId);
      recipient = profile.fullAccess
          ? (profile.client.whatsappNumber ?? profile.client.phone ?? '')
          : '';
    }
  }

  Future<void> run(Future<void> Function() action) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await action();
    } catch (e) {
      if (mounted) {
        message(
          workspaceError(e) ??
              'تعذرت العملية. احتُفظ بالتقرير؛ يمكنك إعادة المحاولة.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void message(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  Future<void> ensureStored() async {
    bundle ??= await widget.repo.finalizeReport(
      widget.prepared!,
      pdf,
      operationKey: operationKey,
    );
    if (images.isNotEmpty && bundle!.images.isEmpty) {
      bundle = await widget.repo.addReportImages(
        bundle!.report.id,
        reportHash(pdf),
        images,
      );
    }
  }

  Future<void> chooseFormat(String value) async {
    if (busy) return;
    setState(() {
      format = value;
      reviewed = false;
    });
    if (value != 'TEXT' && images.isEmpty) {
      await run(() async {
        final result = await ReportPdf.images(pdf);
        if (mounted) setState(() => images = result);
      });
    }
  }

  Future<void> share(String channel, {String? selectedFormat}) async {
    if (!reviewed) return;
    final allowed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          context.bilingual(
            'مراجعة المستلم والمحتوى',
            'Review recipient and content',
          ),
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                context.bilingual(
                  'قد يحتوي المستند على بيانات سرية. تأكد من المستلم قبل الإرسال.',
                  'This document may contain confidential data. Verify the recipient before sending.',
                ),
              ),
              Text(
                recipient.isEmpty
                    ? context.bilingual(
                        'سيُختار المستلم في التطبيق الخارجي.',
                        'Choose the recipient in the external app.',
                      )
                    : context.bilingual(
                        'رقم التواصل المعروض: $recipient',
                        'Contact number shown: $recipient',
                      ),
              ),
              if (channel.startsWith('WHATSAPP'))
                Text(
                  context.bilingual(
                    'سيُفتح النص كمسودة وقد يظهر في سجل المتصفح. لا يُرسل تلقائيًا ولا يرفق ملفات؛ أرفق الملف المحفوظ يدويًا.',
                    'The text opens as a draft and may appear in browser history. Attach any saved file manually.',
                  ),
                ),
              if (channel == 'NATIVE')
                Text(
                  context.bilingual(
                    'اختر التطبيق والمستلم بنفسك. إن اخترت واتساب فتأكد من موافقة الموكل. قد لا يقبل Facebook أو Messenger النص؛ استخدم صورة أو انسخ النص يدويًا.',
                    'Choose the app and recipient. Confirm the client’s consent before using WhatsApp. If Facebook or Messenger rejects text, share an image or copy the text yourself.',
                  ),
                ),
              if (channel == 'COPY')
                Text(
                  context.bilingual(
                    'سيصبح النص متاحًا لحافظة النظام؛ امسحه بعد استخدامه.',
                    'The text is copied to the system clipboard. Clear it after use.',
                  ),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(context.bilingual('رجوع', 'Back')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(context.bilingual('متابعة باختياري', 'Continue')),
          ),
        ],
      ),
    );
    if (allowed != true || !mounted) return;
    await run(() async {
      await ensureStored();
      final result = await ReportSharing(widget.repo, gateway: widget.gateway)
          .share(
            bundle!,
            recipient: recipient,
            channel: channel,
            format: selectedFormat ?? format,
            reviewed: true,
          );
      if (mounted) {
        message(
          result.errorCode?.startsWith('PARTIAL_EXPORT') == true
              ? 'حُفظت بعض الصفحات فقط. أعد الحفظ لإكمالها.'
              : shareStatusLabels[result.status]!,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) => !widget.repo.canEdit && widget.prepared != null
      ? FinancePreview(bytes: pdf, name: 'seneb-report.pdf', authorize: () async {
          await widget.repo.prepareReport(widget.prepared!.request);
        })
      : Scaffold(
    appBar: AppBar(
      title: Text(context.bilingual('معاينة التقرير', 'Report preview')),
      actions: [
        TextButton(
          onPressed: busy ? null : () => Navigator.pop(context),
          child: Text(context.bilingual('تعديل / رجوع', 'Edit or go back')),
        ),
      ],
    ),
    body: FutureBuilder<void>(
      future: ready,
      builder: (context, s) {
        if (s.connectionState != ConnectionState.done) {
          return Center(child: CircularProgressIndicator());
        }
        if (s.hasError) {
          return Center(
            child: Text(
              context.bilingual(
                'تعذر فتح المعاينة أو انتهت الصلاحية. ارجع وأعد المحاولة.',
                'The preview could not open or access expired. Go back and try again.',
              ),
            ),
          );
        }
        final loaded = format == 'TEXT' || images.isNotEmpty;
        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(8),
              child: Wrap(
                spacing: 8,
                children: [
                  for (final entry in {
                    'TEXT': context.bilingual('نص', 'Text'),
                    'PDF': 'PDF',
                    'PNG': context.bilingual('صور', 'Images'),
                  }.entries)
                    ChoiceChip(
                      label: Text(entry.value),
                      selected: format == entry.key,
                      onSelected: busy ? null : (_) => chooseFormat(entry.key),
                    ),
                ],
              ),
            ),
            Expanded(
              child: switch (format) {
                'PDF' || 'PNG' =>
                  images.isEmpty
                      ? Center(
                          child: Text(
                            busy
                                ? context.bilingual(
                                    'جارٍ تجهيز الصفحات…',
                                    'Preparing pages…',
                                  )
                                : context.bilingual(
                                    'تعذر تجهيز الصفحات؛ أعد اختيار الصيغة للمحاولة.',
                                    'Could not prepare pages. Select the format again to retry.',
                                  ),
                          ),
                        )
                      : ListView.builder(
                          itemCount: images.length,
                          itemBuilder: (_, i) => Column(
                            children: [
                              Text(
                                context.bilingual(
                                  'صفحة ${i + 1} من ${images.length}',
                                  'Page ${i + 1} of ${images.length}',
                                ),
                              ),
                              Image.memory(images[i], gaplessPlayback: true),
                            ],
                          ),
                        ),
                _ => SingleChildScrollView(
                  padding: const EdgeInsets.all(20),
                  child: SelectableText(text, textDirection: TextDirection.rtl),
                ),
              },
            ),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 260),
              child: SingleChildScrollView(
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: Column(
                    children: [
                      CheckboxListTile(
                        dense: true,
                        title: Text(
                          context.bilingual(
                            'راجعت المحتوى واسم الموكل والمستلم',
                            'I reviewed the content, client name and recipient',
                          ),
                        ),
                        value: reviewed,
                        onChanged: busy || !loaded
                            ? null
                            : (v) => setState(() => reviewed = v ?? false),
                      ),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          FilledButton(
                            onPressed: busy || !reviewed
                                ? null
                                : () {
                                    final savedMessage = context.bilingual(
                                      'حُفظت نسخة ثابتة من التقرير.',
                                      'A copy of the report was saved.',
                                    );
                                    run(() async {
                                      await ensureStored();
                                      if (mounted) {
                                        message(savedMessage);
                                      }
                                    });
                                  },
                            child: Text(
                              context.bilingual('حفظ التقرير', 'Save report'),
                            ),
                          ),
                          FilledButton.icon(
                            onPressed: busy || !reviewed
                                ? null
                                : () => share('NATIVE'),
                            icon: const Icon(Icons.share_outlined),
                            label: Text(context.bilingual('مشاركة', 'Share')),
                          ),
                          if (format == 'TEXT')
                            OutlinedButton(
                              onPressed: busy || !reviewed
                                  ? null
                                  : () => share('WHATSAPP'),
                              child: Text(
                                context.bilingual(
                                  'واتساب مباشر',
                                  'Direct WhatsApp',
                                ),
                              ),
                            ),
                          if (format != 'TEXT')
                            OutlinedButton(
                              onPressed: busy || !reviewed
                                  ? null
                                  : () => share('SAVE'),
                              child: Text(
                                context.bilingual('حفظ الملف', 'Save file'),
                              ),
                            ),
                          if (format == 'TEXT')
                            OutlinedButton(
                              onPressed: busy || !reviewed
                                  ? null
                                  : () => share('COPY'),
                              child: Text(
                                context.bilingual('نسخ النص', 'Copy text'),
                              ),
                            ),
                          if (format == 'TEXT')
                            OutlinedButton(
                              onPressed: busy || !reviewed
                                  ? null
                                  : () => share('WHATSAPP_WEB'),
                              child: Text(
                                context.bilingual(
                                  'فتح واتساب ويب',
                                  'Open WhatsApp Web',
                                ),
                              ),
                            ),
                          if (format == 'PDF')
                            OutlinedButton(
                              onPressed: busy || !reviewed
                                  ? null
                                  : () => share('PRINT'),
                              child: Text(context.bilingual('طباعة', 'Print')),
                            ),
                        ],
                      ),
                      Text(
                        context.bilingual(
                          'بديل المشاركة: احفظ الملف، ثم اختر «نص» لنسخه وفتح واتساب ويب. أرفق الملف يدويًا؛ الفتح لا يعني الإرسال.',
                          'You can save the file, select Text to copy it, and open WhatsApp Web. Attach the file manually before sending.',
                        ),
                        style: TextStyle(fontSize: 12),
                      ),
                      if (busy)
                        Text(
                          context.bilingual('جارٍ تنفيذ العملية…', 'Working…'),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        );
      },
    ),
  );
}
