import 'package:seneb_law/app/settings/appearance_settings.dart';
import 'package:seneb_law/core/validation/input_rules.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:seneb_law/app/theme/app_widgets.dart';
import 'package:seneb_law/core/database/app_repository.dart';
import 'package:seneb_law/core/database/database.dart';
import '../cubit/cases_cubit.dart';
import '../../../shared/presentation/appointment_picker.dart';

class AddCaseScreen extends StatefulWidget {
  const AddCaseScreen({super.key, this.clientId});
  final String? clientId;

  @override
  State<AddCaseScreen> createState() => _AddCaseScreenState();
}

class _AddCaseScreenState extends State<AddCaseScreen> {
  final _formKey = GlobalKey<FormState>();
  final _caseNumberController = TextEditingController();
  final _opponentNameController = TextEditingController();

  String? _selectedClientId;
  DateTime? _appointment;
  List<ClientEntity> _clients = [];
  bool _isLoading = true;
  bool _saving = false;
  String? _loadError;

  @override
  void initState() {
    super.initState();
    _loadClients();
  }

  Future<void> _loadClients() async {
    setState(() {
      _isLoading = true;
      _loadError = null;
    });
    try {
      final clients = await context.read<AppRepository>().getActiveClients();
      if (!mounted) return;
      setState(() {
        _clients = clients;
        if (clients.any((client) => client.id == widget.clientId)) {
          _selectedClientId = widget.clientId;
        }
        _isLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _loadError = context.bilingual(
          'تعذر تحميل الموكلين.',
          'Could not load clients.',
        );
      });
    }
  }

  @override
  void dispose() {
    _caseNumberController.dispose();
    _opponentNameController.dispose();
    super.dispose();
  }

  Future<void> _saveCase() async {
    if (_saving ||
        !_formKey.currentState!.validate() ||
        _selectedClientId == null) {
      return;
    }
    setState(() => _saving = true);
    final saved = await context.read<CasesCubit>().addCase(
      clientId: _selectedClientId!,
      caseNumber: _caseNumberController.text.trim(),
      opponentName: _opponentNameController.text.trim(),
      appointmentAt: _appointment,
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
    if (_isLoading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    if (_loadError != null) {
      return Scaffold(
        appBar: AppBar(
          title: Text(context.bilingual('إضافة قضية جديدة', 'Add case')),
        ),
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(_loadError!),
              TextButton(
                onPressed: _loadClients,
                child: Text(context.bilingual('إعادة المحاولة', 'Retry')),
              ),
            ],
          ),
        ),
      );
    }
    if (_clients.isEmpty) {
      return Scaffold(
        appBar: AppBar(
          title: Text(context.bilingual('إضافة قضية جديدة', 'Add case')),
        ),
        body: Center(
          child: Text(
            context.bilingual(
              'يجب إضافة موكل واحد على الأقل قبل تسجيل القضايا.',
              'Add at least one client before recording cases.',
            ),
          ),
        ),
      );
    }

    return PopScope(
      canPop: !_saving,
      child: Scaffold(
        appBar: AppBar(
          title: Text(context.bilingual('إضافة قضية جديدة', 'Add case')),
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
                          'بيانات القضية الجديدة',
                          'Case details',
                        ),
                      ),
                      DropdownButtonFormField<String>(
                        initialValue: _selectedClientId,
                        decoration: InputDecoration(
                          labelText: context.bilingual(
                            'اختر الموكل',
                            'Choose a client',
                          ),
                          prefixIcon: Icon(Icons.person_outline),
                        ),
                        items: _clients.map((client) {
                          return DropdownMenuItem(
                            value: client.id,
                            child: Text(client.name),
                          );
                        }).toList(),
                        onChanged: (value) =>
                            setState(() => _selectedClientId = value),
                        validator: (value) => value == null
                            ? context.bilingual(
                                'برجاء اختيار الموكل',
                                'Please choose a client',
                              )
                            : null,
                      ),
                      const SizedBox(height: 16),
                      TextFormField(
                        controller: _caseNumberController,
                        decoration: InputDecoration(
                          labelText: context.bilingual(
                            'رقم القضية وسنتها (مثال: 123 لسنة 2026)',
                            'Case number and year (e.g. 123 of 2026)',
                          ),
                          prefixIcon: Icon(Icons.numbers_outlined),
                        ),
                        validator: InputRules.caseNumber,
                      ),
                      const SizedBox(height: 16),
                      TextFormField(
                        validator: (v) => v == null || v.trim().isEmpty
                            ? null
                            : InputRules.name(v),
                        controller: _opponentNameController,
                        decoration: InputDecoration(
                          labelText: context.bilingual(
                            'اسم الخصم (اختياري)',
                            'Opposing party (optional)',
                          ),
                          prefixIcon: Icon(Icons.gavel_outlined),
                        ),
                      ),
                      Material(type: MaterialType.transparency, child: ListTile(
                        leading: const Icon(Icons.event),
                        title: Text(context.bilingual('موعد القضية (اختياري)', 'Case appointment (optional)')),
                        subtitle: _appointment == null ? null : Text(appointmentLabel(context, _appointment!)),
                        trailing: _appointment == null ? null : IconButton(icon: const Icon(Icons.clear),
                          onPressed: _saving ? null : () => setState(() => _appointment = null)),
                        onTap: _saving ? null : () async {
                          final value = await pickAppointment(context, _appointment);
                          if (mounted && value != null) setState(() => _appointment = value);
                        },
                      )),
                      const SizedBox(height: 28),
                      AppButton(
                        onPressed: _saving ? null : _saveCase,
                        isLoading: _saving,
                        label: context.bilingual('حفظ القضية', 'Save case'),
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
