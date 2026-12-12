import 'package:seneb_law/app/settings/appearance_settings.dart';
import 'package:seneb_law/core/validation/input_rules.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';

import '../../../core/database/app_repository.dart';
import '../../../core/database/database.dart';
import '../../shared/presentation/async_save_dialog.dart';
import '../../shared/presentation/workspace_load.dart';
import '../domain/office_models.dart';

class AssignmentScreen extends StatefulWidget {
  const AssignmentScreen({
    super.key,
    required this.recordId,
    required this.forCase,
  });
  final String recordId;
  final bool forCase;
  @override
  State<AssignmentScreen> createState() => _AssignmentScreenState();
}

class _AssignmentScreenState extends State<AssignmentScreen> {
  ScopedAppRepository get _repo =>
      context.read<AppRepository>() as ScopedAppRepository;
  Future<(List<AssignmentView>, List<OfficeLawyerEntity>)> _load() async => (
    await _repo.assignments(widget.recordId, forCase: widget.forCase),
    _repo.isOwner ? await _repo.getLawyers() : <OfficeLawyerEntity>[],
  );
  late var _data = _load();
  void _refresh() => setState(() => _data = _load());

  Future<void> _assign(List<OfficeLawyerEntity> members, bool hasLead) async {
    String? person;
    var role = widget.forCase ? 'ASSISTANT' : 'RESPONSIBLE';
    var replace = false;
    final reason = TextEditingController();
    try {
      final saved = await showAsyncSaveDialog(
        context: context,
        builder: (_) => AsyncSaveDialog(
          title: context.bilingual('إسناد جديد', 'New assignment'),
          errorMessage: workspaceError,
          content: StatefulBuilder(
            builder: (context, update) => SizedBox(
              width: 410,
              child: Column(
                children: [
                  DropdownButtonFormField<String>(
                    initialValue: person,
                    validator: (id) => id == null
                        ? context.bilingual(
                            'اختر عضو الفريق.',
                            'Choose a team member.',
                          )
                        : null,
                    isExpanded: true,
                    decoration: InputDecoration(
                      labelText: context.bilingual('عضو الفريق', 'Team member'),
                    ),
                    items: [
                      for (final member in members)
                        DropdownMenuItem(
                          value: member.id,
                          child: Text(
                            member.name,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: (id) => update(() => person = id),
                  ),
                  if (widget.forCase)
                    DropdownButtonFormField<String>(
                      initialValue: role,
                      decoration: InputDecoration(
                        labelText: context.bilingual('دور القضية', 'Case role'),
                      ),
                      items: [
                        DropdownMenuItem(
                          value: 'ASSISTANT',
                          child: Text(
                            context.bilingual(
                              'محامٍ مساعد',
                              'Assistant lawyer',
                            ),
                          ),
                        ),
                        DropdownMenuItem(
                          value: 'LEAD',
                          child: Text(
                            context.bilingual('محامٍ رئيسي', 'Lead lawyer'),
                          ),
                        ),
                      ],
                      onChanged: (value) => update(() => role = value!),
                    ),
                  if (hasLead && role == 'LEAD')
                    CheckboxListTile(
                      value: replace,
                      onChanged: (value) =>
                          update(() => replace = value ?? false),
                      title: Text(
                        context.bilingual(
                          'استبدال المحامي الرئيسي الحالي',
                          'Replace the current lead lawyer',
                        ),
                      ),
                    ),
                  TextFormField(
                    validator: InputRules.requiredText,
                    controller: reason,
                    decoration: InputDecoration(
                      labelText: context.bilingual(
                        'سبب الإسناد',
                        'Reason for assignment',
                      ),
                    ),
                  ),
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      context.bilingual('تاريخ السريان', 'Effective date'),
                    ),
                    subtitle: Text(
                      DateFormat('dd/MM/yyyy', 'en').format(DateTime.now()),
                    ),
                  ),
                ],
              ),
            ),
          ),
          validate: () => person == null
              ? context.bilingual('اختر عضو الفريق.', 'Choose a team member.')
              : reason.text.trim().isEmpty
              ? context.bilingual(
                  'اكتب سبب الإسناد.',
                  'Enter a reason for the assignment.',
                )
              : null,
          onSave: () async {
            await _repo.assign(
              widget.recordId,
              person!,
              forCase: widget.forCase,
              role: role,
              reason: reason.text,
              replaceLead: replace,
            );
            return true;
          },
        ),
      );
      if (mounted && saved == true) _refresh();
    } finally {
      reason.dispose();
    }
  }

  Future<void> _end(AssignmentView assignment) async {
    final reason = TextEditingController();
    try {
      final saved = await showAsyncSaveDialog(
        context: context,
        builder: (_) => AsyncSaveDialog(
          title: context.bilingual(
            'إنهاء إسناد ${assignment.name}',
            'End assignment for ${assignment.name}',
          ),
          errorMessage: workspaceError,
          content: Column(
            children: [
              Text(
                context.bilingual(
                  'قد تتغير صلاحية هذا المستخدم في عرض بيانات الموكل أو القضية.',
                  'This may change the user’s access to client or case information.',
                ),
              ),
              TextFormField(
                validator: InputRules.requiredText,
                controller: reason,
                decoration: InputDecoration(
                  labelText: context.bilingual(
                    'سبب الإنهاء',
                    'Reason for ending assignment',
                  ),
                ),
              ),
            ],
          ),
          validate: () => reason.text.trim().isEmpty
              ? context.bilingual(
                  'اكتب سبب الإنهاء.',
                  'Enter a reason for ending the assignment.',
                )
              : null,
          onSave: () async {
            await _repo.endAssignment(
              widget.recordId,
              assignment.id,
              forCase: widget.forCase,
              reason: reason.text,
            );
            return true;
          },
        ),
      );
      if (mounted && saved == true) _refresh();
    } finally {
      reason.dispose();
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(
        widget.forCase
            ? context.bilingual('إسناد القضية', 'Case assignments')
            : context.bilingual('إسناد الموكل', 'Client assignments'),
      ),
    ),
    body: WorkspaceLoad(
      future: _data,
      retry: _refresh,
      buildData: (d) {
        final (rows, members) = d;
        final active = rows.where((a) => a.endedAt == null).toList();
        final ended = rows.where((a) => a.endedAt != null).toList();
        return ListView(
          padding: const EdgeInsets.all(12),
          children: [
            if (_repo.isOwner && _repo.canEdit)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: FilledButton.icon(
                  onPressed: members.isEmpty
                      ? null
                      : () => _assign(
                          members,
                          active.any((a) => a.role == 'LEAD'),
                        ),
                  icon: const Icon(Icons.person_add),
                  label: Text(
                    context.bilingual('إسناد جديد', 'New assignment'),
                  ),
                ),
              ),
            ListTile(
              title: Text(
                context.bilingual('الإسنادات الحالية', 'Current assignments'),
              ),
            ),
            if (active.isEmpty)
              ListTile(
                title: Text(
                  context.bilingual(
                    'لا توجد إسنادات حالية.',
                    'No current assignments.',
                  ),
                ),
              ),
            for (final row in active) _tile(row),
            const Divider(),
            ListTile(
              title: Text(
                context.bilingual('سجل الإسنادات المنتهية', 'Past assignments'),
              ),
            ),
            if (ended.isEmpty)
              ListTile(
                title: Text(
                  context.bilingual(
                    'لا توجد إسنادات منتهية.',
                    'No past assignments.',
                  ),
                ),
              ),
            for (final row in ended) _tile(row),
          ],
        );
      },
    ),
  );

  Widget _tile(AssignmentView row) => Card(
    child: ListTile(
      title: Text(row.name),
      subtitle: Text(
        [
          switch (row.role) {
            'LEAD' => context.bilingual('محامٍ رئيسي', 'Lead lawyer'),
            'ASSISTANT' => context.bilingual('محامٍ مساعد', 'Assistant lawyer'),
            _ => context.bilingual('مسؤول عن الموكل', 'Assigned to client'),
          },
          if (row.startedAt != null)
            'بدأ ${DateFormat('dd/MM/yyyy', 'en').format(row.startedAt!.toLocal())}'
          else
            context.bilingual('تاريخ البدء غير معروف', 'Start date unknown'),
          if (row.endedAt != null)
            'انتهى ${DateFormat('dd/MM/yyyy', 'en').format(row.endedAt!.toLocal())}',
          if (row.reason != null) row.reason!,
        ].join(' · '),
      ),
      trailing: row.endedAt == null && _repo.isOwner && _repo.canEdit
          ? IconButton(
              tooltip: context.bilingual('إنهاء الإسناد', 'End assignment'),
              icon: const Icon(Icons.person_remove_outlined),
              onPressed: () => _end(row),
            )
          : null,
    ),
  );
}
