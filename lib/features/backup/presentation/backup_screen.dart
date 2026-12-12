import 'package:seneb_law/app/settings/appearance_settings.dart';
import 'dart:io';
import 'archive_picker.dart';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import 'package:seneb_law/app/theme/app_widgets.dart';
import 'package:seneb_law/core/database/app_repository.dart';
import 'package:seneb_law/core/storage/backup_service.dart';

class RecoveryDetails extends InheritedWidget {
  const RecoveryDetails({super.key, required this.phrase, required this.pin, required super.child});
  final String? phrase;
  final String? pin;

  @override
  bool updateShouldNotify(RecoveryDetails oldWidget) =>
      oldWidget.phrase != phrase || oldWidget.pin != pin;
}

class BackupScreen extends StatefulWidget {
  const BackupScreen({super.key});
  @override
  State<BackupScreen> createState() => _BackupScreenState();
}

class _BackupScreenState extends State<BackupScreen> {
  bool _busy = false;
  String? _message;

  Future<void> _run(Future<String?> Function() operation) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final message = await operation();
      if (mounted) setState(() => _message = message);
    } catch (_) {
      if (mounted) {
        setState(
          () => _message =
              'تعذرت العملية. لم تُستبدل بيانات التطبيق. '
              'راجع صلاحية المجلد وسلامة النسخة والملفات.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<String?> _export(AppRepository repository) async {
    if (repository is ScopedAppRepository && Platform.isAndroid) {
      final tmp = await Directory.systemTemp.createTemp('seneb-export-');
      try {
        final archive = await repository.exportVault(tmp);
        if (!mounted) return null;
        final saved = await FilePicker.saveFile(
          fileName: p.basename(archive.path),
          bytes: await archive.readAsBytes(),
        );
        return saved == null ? null : 'تم حفظ النسخة المشفرة.';
      } finally {
        await tmp.delete(recursive: true);
      }
    }
    final path = await FilePicker.getDirectoryPath(
      dialogTitle: 'اختر مجلد حفظ النسخة',
    );
    if (path == null) return null;
    if (repository is ScopedAppRepository) {
      final file = await repository.exportVault(Directory(path));
      return 'تم فحص النسخة المشفرة وحفظها في:\n${file.path}';
    }
    final result = await repository.createBackup(Directory(path));
    return result.isComplete
        ? 'تم إنشاء نسخة وفحص سلامتها في:\n${result.directory.path}'
        : 'النسخة غير مكتملة: ${result.missingDocumentIds.length} مستند غير متاح. '
              'لا تعتمد عليها لاستعادة جميع الملفات.\n${result.directory.path}';
  }

  Future<String?> _restore(AppRepository repository) async {
    if (repository is ScopedAppRepository) {
      return withPickedArchive<String?>((archive) async {
        if (!mounted) return null;
        final dest = Platform.isAndroid
            ? repository.storageRoot?.path
            : await FilePicker.getDirectoryPath(
                dialogTitle: 'اختر مكان الاستعادة المستقلة',
              );
        if (dest == null || !mounted) return null;
        final restored = await repository.verifyVault(
          archive,
          Directory(p.join(dest, 'restored-${const Uuid().v4()}')),
        );
        return 'تم فحص النسخة واستعادتها في ${restored.path}';
      });
    }
    final source = await FilePicker.getDirectoryPath(
      dialogTitle: 'اختر مجلد النسخة المحتوي على manifest.json',
    );
    if (source == null || !mounted) return null;
    final destination = await FilePicker.getDirectoryPath(
      dialogTitle: 'اختر مجلد الاستعادة التجريبية',
    );
    if (destination == null || !mounted) return null;
    final backup = Directory(source);
    final output = Directory(
      p.join(destination, 'restored-${const Uuid().v4()}'),
    );
    final restored = await BackupService().restoreIsolated(
      backup: backup,
      destination: output,
    );
    return 'نجح فحص النسخة واستعادتها إلى مجلد مستقل. '
        'لم تتغير قاعدة التطبيق الحالية.\n${restored.path}';
  }

  @override
  Widget build(BuildContext context) {
    final repository = context.read<AppRepository>();
    final recovery = context.dependOnInheritedWidgetOfExactType<RecoveryDetails>();
    return PopScope(
      canPop: !_busy,
      child: Scaffold(
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        appBar: AppBar(title: Text(context.bilingual('النسخ الاحتياطي والتحقق', 'Backup and verification'))),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: ListView(
              padding: const EdgeInsets.all(24),
              children: [
                AppCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      AppSectionHeader(title: context.bilingual('النسخ الاحتياطي والأرشيف', 'Backup and archive')),
                      Text(
                        context.bilingual('احتفظ بملف النسخة المشفرة وعبارة الاستعادة في مكانين منفصلين. تشمل النسخة قاعدة المكتب والمرفقات.', 'Keep the encrypted backup and recovery phrase in separate places. The backup contains office data and attachments.'),
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                          fontSize: 13,
                          height: 1.5,
                        ),
                      ),
                      if (recovery?.phrase != null)
                        TextButton.icon(
                          icon: const Icon(Icons.key),
                          label: Text(context.bilingual('عرض بيانات الاستعادة', 'Show recovery details')),
                          onPressed: () => showDialog<void>(
                            context: context,
                            builder: (ctx) => AlertDialog(
                              title: Text(ctx.bilingual('بيانات الاستعادة', 'Recovery details')),
                              content: SingleChildScrollView(child: Column(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(ctx.bilingual('عبارة استعادة المكتب', 'Office recovery phrase')),
                                  SelectableText(recovery!.phrase!, textDirection: TextDirection.ltr),
                                  if (recovery.pin != null) ...[
                                    const SizedBox(height: 16),
                                    Text(ctx.bilingual('رقم المالك لإدارة الفريق', 'Owner PIN for staff management')),
                                    SelectableText(recovery.pin!, textDirection: TextDirection.ltr),
                                  ],
                                ],
                              )),
                              actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: Text(ctx.bilingual('إغلاق','Close')))],
                            ),
                          ),
                        ),
                      const SizedBox(height: 20),
                      Row(
                        children: [
                          Expanded(
                            child: AppButton(
                              onPressed: _busy
                                  ? null
                                  : () => _run(() => _export(repository)),
                              isLoading: _busy,
                              icon: Icons.backup_outlined,
                              label: context.bilingual('إنشاء نسخة احتياطية', 'Create backup'),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: _busy
                                  ? null
                                  : () => _run(() => _restore(repository)),
                              icon: const Icon(Icons.fact_check_outlined),
                              label: Text(
                                context.bilingual('استعادة تجريبية إلى مجلد جديد', 'Test restore to a new folder'),
                              ),
                              style: OutlinedButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 14,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Text(
                        context.bilingual('الاستعادة التجريبية تفحص الملفات وتنسخ البيانات فقط؛ ولا تستبدل القاعدة المفتوحة أو تفعّل الحسابات الجديدة.', 'A test restore verifies files and copies the data to a separate folder. Your open database and active accounts stay intact.'),
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
                if (_busy) ...[
                  const SizedBox(height: 16),
                  const LinearProgressIndicator(),
                ],
                if (_message != null) ...[
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.surface,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    child: SelectableText(
                      _message!,
                      style: TextStyle(
                        fontSize: 14,
                        height: 1.5,
                        color: Theme.of(context).colorScheme.onSurface,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
