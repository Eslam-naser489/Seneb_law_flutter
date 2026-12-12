import 'package:seneb_law/app/settings/appearance_settings.dart';
import 'package:seneb_law/core/validation/input_rules.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:seneb_law/app/theme/app_colors.dart';
import 'package:seneb_law/app/theme/app_widgets.dart';
import 'package:seneb_law/core/database/app_repository.dart';
import '../cubit/sessions_cubit.dart';

class AddSessionScreen extends StatefulWidget {
  const AddSessionScreen({super.key});

  @override
  State<AddSessionScreen> createState() => _AddSessionScreenState();
}

class _AddSessionScreenState extends State<AddSessionScreen> {
  final _formKey = GlobalKey<FormState>();
  final _courtController = TextEditingController();
  final _circleController = TextEditingController();
  final _decisionController = TextEditingController();
  bool _loading = true;
  bool _saving = false;
  String? _loadError;

  String? _selectedCaseId;
  List<CaseWithClient> _cases = [];
  DateTime _selectedDate = DateTime.now();
  TimeOfDay _time = const TimeOfDay(hour: 9, minute: 0);

  @override
  void initState() {
    super.initState();
    _loadCases();
  }

  Future<void> _loadCases() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final cases = await context.read<AppRepository>().getCasesWithClients();
      if (!mounted) return;
      setState(() {
        _cases = cases;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = context.bilingual(
          'تعذر تحميل القضايا.',
          'Could not load cases.',
        );
      });
    }
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (mounted && picked != null) {
      setState(() => _selectedDate = picked);
    }
  }

  @override
  void dispose() {
    _courtController.dispose();
    _circleController.dispose();
    _decisionController.dispose();
    super.dispose();
  }

  Future<void> _saveSession() async {
    if (_saving ||
        !_formKey.currentState!.validate() ||
        _selectedCaseId == null) {
      return;
    }
    setState(() => _saving = true);
    final saved = await context.read<SessionsCubit>().addSession(
      caseId: _selectedCaseId!,
      sessionDate: DateTime(
        _selectedDate.year,
        _selectedDate.month,
        _selectedDate.day,
        _time.hour,
        _time.minute,
      ),
      courtLocation: _courtController.text.trim(),
      circleNumber: _circleController.text.trim(),
      decision: _decisionController.text.trim(),
    );
    if (!mounted) return;
    setState(() => _saving = false);
    if (saved) {
      context.pop();
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.bilingual(
              'تعذر الحفظ. احتُفظ بالبيانات المدخلة، حاول مرة أخرى.',
              'Could not save. Your entries were kept. Try again.',
            ),
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (_loadError != null) {
      return Scaffold(
        appBar: AppBar(
          title: Text(context.bilingual('إضافة جلسة جديدة', 'Add hearing')),
        ),
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(_loadError!),
              TextButton(
                onPressed: _loadCases,
                child: Text(context.bilingual('إعادة المحاولة', 'Retry')),
              ),
            ],
          ),
        ),
      );
    }
    if (_cases.isEmpty) {
      return Scaffold(
        appBar: AppBar(
          title: Text(context.bilingual('إضافة جلسة جديدة', 'Add hearing')),
        ),
        body: Center(
          child: Text(
            context.bilingual(
              'يجب إضافة قضية واحدة على الأقل قبل تسجيل الجلسات.',
              'Add at least one case before recording hearings.',
            ),
          ),
        ),
      );
    }

    return PopScope(
      canPop: !_saving,
      child: Scaffold(
        appBar: AppBar(
          title: Text(context.bilingual('إضافة جلسة جديدة', 'Add hearing')),
        ),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24.0),
              child: AppCard(
                padding: const EdgeInsets.all(24.0),
                child: Form(
                  key: _formKey,
                  autovalidateMode: AutovalidateMode.onUserInteraction,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      AppSectionHeader(
                        title: context.bilingual(
                          'بيانات الجلسة والمحكمة',
                          'Hearing and court details',
                        ),
                      ),
                      DropdownButtonFormField<String>(
                        initialValue: _selectedCaseId,
                        decoration: InputDecoration(
                          labelText: context.bilingual(
                            'اختر القضية',
                            'Choose a case',
                          ),
                          prefixIcon: Icon(Icons.gavel_outlined),
                        ),
                        items: _cases.map((c) {
                          return DropdownMenuItem(
                            value: c.caseEntity.id,
                            child: Text(
                              '${c.caseEntity.caseNumber} - ${c.client.name}',
                            ),
                          );
                        }).toList(),
                        onChanged: (val) =>
                            setState(() => _selectedCaseId = val),
                        validator: (val) => val == null
                            ? context.bilingual(
                                'برجاء اختيار القضية',
                                'Please choose a case',
                              )
                            : null,
                      ),
                      const SizedBox(height: 16),
                      InkWell(
                        onTap: _pickDate,
                        borderRadius: BorderRadius.circular(10),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 14,
                          ),
                          decoration: BoxDecoration(
                            color: Theme.of(context).inputDecorationTheme.fillColor,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: const Color(0xFFE2E8F0)),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.calendar_today_outlined,
                                size: 20,
                                color: Theme.of(
                                  context,
                                ).colorScheme.onSurfaceVariant,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      context.bilingual(
                                        'تاريخ الجلسة',
                                        'Hearing date',
                                      ),
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: Theme.of(
                                          context,
                                        ).colorScheme.onSurfaceVariant,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      '${_selectedDate.year}-${_selectedDate.month}-${_selectedDate.day}',
                                      style: TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w600,
                                        color: Theme.of(
                                          context,
                                        ).colorScheme.onSurface,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const Icon(
                                Icons.edit_calendar_outlined,
                                size: 20,
                                color: AppColors.accentBlue,
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Material(type: MaterialType.transparency, child: ListTile(
                        leading: const Icon(Icons.schedule),
                        title: Text(context.bilingual('وقت الجلسة', 'Hearing time')),
                        subtitle: Text(_time.format(context)),
                        onTap: _saving ? null : () async {
                          final time = await showTimePicker(context: context, initialTime: _time);
                          if (mounted && time != null) setState(() => _time = time);
                        },
                      )),
                      TextFormField(
                        controller: _courtController,
                        decoration: InputDecoration(
                          labelText: context.bilingual(
                            'اسم المحكمة',
                            'Court name',
                          ),
                          prefixIcon: Icon(Icons.account_balance_outlined),
                        ),
                        validator: InputRules.name,
                      ),
                      const SizedBox(height: 16),
                      TextFormField(
                        controller: _circleController,
                        decoration: InputDecoration(
                          labelText: context.bilingual(
                            'رقم الدائرة (اختياري)',
                            'Chamber number (optional)',
                          ),
                          prefixIcon: Icon(Icons.numbers_outlined),
                        ),
                      ),
                      const SizedBox(height: 16),
                      TextFormField(
                        controller: _decisionController,
                        maxLines: 3,
                        decoration: InputDecoration(
                          labelText: context.bilingual(
                            'القرار أو التوجيهات (اختياري)',
                            'Decision or directions (optional)',
                          ),
                          prefixIcon: Icon(Icons.description_outlined),
                        ),
                      ),
                      const SizedBox(height: 28),
                      AppButton(
                        onPressed: _saving ? null : _saveSession,
                        isLoading: _saving,
                        label: context.bilingual('حفظ الجلسة', 'Save hearing'),
                        icon: Icons.check,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
