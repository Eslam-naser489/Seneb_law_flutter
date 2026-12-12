import 'package:seneb_law/core/validation/input_rules.dart';
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../app/settings/appearance_settings.dart';

import '../../../app/theme/app_theme.dart';
import '../../../core/database/app_repository.dart';
import '../../../core/security/pin_hasher.dart';
import '../domain/office_models.dart';

class OfficeGate extends StatefulWidget {
  const OfficeGate({
    super.key,
    required this.access,
    required this.workspace,
    this.idleTimeout = const Duration(minutes: 5),
    this.onLocked,
  });
  final OfficeAccess access;
  final Widget Function(ScopedAppRepository) workspace;
  final Duration idleTimeout;
  final VoidCallback? onLocked;

  @override
  State<OfficeGate> createState() => _OfficeGateState();
}

class _OfficeGateState extends State<OfficeGate> with WidgetsBindingObserver {
  Timer? _idle;
  DateTime _lastActivity = DateTime.now();
  StaffSession? _current;
  ScopedAppRepository? _repository;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    HardwareKeyboard.instance.addHandler(_key);
    widget.access.addListener(_changeSession);
    _changeSession();
  }

  void _changeSession() {
    final session = widget.access.session;
    if (session == null && _current != null && widget.onLocked != null) {
      widget.onLocked!();
      return;
    }
    if (!identical(_current, session)) {
      setState(() {
        _current = session;
        _repository = session == null || session.mustChangePin
            ? null
            : widget.access.workspace(session);
      });
    }
    _activity();
  }

  void _activity() {
    if (widget.onLocked != null) return;
    _lastActivity = DateTime.now();
    _idle?.cancel();
    if (_current != null) _idle = Timer(widget.idleTimeout, widget.access.lock);
  }

  bool _key(KeyEvent event) {
    _activity();
    return false;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (widget.onLocked != null) return;
    if ((!Platform.isAndroid && state == AppLifecycleState.hidden) ||
        state == AppLifecycleState.detached ||
        (state == AppLifecycleState.resumed &&
            DateTime.now().difference(_lastActivity) >= widget.idleTimeout)) {
      widget.access.lock();
    }
  }

  @override
  void dispose() {
    _idle?.cancel();
    widget.access.removeListener(_changeSession);
    HardwareKeyboard.instance.removeHandler(_key);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final repository = _repository;
    return Listener(
      onPointerDown: (_) => _activity(),
      onPointerSignal: (_) => _activity(),
      child: repository != null
          ? KeyedSubtree(
              key: ObjectKey(_current),
              child: widget.workspace(repository),
            )
          : MaterialApp(
              key: ObjectKey(_current),
              debugShowCheckedModeBanner: false,
              locale: AppearanceSettings.current.locale,
              supportedLocales: AppearanceSettings.locales,
              localizationsDelegates: AppearanceSettings.delegates,
              theme: AppTheme.lightTheme,
              darkTheme: AppTheme.darkTheme,
              themeMode: AppearanceSettings.current.themeMode,
              home: StaffLinkScreen(access: widget.access, temporary: _current),
            ),
    );
  }
}

class StaffLinkScreen extends StatefulWidget {
  const StaffLinkScreen({
    super.key,
    required this.access,
    this.temporary,
    this.linking = false,
  });
  final bool linking;
  final OfficeAccess access;
  final StaffSession? temporary;

  @override
  State<StaffLinkScreen> createState() => _UnlockScreenState();
}

class _UnlockScreenState extends State<StaffLinkScreen> {
  final _name = TextEditingController();
  final _pin = TextEditingController();
  final _confirm = TextEditingController();
  final _form = GlobalKey<FormState>();
  late Future<(bool, List<UnlockProfile>)> _state = _load();
  String? _personId;
  String? _error;
  bool _busy = false;

  Future<(bool, List<UnlockProfile>)> _load() async => (
    await widget.access.needsOwnerSetup(),
    await widget.access.unlockProfiles(),
  );

  Future<void> _submit(bool setup) async {
    if (_busy || !_form.currentState!.validate()) return;
    final pin = _pin.text;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final temporary = widget.temporary;
      if (temporary != null) {
        await widget.access.changeTemporaryPin(temporary, pin);
      } else if (setup) {
        await widget.access.bootstrapOwner(
          _name.text,
          pin,
          legacyId: _personId,
        );
        if (mounted) {
          setState(() {
            _state = _load();
            _personId = null;
          });
        }
      } else {
        final id = _personId;
        if (id == null) throw const OfficeFailure('اختر المستخدم.');
        await widget.access.signIn(id, pin);
      }
    } catch (error) {
      if (mounted) {
        setState(
          () => _error = error is OfficeFailure
              ? error.message
              : 'تعذر فتح الحساب. راجع البيانات وحاول مرة أخرى.',
        );
      }
    } finally {
      if (mounted) {
        _pin.clear();
        _confirm.clear();
        setState(() => _busy = false);
      }
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _pin.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Widget _fields(bool setup, List<UnlockProfile> profiles) {
    final temporary = widget.temporary;
    final creatingPin = setup || temporary != null;
    final choices = profiles.where((p) => setup || p.hasPin).toList();
    return Form(
      autovalidateMode: AutovalidateMode.onUserInteraction,
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            setup
                ? context.bilingual('إعداد مالك المكتب', 'Set up office owner')
                : temporary != null
                ? context.bilingual(
                    'تغيير الرقم السري المؤقت',
                    'Change temporary PIN',
                  )
                : widget.linking
                ? context.bilingual(
                    'ربط حسابك بملفك في المكتب',
                    'Link your staff profile',
                  )
                : context.bilingual('فتح البرنامج', 'Unlock app'),
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          const SizedBox(height: 16),
          if (setup)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(
                context.bilingual(
                  'اختر حسابك القديم للحفاظ على إسناداته، أو أنشئ حسابًا جديدًا باسمك.',
                  'Choose your existing account to keep its assignments, or create a new one.',
                ),
              ),
            ),
          if (temporary == null && choices.isNotEmpty)
            DropdownButtonFormField<String>(
              initialValue: _personId,
              validator: (id) => !setup && id == null
                  ? context.bilingual('اختر المستخدم.', 'Choose a user.')
                  : null,
              isExpanded: true,
              decoration: InputDecoration(
                labelText: context.bilingual('المستخدم', 'User'),
              ),
              hint: Text(
                setup
                    ? context.bilingual('حساب جديد', 'New account')
                    : context.bilingual('اختر المستخدم', 'Choose a user'),
              ),
              items: [
                if (setup)
                  DropdownMenuItem(
                    value: '',
                    child: Text(
                      context.bilingual('إنشاء حساب جديد', 'Create an account'),
                    ),
                  ),
                for (final profile in choices)
                  DropdownMenuItem(
                    value: profile.id,
                    child: Text(profile.name),
                  ),
              ],
              onChanged: _busy
                  ? null
                  : (id) => setState(() => _personId = id == '' ? null : id),
            ),
          if (setup && _personId == null)
            TextFormField(
              controller: _name,
              enabled: !_busy,
              decoration: InputDecoration(
                labelText: context.bilingual(
                  'اسم مالك المكتب',
                  'Office owner name',
                ),
              ),
              validator: InputRules.name,
            ),
          if (temporary != null) Text(temporary.person.name),
          if (!setup && temporary == null && choices.isEmpty)
            Text(
              context.bilingual(
                'لا توجد حسابات مفعّلة برقم سري. راجع إعدادات المكتب أو النسخة الاحتياطية.',
                'No active accounts have a PIN. Check office settings or your backup.',
              ),
            ),
          TextFormField(
            controller: _pin,
            enabled: !_busy,
            obscureText: true,
            autocorrect: false,
            enableSuggestions: false,
            keyboardType: TextInputType.number,
            maxLength: 12,
            textDirection: TextDirection.ltr,
            decoration: InputDecoration(
              labelText: creatingPin
                  ? context.bilingual('الرقم السري الجديد', 'New PIN')
                  : context.bilingual('الرقم السري', 'PIN'),
            ),
            validator: (v) => PinHasher.valid(v ?? '')
                ? null
                : context.bilingual(
                    'أدخل من ٦ إلى ١٢ رقمًا.',
                    'Enter 6 to 12 digits.',
                  ),
            onFieldSubmitted: creatingPin ? null : (_) => _submit(setup),
          ),
          if (creatingPin)
            TextFormField(
              controller: _confirm,
              enabled: !_busy,
              obscureText: true,
              autocorrect: false,
              enableSuggestions: false,
              keyboardType: TextInputType.number,
              maxLength: 12,
              textDirection: TextDirection.ltr,
              decoration: InputDecoration(
                labelText: context.bilingual(
                  'تأكيد الرقم السري',
                  'Confirm PIN',
                ),
              ),
              validator: (v) =>
                  PinHasher.normalize(v ?? '') == PinHasher.normalize(_pin.text)
                  ? null
                  : context.bilingual(
                      'الرقمان غير متطابقين.',
                      'The PINs do not match.',
                    ),
            ),
          if (_error != null)
            Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: _busy || (!creatingPin && choices.isEmpty)
                ? null
                : () => _submit(setup),
            child: Text(
              _busy
                  ? context.bilingual('جارٍ التحقق…', 'Checking…')
                  : creatingPin
                  ? context.bilingual('حفظ الرقم السري', 'Save PIN')
                  : widget.linking
                  ? context.bilingual('تأكيد الربط', 'Confirm link')
                  : context.bilingual('فتح البرنامج', 'Unlock app'),
            ),
          ),
          if (temporary != null)
            TextButton(
              onPressed: _busy ? null : widget.access.lock,
              child: Text(
                context.bilingual(
                  'رجوع إلى اختيار المستخدم',
                  'Back to user selection',
                ),
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Seneb'),
    ),
    body: Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: widget.temporary != null
              ? _fields(false, [])
              : FutureBuilder(
                  future: _state,
                  builder: (context, snapshot) {
                    if (snapshot.hasError) {
                      return Column(
                        children: [
                          Text(
                            context.bilingual(
                              'تعذر تحميل حسابات المكتب.',
                              'Could not load office accounts.',
                            ),
                          ),
                          TextButton(
                            onPressed: () => setState(() => _state = _load()),
                            child: Text(
                              context.bilingual('إعادة المحاولة', 'Retry'),
                            ),
                          ),
                        ],
                      );
                    }
                    if (!snapshot.hasData) {
                      return const Center(child: CircularProgressIndicator());
                    }
                    final (setup, profiles) = snapshot.data!;
                    return _fields(setup, profiles);
                  },
                ),
        ),
      ),
    ),
  );
}
