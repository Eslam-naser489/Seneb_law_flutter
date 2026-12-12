import 'package:flutter/material.dart';
import '../../features/sync/office_sync.dart';
import 'appearance_settings.dart';

class OfficeSyncTile extends StatelessWidget {
  const OfficeSyncTile({super.key, required this.sync});
  final OfficeSync sync;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: sync,
    builder: (context, state, _) {
      final tr = context.bilingual;
      final last = sync.lastSuccess;
      final message = switch (state) {
        SyncState.synced => tr(
          'بيانات المكتب والمرفقات متزامنة',
          'Office data and attachments synced',
        ),
        SyncState.running => tr(
          'جارٍ التحقق من التعديلات…',
          'Checking for changes…',
        ),
        SyncState.waiting => tr('تعديلات بانتظار المزامنة', 'Changes pending'),
        SyncState.conflict => tr(
          'تعارض بين الجهازين. احتفظ بنسخة احتياطية من كل جهاز قبل متابعة التعديل.',
          'Conflicting changes. Back up both devices before editing further.',
        ),
        SyncState.tooLarge => tr(
          'تجاوز حجم النسخة المضغوطة ٣٦ ميجابايت. لم يتم الرفع.',
          'Compressed office exceeds 36 MiB. Upload paused.',
        ),
        SyncState.failed => tr(
          'تعذرت المزامنة. بياناتك المحلية محفوظة وسنعيد المحاولة.',
          'Sync failed. Local data is saved. Retrying automatically.',
        ),
      };
      return Card(
        child: Column(
          children: [
            ListTile(
              leading: Icon(
                state == SyncState.synced
                    ? Icons.cloud_done_outlined
                    : Icons.cloud_sync_outlined,
              ),
              title: Text(tr('مزامنة المكتب', 'Office sync')),
              subtitle: Text(message),
            ),
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(16, 0, 16, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      last == null
                          ? tr(
                              'لا توجد مزامنة مؤكدة في هذه الجلسة',
                              'No confirmed sync this session',
                            )
                          : '${tr("آخر مزامنة", "Last synced")} ${TimeOfDay.fromDateTime(last).format(context)}',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                  TextButton.icon(
                    onPressed: state == SyncState.running ? null : sync.syncNow,
                    icon: const Icon(Icons.sync),
                    label: Text(tr('مزامنة الآن', 'Sync now')),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    },
  );
}
