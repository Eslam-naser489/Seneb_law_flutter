import 'package:seneb_law/app/settings/appearance_settings.dart';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../core/database/app_repository.dart';
import '../../../core/database/database.dart';
import '../../shared/presentation/workspace_load.dart';
import '../domain/report_models.dart';
import 'report_preview_screen.dart';

class ReportHistoryScreen extends StatefulWidget {
  const ReportHistoryScreen({super.key, required this.clientId, this.caseId});
  final String clientId;
  final String? caseId;
  @override
  State<ReportHistoryScreen> createState() => _ReportHistoryScreenState();
}

class _ReportHistoryScreenState extends State<ReportHistoryScreen> {
  ScopedAppRepository get repo =>
      context.read<AppRepository>() as ScopedAppRepository;
  late Future<List<CaseReport>> data = load();
  Future<List<CaseReport>> load() =>
      repo.reportHistory(clientId: widget.clientId, caseId: widget.caseId);
  Future<void> open(CaseReport report) async {
    try {
      final bundle = await repo.readReport(report.id);
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => ReportPreviewScreen(repo: repo, stored: bundle),
        ),
      );
      if (mounted) setState(() => data = load());
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              workspaceError(e) ??
                  context.bilingual(
                    'تعذر فتح التقرير.',
                    'Could not open the report.',
                  ),
            ),
          ),
        );
      }
    }
  }

  Future<void> history(CaseReport r) async {
    try {
      final attempts = await repo.shareHistory(r.id);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(
            context.bilingual('سجل محاولات المشاركة', 'Sharing attempts'),
          ),
          content: SizedBox(
            width: 560,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (attempts.isEmpty)
                    Text(
                      context.bilingual(
                        'لم تُسجل محاولات مشاركة؛ التقرير محفوظ فقط.',
                        'The report is saved. No sharing attempts have been recorded.',
                      ),
                    ),
                  for (final a in attempts)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        a.userConfirmedSentAt == null
                            ? shareStatusLabels[a.status]!
                            : context.bilingual(
                                'أكد المستخدم الإرسال؛ الوصول غير مؤكد',
                                'Sending was confirmed by the user. Delivery is unverified.',
                              ),
                      ),
                      subtitle: Text(
                        '${reportDate(a.createdAt)} ${a.createdAt.hour}:${a.createdAt.minute.toString().padLeft(2, '0')}\n${_channel(context, a.channel)} · ${a.format}\n${a.recipientSnapshot.isEmpty ? context.bilingual('المستلم يختاره المستخدم خارجيًا', 'Recipient is selected externally by the user') : a.recipientSnapshot}${a.actualTarget == null ? '' : '\n${context.bilingual('الوجهة التي أبلغ بها النظام', 'System-reported destination')}: ${a.actualTarget}'}',
                      ),
                      trailing:
                          a.actorId == repo.staff.id &&
                              a.userConfirmedSentAt == null &&
                              ['OPENED', 'UNAVAILABLE'].contains(a.status)
                          ? IconButton(
                              tooltip: context.bilingual(
                                'تأكيد الإرسال يدويًا',
                                'Confirm sending manually',
                              ),
                              icon: const Icon(Icons.task_alt),
                              onPressed: () async {
                                final confirmed = await showDialog<bool>(
                                  context: ctx,
                                  builder: (confirm) => AlertDialog(
                                    title: Text(
                                      context.bilingual(
                                        'هل أرسلت المستند بنفسك؟',
                                        'Did you send the document yourself?',
                                      ),
                                    ),
                                    content: Text(
                                      context.bilingual(
                                        'هذا إقرار منك بالإرسال، ولا يثبت وصول المستند أو قراءته.',
                                        'This records your confirmation that you sent the document. Delivery and reading remain unverified.',
                                      ),
                                    ),
                                    actions: [
                                      TextButton(
                                        onPressed: () =>
                                            Navigator.pop(confirm, false),
                                        child: Text(
                                          context.bilingual('رجوع', 'Back'),
                                        ),
                                      ),
                                      FilledButton(
                                        onPressed: () =>
                                            Navigator.pop(confirm, true),
                                        child: Text(
                                          context.bilingual(
                                            'نعم، أرسلته',
                                            'Yes, I sent it',
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                );
                                if (confirmed != true) return;
                                try {
                                  await repo.confirmReportSent(a.id);
                                  if (ctx.mounted) Navigator.pop(ctx);
                                } catch (_) {
                                  if (ctx.mounted) {
                                    ScaffoldMessenger.of(ctx).showSnackBar(
                                      SnackBar(
                                        content: Text(
                                          ctx.bilingual(
                                            'تعذر تسجيل التأكيد.',
                                            'Could not record confirmation.',
                                          ),
                                        ),
                                      ),
                                    );
                                  }
                                }
                              },
                            )
                          : null,
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(context.bilingual('إغلاق', 'Close')),
            ),
          ],
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              workspaceError(e) ??
                  context.bilingual(
                    'تعذر تحميل سجل المشاركة.',
                    'Could not load sharing history.',
                  ),
            ),
          ),
        );
      }
    }
  }

  String _channel(BuildContext context, String c) => context.bilingual(
      const {
        'NATIVE': 'نافذة المشاركة',
        'WHATSAPP': 'واتساب مباشر',
        'WHATSAPP_WEB': 'واتساب ويب',
        'SAVE': 'حفظ ملف',
        'COPY': 'نسخ نص',
        'PRINT': 'طباعة',
      }[c] ?? c,
      const {
        'NATIVE': 'Share sheet',
        'WHATSAPP': 'Direct WhatsApp',
        'WHATSAPP_WEB': 'WhatsApp Web',
        'SAVE': 'Save file',
        'COPY': 'Copy text',
        'PRINT': 'Print',
      }[c] ?? c,
    );
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(
        context.bilingual(
          'التقارير وسجل المشاركة',
          'Reports and sharing history',
        ),
      ),
    ),
    body: WorkspaceLoad(
      future: data,
      retry: () => setState(() => data = load()),
      buildData: (rows) => rows.isEmpty
          ? Center(
              child: Text(
                context.bilingual(
                  'لم تُحفظ تقارير بعد.',
                  'No saved reports yet.',
                ),
              ),
            )
          : ListView.builder(
              itemCount: rows.length,
              itemBuilder: (_, i) {
                final r = rows[i];
                final s = jsonDecode(r.snapshotJson) as Map<String, dynamic>;
                return ListTile(
                  leading: const Icon(Icons.article_outlined),
                  title: Text(s['title'] as String),
                  subtitle: Text(
                    context.bilingual(
                      '${reportDate(r.createdAt)} · ${s['lawyerName']}\nمحفوظ${r.includesFinance ? ' · يتضمن بيانات مالية' : ''}',
                      '${reportDate(r.createdAt)} · ${s['lawyerName']}\nSaved${r.includesFinance ? ' · includes financial data' : ''}',
                    ),
                  ),
                  onTap: () => open(r),
                  trailing: IconButton(
                    tooltip: context.bilingual(
                      'سجل المشاركة',
                      'Sharing history',
                    ),
                    icon: const Icon(Icons.history),
                    onPressed: () => history(r),
                  ),
                );
              },
            ),
    ),
  );
}
