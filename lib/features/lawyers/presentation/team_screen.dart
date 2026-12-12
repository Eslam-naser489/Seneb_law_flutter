import 'package:seneb_law/app/settings/appearance_settings.dart';
import 'package:seneb_law/core/validation/input_rules.dart';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../core/database/app_repository.dart';
import '../../../core/database/database.dart';
import '../../../core/security/pin_hasher.dart';
import '../../shared/presentation/async_save_dialog.dart';
import '../../shared/presentation/workspace_load.dart';
import '../domain/office_models.dart';

class TeamScreen extends StatefulWidget {
  const TeamScreen({super.key});
  @override
  State<TeamScreen> createState() => _TeamScreenState();
}

class _TeamScreenState extends State<TeamScreen> {
  ScopedAppRepository get _repo =>
      context.read<AppRepository>() as ScopedAppRepository;
  late Future<List<StaffProfile>> _data = _repo.team();
  void _refresh() => setState(() => _data = _repo.team());

  Future<void> _edit([StaffProfile? existing]) async {
    final person = existing?.person;
    final name = TextEditingController(text: person?.name);
    final phone = TextEditingController(text: person?.phone);
    final email = TextEditingController(text: person?.email);
    final bar = TextEditingController(text: person?.barRegistrationNumber);
    final pin = TextEditingController();
    final confirm = TextEditingController();
    List<int>? photo;
    var removePhoto = false;
    var role = person == null
        ? OfficeRole.lawyer
        : OfficeRole.parse(person.role);
    try {
      final saved = await showAsyncSaveDialog(
        context: context,
        builder: (_) => AsyncSaveDialog(
          title: person == null
              ? context.bilingual(
                  'إضافة عضو لفريق المكتب',
                  'Add office team member',
                )
              : context.bilingual('تعديل بيانات العضو', 'Edit team member'),
          errorMessage: workspaceError,
          content: SizedBox(
            width: 430,
            child: Column(
              children: [
                StatefulBuilder(
                  builder: (context, update) {
                    final current =
                        photo ?? (removePhoto ? null : existing?.photo);
                    return Wrap(
                      spacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        _avatar(current),
                        TextButton(
                          onPressed: () async {
                            try {
                              final selection = await FilePicker.pickFile(
                                type: FileType.custom,
                                allowedExtensions: ['png', 'jpg', 'jpeg'],
                                dialogTitle: context.bilingual(
                                  'اختر صورة العضو',
                                  'Choose team member photo',
                                ),
                              );
                              if (selection?.path == null || !context.mounted) {
                                return;
                              }
                              final file = File(selection!.path!);
                              final size = await file.length();
                              if (size > 512 * 1024) {
                                throw const OfficeFailure(
                                  'حجم الصورة يتجاوز ٥١٢ كيلوبايت.',
                                );
                              }
                              final bytes = await file
                                  .openRead(0, size)
                                  .expand((chunk) => chunk)
                                  .toList();
                              if (context.mounted) {
                                update(() {
                                  photo = bytes;
                                  removePhoto = false;
                                });
                              }
                            } catch (error) {
                              if (context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      workspaceError(error) ??
                                          'تعذر قراءة الصورة.',
                                    ),
                                  ),
                                );
                              }
                            }
                          },
                          child: Text(
                            context.bilingual('اختيار صورة', 'Choose photo'),
                          ),
                        ),
                        if (current != null)
                          TextButton(
                            onPressed: () => update(() {
                              photo = null;
                              removePhoto = true;
                            }),
                            child: Text(
                              context.bilingual('إزالة الصورة', 'Remove photo'),
                            ),
                          ),
                      ],
                    );
                  },
                ),
                TextFormField(
                  validator: InputRules.name,
                  controller: name,
                  decoration: InputDecoration(
                    labelText: context.bilingual('الاسم', 'Name'),
                  ),
                ),
                TextFormField(
                  validator: InputRules.phone,
                  controller: phone,
                  textDirection: TextDirection.ltr,
                  keyboardType: TextInputType.phone,
                  decoration: InputDecoration(
                    labelText: context.bilingual('الهاتف', 'Phone'),
                  ),
                ),
                TextFormField(
                  validator: InputRules.email,
                  controller: email,
                  textDirection: TextDirection.ltr,
                  keyboardType: TextInputType.emailAddress,
                  decoration: InputDecoration(
                    labelText: context.bilingual('البريد الإلكتروني', 'Email'),
                  ),
                ),
                TextFormField(
                  validator: (v) =>
                      v == null ||
                          v.trim().isEmpty ||
                          RegExp(r'[0-9]').hasMatch(PinHasher.normalize(v))
                      ? null
                      : 'أدخل رقم القيد بالنقابة.',
                  controller: bar,
                  textDirection: TextDirection.ltr,
                  decoration: InputDecoration(
                    labelText: context.bilingual(
                      'رقم القيد بالنقابة',
                      'Bar registration number',
                    ),
                  ),
                ),
                DropdownButtonFormField<OfficeRole>(
                  initialValue: role,
                  decoration: InputDecoration(
                    labelText: context.bilingual('دور المكتب', 'Office role'),
                  ),
                  items: [
                    for (final option in OfficeRole.values.where(
                      (r) => role == OfficeRole.owner
                          ? r == role
                          : r != OfficeRole.owner,
                    ))
                      DropdownMenuItem(
                        value: option,
                        child: Text(option.label),
                      ),
                  ],
                  onChanged: role == OfficeRole.owner
                      ? null
                      : (value) => role = value!,
                ),
                if (person == null) ...[
                  _pinField(
                    pin,
                    context.bilingual('رقم سري مؤقت', 'Temporary PIN'),
                  ),
                  _pinField(
                    confirm,
                    context.bilingual(
                      'تأكيد الرقم المؤقت',
                      'Confirm temporary PIN',
                    ),
                    match: pin,
                  ),
                ],
              ],
            ),
          ),
          validate: () {
            if (name.text.trim().isEmpty) {
              return context.bilingual('أدخل الاسم.', 'Enter a name.');
            }
            if (person == null && !PinHasher.valid(pin.text)) {
              return 'أدخل رقمًا سريًا من ٦ إلى ١٢ رقمًا.';
            }
            if (person == null &&
                PinHasher.normalize(pin.text) !=
                    PinHasher.normalize(confirm.text)) {
              return context.bilingual(
                'الرقمان غير متطابقين.',
                'The PINs do not match.',
              );
            }
            return null;
          },
          onSave: () async {
            await _repo.saveStaff(
              StaffInput(
                name: name.text,
                role: role,
                phone: phone.text,
                email: email.text,
                barNumber: bar.text,
              ),
              id: person?.id,
              initialPin: pin.text,
              photo: photo,
              removePhoto: removePhoto,
            );
            return true;
          },
        ),
      );
      if (mounted && saved == true) _refresh();
    } finally {
      for (final controller in [name, phone, email, bar, pin, confirm]) {
        controller.dispose();
      }
    }
  }

  Future<void> _reset(StaffProfile profile) async {
    final ownerPin = TextEditingController();
    final pin = TextEditingController();
    final confirm = TextEditingController();
    final reason = TextEditingController();
    try {
      final saved = await showAsyncSaveDialog(
        context: context,
        builder: (_) => AsyncSaveDialog(
          title: context.bilingual('تعيين رقم سري مؤقت', 'Set temporary PIN'),
          errorMessage: workspaceError,
          content: SizedBox(
            width: 400,
            child: Column(
              children: [
                Text(profile.person.name),
                _pinField(
                  ownerPin,
                  context.bilingual(
                    'الرقم السري لمالك المكتب',
                    'Office owner PIN',
                  ),
                ),
                _pinField(
                  pin,
                  context.bilingual('الرقم المؤقت الجديد', 'New temporary PIN'),
                ),
                _pinField(
                  confirm,
                  context.bilingual(
                    'تأكيد الرقم المؤقت',
                    'Confirm temporary PIN',
                  ),
                  match: pin,
                ),
                TextFormField(
                  validator: InputRules.requiredText,
                  controller: reason,
                  decoration: InputDecoration(
                    labelText: context.bilingual(
                      'سبب التعيين',
                      'Reason for reset',
                    ),
                  ),
                ),
              ],
            ),
          ),
          validate: () {
            if (!PinHasher.valid(ownerPin.text) || !PinHasher.valid(pin.text)) {
              return 'أدخل رقمًا من ٦ إلى ١٢ رقمًا.';
            }
            if (PinHasher.normalize(pin.text) !=
                PinHasher.normalize(confirm.text)) {
              return context.bilingual(
                'الرقمان غير متطابقين.',
                'The PINs do not match.',
              );
            }
            if (reason.text.trim().isEmpty) {
              return context.bilingual('اكتب السبب.', 'Enter a reason.');
            }
            return null;
          },
          onSave: () async {
            await _repo.resetStaffPin(
              profile.person.id,
              ownerPin.text,
              pin.text,
              reason.text,
            );
            return true;
          },
        ),
      );
      if (mounted && saved == true) _refresh();
    } finally {
      for (final controller in [ownerPin, pin, confirm, reason]) {
        controller.dispose();
      }
    }
  }

  Future<void> _toggle(StaffProfile profile) async {
    final reason = TextEditingController();
    try {
      final saved = await showAsyncSaveDialog(
        context: context,
        builder: (_) => AsyncSaveDialog(
          title: profile.person.isActive
              ? context.bilingual('إيقاف الحساب', 'Deactivate account')
              : context.bilingual('تفعيل الحساب', 'Activate account'),
          errorMessage: workspaceError,
          content: TextFormField(
            validator: InputRules.requiredText,
            controller: reason,
            decoration: InputDecoration(
              labelText: context.bilingual('السبب', 'Reason'),
            ),
          ),
          validate: () => reason.text.trim().isEmpty
              ? context.bilingual('اكتب السبب.', 'Enter a reason.')
              : null,
          onSave: () async {
            await _repo.setStaffActive(
              profile.person.id,
              !profile.person.isActive,
              reason.text,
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
      title: Text(context.bilingual('فريق المكتب', 'Office team')),
    ),
    floatingActionButton: !_repo.canEdit ? null : FloatingActionButton.extended(
      onPressed: _edit,
      icon: const Icon(Icons.person_add),
      label: Text(context.bilingual('إضافة عضو', 'Add team member')),
    ),
    body: WorkspaceLoad(
      future: _data,
      retry: _refresh,
      buildData: (profiles) => ListView(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 88),
        children: [
          if (profiles.length == 1)
            ListTile(
              title: Text(
                context.bilingual(
                  'لم تُضف أعضاء آخرين لفريق المكتب.',
                  'There are no other team members yet.',
                ),
              ),
            ),
          for (final profile in profiles)
            Card(
              child: ListTile(
                leading: _avatar(profile.photo),
                title: Text(profile.person.name),
                subtitle: Text(
                  '${OfficeRole.parse(profile.person.role).label} · '
                  '${profile.person.isActive ? 'نشط' : 'غير نشط'} · '
                  '${!profile.hasPin
                      ? 'يلزم ضبط رقم سري'
                      : profile.mustChangePin
                      ? 'رقم مؤقت'
                      : 'رقم سري مفعّل'}',
                ),
                onTap: () => context.push(
                  '/team/${Uri.encodeComponent(profile.person.id)}/workload',
                ),
                trailing: !_repo.canEdit ? null : PopupMenuButton<String>(
                  onSelected: (action) {
                    if (action == 'edit') _edit(profile);
                    if (action == 'pin') _reset(profile);
                    if (action == 'active') _toggle(profile);
                  },
                  itemBuilder: (_) => [
                    PopupMenuItem(
                      value: 'edit',
                      child: Text(
                        context.bilingual('تعديل البيانات', 'Edit details'),
                      ),
                    ),
                    if (profile.person.role != OfficeRole.owner.code) ...[
                      PopupMenuItem(
                        value: 'pin',
                        child: Text(
                          context.bilingual(
                            'تعيين رقم سري مؤقت',
                            'Set temporary PIN',
                          ),
                        ),
                      ),
                      PopupMenuItem(
                        value: 'active',
                        child: Text(
                          profile.person.isActive
                              ? context.bilingual('إيقاف', 'Deactivate')
                              : context.bilingual('تفعيل', 'Activate'),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
        ],
      ),
    ),
  );
}

Widget _pinField(
  TextEditingController controller,
  String label, {
  TextEditingController? match,
}) => TextFormField(
  validator: (v) => !PinHasher.valid(v ?? '')
      ? 'الرقم السري من ٦ إلى ١٢ رقمًا.'
      : match != null &&
            PinHasher.normalize(v!) != PinHasher.normalize(match.text)
      ? 'تأكيد الرقم لا يطابق الرقم الجديد.'
      : null,
  controller: controller,
  obscureText: true,
  enableSuggestions: false,
  autocorrect: false,
  keyboardType: TextInputType.number,
  maxLength: 12,
  textDirection: TextDirection.ltr,
  decoration: InputDecoration(labelText: label),
);

Widget _avatar(List<int>? bytes) => CircleAvatar(
  child: bytes == null
      ? const Icon(Icons.person)
      : ClipOval(
          child: Image.memory(
            Uint8List.fromList(bytes),
            width: 40,
            height: 40,
            fit: BoxFit.cover,
            cacheWidth: 100,
            errorBuilder: (_, _, _) => const Icon(Icons.person),
          ),
        ),
);

class WorkloadScreen extends StatefulWidget {
  const WorkloadScreen({super.key, required this.staffId});
  final String staffId;
  @override
  State<WorkloadScreen> createState() => _WorkloadScreenState();
}

class _WorkloadScreenState extends State<WorkloadScreen> {
  Future<({List<ClientEntity> clients, int activeCases, int upcomingSessions})>
  _load() => (context.read<AppRepository>() as ScopedAppRepository).workload(
    widget.staffId,
  );
  late var _data = _load();

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(context.bilingual('عبء العمل', 'Workload'))),
    body: WorkspaceLoad(
      future: _data,
      retry: () => setState(() => _data = _load()),
      buildData: (d) => ListView(
        children: [
          ListTile(
            title: Text(context.bilingual('القضايا النشطة', 'Active cases')),
            trailing: Text('${d.activeCases}'),
          ),
          ListTile(
            title: Text(
              context.bilingual('الجلسات القادمة', 'Upcoming hearings'),
            ),
            trailing: Text('${d.upcomingSessions}'),
          ),
          const Divider(),
          ListTile(
            title: Text(
              context.bilingual('الموكلون المسندون', 'Assigned clients'),
            ),
          ),
          if (d.clients.isEmpty)
            ListTile(
              title: Text(
                context.bilingual(
                  'لا توجد إسنادات مباشرة لموكلين.',
                  'No clients are assigned directly.',
                ),
              ),
            ),
          for (final client in d.clients)
            ListTile(
              title: Text(client.name),
              subtitle: client.isArchived
                  ? Text(context.bilingual('مؤرشف', 'Archived'))
                  : null,
              onTap: () =>
                  context.push('/client/${Uri.encodeComponent(client.id)}'),
            ),
        ],
      ),
    ),
  );
}
