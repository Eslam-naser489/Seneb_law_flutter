import 'package:seneb_law/app/settings/appearance_settings.dart';
import 'package:seneb_law/core/validation/input_rules.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:seneb_law/app/theme/app_widgets.dart';
import 'package:seneb_law/core/database/app_repository.dart';
import 'package:seneb_law/core/database/database.dart';
import '../cubit/clients_cubit.dart';

class AddClientScreen extends StatefulWidget {
  const AddClientScreen({super.key});

  @override
  State<AddClientScreen> createState() => _AddClientScreenState();
}

class _AddClientScreenState extends State<AddClientScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _phoneController = TextEditingController();

  String? _selectedLawyerId;
  List<OfficeLawyerEntity> _lawyers = [];
  bool _saving = false;
  bool _loading = true;
  String? _loadError;

  @override
  void initState() {
    super.initState();
    _loadLawyers();
  }

  // جلب المحامين من الداتابيز عشان نعرضهم في الـ Dropdown
  Future<void> _loadLawyers() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final repo = context.read<AppRepository>();
      var lawyers = await repo.getLawyers();
      if (lawyers.isEmpty) {
        await repo.addLawyer('المحامي الرئيسي (أدمن)');
        lawyers = await repo.getLawyers();
      }
      if (!mounted) return;
      setState(() {
        _lawyers = lawyers;
        _selectedLawyerId = lawyers.isNotEmpty ? lawyers.first.id : null;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = context.bilingual(
          'تعذر تحميل المحامين.',
          'Could not load lawyers.',
        );
      });
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    super.dispose();
  }

  Future<void> _saveClient() async {
    if (_saving || !_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    final saved = await context.read<ClientsCubit>().addClient(
      name: _nameController.text.trim(),
      phone: _phoneController.text.trim(),
      lawyerId: _selectedLawyerId,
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
    return PopScope(
      canPop: !_saving,
      child: Scaffold(
        appBar: AppBar(
          title: Text(context.bilingual('إضافة موكل جديد', 'Add client')),
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : _loadError != null
            ? Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(_loadError!),
                    TextButton(
                      onPressed: _loadLawyers,
                      child: Text(context.bilingual('إعادة المحاولة', 'Retry')),
                    ),
                  ],
                ),
              )
            : Center(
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
                                'بيانات الموكل الأساسية',
                                'Client details',
                              ),
                            ),
                            TextFormField(
                              controller: _nameController,
                              decoration: InputDecoration(
                                labelText: context.bilingual(
                                  'اسم الموكل',
                                  'Client name',
                                ),
                                prefixIcon: Icon(Icons.person_outline),
                              ),
                              validator: InputRules.name,
                            ),
                            const SizedBox(height: 16),
                            TextFormField(
                              validator: InputRules.phone,
                              controller: _phoneController,
                              keyboardType: TextInputType.phone,
                              decoration: InputDecoration(
                                labelText: context.bilingual(
                                  'رقم الهاتف (اختياري)',
                                  'Phone number (optional)',
                                ),
                                prefixIcon: Icon(Icons.phone_outlined),
                              ),
                            ),
                            const SizedBox(height: 16),
                            DropdownButtonFormField<String>(
                              initialValue: _selectedLawyerId,
                              decoration: InputDecoration(
                                labelText: context.bilingual(
                                  'المحامي المسؤول',
                                  'Assigned lawyer',
                                ),
                                prefixIcon: Icon(Icons.gavel_outlined),
                              ),
                              items: _lawyers.map((lawyer) {
                                return DropdownMenuItem(
                                  value: lawyer.id,
                                  child: Text(lawyer.name),
                                );
                              }).toList(),
                              onChanged: (value) {
                                setState(() {
                                  _selectedLawyerId = value;
                                });
                              },
                            ),
                            const SizedBox(height: 28),
                            AppButton(
                              onPressed: _saving ? null : _saveClient,
                              isLoading: _saving,
                              label: context.bilingual(
                                'حفظ بيانات الموكل',
                                'Save client',
                              ),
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
