import 'package:seneb_law/app/settings/appearance_settings.dart';
import 'package:flutter/material.dart';

import '../../../app/theme/app_widgets.dart';
import '../../../core/database/app_repository.dart';
import '../../../core/utils/pdf_helper.dart';
import '../../../core/validation/input_rules.dart';
import '../../shared/presentation/async_save_dialog.dart';
import '../../shared/presentation/workspace_load.dart';

class DailyCourtRoll extends StatelessWidget {
  const DailyCourtRoll({
    super.key,
    required this.sessions,
    required this.workspace,
    required this.reload,
  });
  final List<SessionWithDetails> sessions;
  final ScopedAppRepository? workspace;
  final Future<void> Function() reload;

  String _appointment(MaterialLocalizations dates, DateTime date) => [
    dates.formatCompactDate(date),
    if (date.hour != 0 || date.minute != 0)
      dates.formatTimeOfDay(TimeOfDay.fromDateTime(date)),
  ].join(' · ');

  Future<void> _record(BuildContext context, SessionWithDetails item) async {
    final repo = workspace!;
    final row = item.session;
    final decision = TextEditingController(text: row.decision);
    final reason = TextEditingController();
    final first = DateTime(
      row.sessionDate.year,
      row.sessionDate.month,
      row.sessionDate.day + 1,
    );
    DateTime? next = item.nextHearing?.sessionDate;
    bool nextTimed = item.nextHearing?.timeSpecified ?? false;
    try {
      final saved = await showAsyncSaveDialog(
        context: context,
        builder: (_) => AsyncSaveDialog(
          title: context.bilingual(
            'قرار الجلسة · ${item.caseEntity.caseNumber}',
            'Hearing decision · ${item.caseEntity.caseNumber}',
          ),
          content: StatefulBuilder(
            builder: (context, update) => Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  controller: decision,
                  validator: InputRules.requiredText,
                  maxLines: 3,
                  decoration: InputDecoration(
                    labelText: context.bilingual(
                      'قرار الجلسة',
                      'Hearing decision',
                    ),
                  ),
                ),
                if ((row.decision ?? '').trim().isNotEmpty)
                  TextFormField(
                    controller: reason,
                    validator: InputRules.requiredText,
                    decoration: InputDecoration(
                      labelText: context.bilingual(
                        'سبب التغيير',
                        'Reason for the change',
                      ),
                    ),
                  ),
                Row(
                  children: [
                    Expanded(
                      child: TextButton.icon(
                        icon: const Icon(Icons.event),
                        label: Text(
                          next == null
                              ? context.bilingual(
                                  'تحديد ميعاد التأجيل (اختياري)',
                                  'Set the next hearing date (optional)',
                                )
                              : context.bilingual(
                                  'الجلسة التالية: ${MaterialLocalizations.of(context).formatCompactDate(next!)}',
                                  'Next hearing: ${MaterialLocalizations.of(context).formatCompactDate(next!)}',
                                ),
                        ),
                        onPressed: () async {
                          final last = DateTime(first.year + 100, 12, 31);
                          final picked = await showDatePicker(
                            context: context,
                            firstDate: first,
                            initialDate: next ?? first,
                            lastDate: next != null && next!.isAfter(last)
                                ? next!
                                : last,
                          );
                          if (context.mounted && picked != null) {
                            update(
                              () => next = DateTime(
                                picked.year,
                                picked.month,
                                picked.day,
                                next?.hour ?? 0,
                                next?.minute ?? 0,
                              ),
                            );
                          }
                        },
                      ),
                    ),
                    if (next != null && item.nextHearing == null)
                      IconButton(
                        tooltip: context.bilingual('مسح الميعاد', 'Clear date'),
                        icon: const Icon(Icons.clear),
                        onPressed: () => update(() => next = null),
                      ),
                  ],
                ),
                if (next != null)
                  TextButton.icon(
                    icon: const Icon(Icons.schedule),
                    label: Text(
                      !nextTimed && next!.hour == 0 && next!.minute == 0
                          ? context.bilingual(
                              'تحديد ساعة الجلسة (اختياري)',
                              'Set hearing time (optional)',
                            )
                          : TimeOfDay.fromDateTime(next!).format(context),
                    ),
                    onPressed: () async {
                      final date = next!;
                      final time = await showTimePicker(
                        context: context,
                        initialTime: date.hour == 0 && date.minute == 0
                            ? const TimeOfDay(hour: 9, minute: 0)
                            : TimeOfDay.fromDateTime(date),
                      );
                      if (time != null && context.mounted) {
                        nextTimed = true;
                        update(
                          () => next = DateTime(
                            date.year,
                            date.month,
                            date.day,
                            time.hour,
                            time.minute,
                          ),
                        );
                      }
                    },
                  ),
              ],
            ),
          ),
          validate: () => null,
          errorMessage: workspaceError,
          onSave: () async {
            await repo.recordHearingResult(
              sessionId: row.id,
              revision: row.revision,
              decision: decision.text,
              reason: reason.text.trim().isEmpty
                  ? context.bilingual(
                      'تسجيل قرار الجلسة',
                      'Record hearing decision',
                    )
                  : reason.text,
              nextDate: next,
              nextTimeSpecified: nextTimed,
              nextRevision: item.nextHearing?.revision,
            );
            return true;
          },
        ),
      );
      if (saved == true && context.mounted) await reload();
    } finally {
      decision.dispose();
      reason.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    final groups = <String, List<SessionWithDetails>>{};
    for (final item in sessions) {
      final court = item.session.courtLocation.trim();
      (groups[court.isEmpty
                  ? context.bilingual('محكمة غير محددة', 'Court unspecified')
                  : court] ??=
              [])
          .add(item);
    }
    final courts = groups.keys.toList()..sort();
    final dates = MaterialLocalizations.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppSectionHeader(
          title: context.bilingual('رول جلسات اليوم', 'Today’s court list'),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                tooltip: context.bilingual('تحديث الرول', 'Refresh court list'),
                icon: const Icon(Icons.refresh),
                onPressed: reload,
              ),
              if (sessions.isNotEmpty)
                IconButton(
                  tooltip: context.bilingual('طباعة الأجندة', 'Print agenda'),
                  icon: const Icon(Icons.print_outlined),
                  onPressed: () => PdfHelper.printDailyAgenda(
                    [for (final c in courts) ...groups[c]!],
                    context.bilingual('رول جلسات اليوم', 'Today’s court list'),
                    DateTime.now(),
                  ),
                ),
            ],
          ),
        ),
        if (sessions.isEmpty)
          AppEmptyState(
            icon: Icons.event_available_outlined,
            title: context.bilingual(
              'لا توجد جلسات مسجلة لليوم.',
              'No hearings recorded for today.',
            ),
          ),
        for (final court in courts) ...[
          Text(court, style: Theme.of(context).textTheme.titleMedium),
          for (final item in groups[court]!)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      context.bilingual(
                        'قضية ${item.caseEntity.caseNumber} · ${item.client.name}',
                        'Case ${item.caseEntity.caseNumber} · ${item.client.name}',
                      ),
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    Text(
                      [
                        if (item.session.sessionDate.hour != 0 ||
                            item.session.sessionDate.minute != 0)
                          dates.formatTimeOfDay(
                            TimeOfDay.fromDateTime(item.session.sessionDate),
                          ),
                        if ((item.session.circleNumber ?? '').isNotEmpty)
                          context.bilingual(
                            'دائرة ${item.session.circleNumber}',
                            'Chamber ${item.session.circleNumber}',
                          ),
                        item.caseEntity.status,
                      ].join(' · '),
                    ),
                    if ((item.session.decision ?? '').isNotEmpty)
                      Text(
                        context.bilingual(
                          'القرار: ${item.session.decision}',
                          'Decision: ${item.session.decision}',
                        ),
                      ),
                    if (item.nextHearing != null)
                      Text(
                        context.bilingual(
                          'الجلسة التالية: ${_appointment(dates, item.nextHearing!.sessionDate)}',
                          'Next hearing: ${_appointment(dates, item.nextHearing!.sessionDate)}',
                        ),
                      ),
                    if (workspace?.canEdit == true)
                      TextButton.icon(
                        onPressed: () => _record(context, item),
                        icon: const Icon(Icons.edit_calendar_outlined),
                        label: Text(
                          context.bilingual(
                            'تسجيل القرار والميعاد',
                            'Record decision and next hearing',
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
        ],
      ],
    );
  }
}
