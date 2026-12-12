import 'dart:io';

import 'package:flutter/material.dart';
import '../../app/settings/appearance_settings.dart';
import '../../core/security/pin_hasher.dart';
import '../../core/storage/office_cipher.dart';
import '../backup/presentation/archive_picker.dart';
import '../splash/presentation/splash_screen.dart';
import '../lawyers/presentation/office_gate.dart';
import '../subscription/subscription_service.dart';
import 'account_auth.dart';
import 'account_office.dart';
import '../sync/office_cloud.dart';

enum _Action { create, link, restore }

class AccountScreen extends StatefulWidget {
  const AccountScreen({
    super.key,
    required this.root,
    required this.onOpen,
    required this.auth,
    this.restoreSession = true,
  });
  final AccountAuth auth;
  final bool restoreSession;
  final Directory root;
  final void Function(OpenOffice, SubscriptionService, AccountOffice) onOpen;
  @override
  State<AccountScreen> createState() => _AccountScreenState();
}

class _AccountScreenState extends State<AccountScreen> {
  final _password = TextEditingController();
  bool _passwordMode = false, _hidePassword = true, _reset = false;
  late bool _restoring = widget.restoreSession;
  @override
  void initState() {
    super.initState();
    if (_restoring) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _resume());
    }
  }

  Future<void> _resume() async {
    try {
      final account = await widget.auth.resume();
      if (account != null && mounted) {
        await _open(AccountOffice(widget.root, account));
      }
    } catch (_) {
      if (mounted) {
        _error = tr(
          'تعذر استعادة الجلسة. راجع الاتصال وحاول مرة أخرى.',
          'Could not resume your session. Check your connection and retry.',
        );
      }
    } finally {
      if (mounted) setState(() => _restoring = false);
    }
  }

  final _email = TextEditingController();
  final _code = TextEditingController();
  final _name = TextEditingController();
  bool _create = false, _busy = false, _sent = false;
  String? _error;
  String tr(String ar, String en) => context.bilingual(ar, en);

  @override
  void dispose() {
    _password.dispose();
    _email.dispose();
    _code.dispose();
    _name.dispose();
    super.dispose();
  }

  Future<void> _submit({bool google = false}) async {
    if (_busy) return;
    final email = SubscriptionService.normalizeEmail(_email.text);
    final code = PinHasher.normalize(_code.text.trim());
    if (!SubscriptionService.configured) {
      setState(
        () => _error = tr(
          'يلزم ربط هذه النسخة بخدمة الحسابات أولاً.',
          'This build needs an account server configuration.',
        ),
      );
      return;
    }
    if (!google &&
        (email == null || (_sent && !RegExp(r'^\d{6,8}$').hasMatch(code)))) {
      setState(
        () => _error = _sent
            ? tr(
                'أدخل كود التأكيد من ٦ إلى ٨ أرقام.',
                'Enter the 6–8 digit code.',
              )
            : tr('أدخل بريدًا إلكترونيًا صحيحًا.', 'Enter a valid email.'),
      );
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (google && !await SubscriptionService.googleEnabled()) {
        if (mounted) {
          _error = tr(
            'الدخول بجوجل غير مفعّل على الخادم حاليًا. استخدم البريد الإلكتروني.',
            'Google sign-in is not enabled on the server yet. Use email instead.',
          );
        }
        return;
      }
      if (!google && _passwordMode) {
        if (_password.text.isEmpty) {
          _error = tr('أدخل كلمة السر.', 'Enter your password.');
          return;
        }
        final account = await widget.auth.password(email!, _password.text);
        if (mounted) {
          _password.clear();
          await _open(AccountOffice(widget.root, account));
        }
        return;
      }
      if (!google && !_sent) {
        await widget.auth.sendCode(email!, create: _create);
        if (mounted) setState(() => _sent = true);
        return;
      }
      final account = google
          ? await widget.auth.google()
          : await widget.auth.verify(email!, code, reset: _reset);
      if (!mounted) return;
      _code.clear();
      _sent = false;
      await _open(AccountOffice(widget.root, account));
    } on AuthRejected catch (e) {
      if (mounted && e.message.contains('device_limit')) {
        _error = tr(
          'الحساب مفتوح على جهازين. حرّر جهازًا من الإعدادات أو أكّد بريدك لإخراج الأجهزة الأخرى.',
          'Two devices are linked. Sign out on one or verify your email to remove other devices.',
        );
        _reset = true;
        _create = false;
        _sent = false;
        _passwordMode = false;
        _code.clear();
        return;
      }
      if (mounted && _passwordMode && e.code != 429) {
        _error = tr(
          'راجع البريد وكلمة السر أو استخدم كود التأكيد.',
          'Check your email and password or use a verification code.',
        );
        return;
      }
      if (mounted) {
        _error = e.code == 429
            ? tr(
                'انتظر قليلًا قبل طلب كود جديد.',
                'Wait before requesting another code.',
              )
            : tr(
                'تعذر التحقق. راجع الحساب والكود أو اختر إنشاء حساب.',
                'Check your account and code or choose Create account.',
              );
      }
    } catch (_) {
      if (mounted) {
        _error = tr(
          'تعذر إكمال الدخول. راجع الاتصال وإعدادات الحساب وبيانات المكتب.',
          'Sign-in failed. Check your connection, account settings and office details.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _open(AccountOffice store) async {
    OpenOffice? office;
    try {
      final saved = await store.saved();
      if (!mounted) return;
      if (saved != null) {
        office = await store.open(saved.$1, saved.$2);
      } else {
        office = await store.restoreCloud(
          OfficeCloud.connected(store.account, widget.auth),
        );
      }
      if (office == null) {
        final legacy = await store.legacy();
        if (!mounted) return;
        final action = await showDialog<_Action>(
          context: context,
          builder: (ctx) => SimpleDialog(
            title: Text(
              tr('أول دخول على هذا الجهاز', 'First sign-in on this device'),
            ),
            children: [
              if (legacy != null)
                SimpleDialogOption(
                  onPressed: () => Navigator.pop(ctx, _Action.link),
                  child: Text(
                    tr(
                      'ربط بيانات المكتب الموجودة',
                      'Link existing office data',
                    ),
                  ),
                ),
              SimpleDialogOption(
                onPressed: () => Navigator.pop(ctx, _Action.create),
                child: Text(tr('إنشاء مكتب خاص بي', 'Create my own office')),
              ),
              if (legacy == null)
                SimpleDialogOption(
                  onPressed: () => Navigator.pop(ctx, _Action.link),
                  child: Text(
                    tr(
                      'الانضمام لمكتب على هذا الجهاز',
                      'Join an office on this device',
                    ),
                  ),
                ),
              SimpleDialogOption(
                onPressed: () => Navigator.pop(ctx, _Action.restore),
                child: Text(tr('استعادة نسخة احتياطية', 'Restore a backup')),
              ),
            ],
          ),
        );
        if (action == null || !mounted) return;
        if (action == _Action.create) {
          final name = _create ? _name.text.trim() : '';
          final phrase = store.generatedPhrase;
          office = await store.open(
            store.officeFor(phrase),
            phrase,
            newOwner: name.isEmpty
                ? store.account.email.split('@').first
                : name,
          );
        } else {
          final phrase = await _askPhrase();
          if (phrase == null || !mounted) return;
          var folder = store.officeFor(phrase);
          if (action == _Action.restore) {
            final restored = await withPickedArchive(
              (archive) => OfficeCipher(phrase).restore(archive, folder),
            );
            if (restored == null) return;
          } else if (!await folder.exists() && legacy != null) {
            folder = legacy;
          }
          office = await store.open(folder, phrase);
        }
      }
      if (!mounted) return;
      if (office.access.session == null) {
        final access = office.access;
        final confirmed = await Navigator.of(context).push<bool>(
          MaterialPageRoute(
            builder: (ctx) => ListenableBuilder(
              listenable: access,
              builder: (_, _) {
                final session = access.session;
                if (session != null && !session.mustChangePin) {
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (ctx.mounted && ModalRoute.of(ctx)?.isCurrent == true) {
                      Navigator.pop(ctx, true);
                    }
                  });
                  return const Scaffold(
                    body: Center(child: CircularProgressIndicator()),
                  );
                }
                return StaffLinkScreen(
                  key: ObjectKey(session),
                  access: access,
                  temporary: session,
                  linking: true,
                );
              },
            ),
          ),
        );
        if (confirmed != true || !mounted) return;
      }
      final service = await office.connect(store, widget.auth);
      if (!mounted) return;
      widget.onOpen(office, service, store);
      office = null;
    } finally {
      await office?.close();
    }
  }

  Future<String?> _askPhrase() async {
    String value = '';
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('ربط المكتب مرة واحدة', 'Link this office once')),
        content: TextField(
          autofocus: true,
          obscureText: true,
          onChanged: (v) => value = v,
          decoration: InputDecoration(
            labelText: tr('عبارة استعادة المكتب', 'Office recovery phrase'),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(tr('إلغاء', 'Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, value),
            child: Text(tr('متابعة', 'Continue')),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_restoring) return const SplashScreen(startup: true);
    final login = tr('تسجيل الدخول', 'Sign in');
    final signup = tr('إنشاء حساب', 'Create account');
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      body: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [scheme.primaryContainer, scheme.surface],
            stops: const [0, 0.8],
          ),
        ),
        child: SizedBox.expand(
          child: SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(20),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 430),
                  child: Card(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Center(
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(16),
                              child: Image.asset(
                                'assets/images/notification_icon.png',
                                width: 70,
                                height: 70,
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            'Seneb',
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.headlineSmall,
                          ),
                          const SizedBox(height: 24),
                          if (!_sent) ...[
                            SegmentedButton<bool>(
                              showSelectedIcon: false,
                              segments: [
                                ButtonSegment(value: false, label: Text(login)),
                                ButtonSegment(value: true, label: Text(signup)),
                              ],
                              selected: {_create},
                              onSelectionChanged: _busy
                                  ? null
                                  : (v) => setState(() {
                                      _create = v.single;
                                      _passwordMode = false;
                                      _reset = false;
                                      _password.clear();
                                      _error = null;
                                    }),
                            ),
                            const SizedBox(height: 20),
                            if (_create) ...[
                              TextField(
                                controller: _name,
                                maxLength: 100,
                                enabled: !_busy,
                                decoration: InputDecoration(
                                  labelText: tr('الاسم', 'Name'),
                                  counterText: '',
                                ),
                              ),
                              const SizedBox(height: 12),
                            ],
                            TextField(
                              controller: _email,
                              enabled: !_busy,
                              keyboardType: TextInputType.emailAddress,
                              textDirection: TextDirection.ltr,
                              autofillHints: const [AutofillHints.email],
                              onSubmitted: (_) => _submit(),
                              decoration: InputDecoration(
                                labelText: tr(
                                  'البريد الإلكتروني',
                                  'Email address',
                                ),
                                prefixIcon: const Icon(Icons.mail_outline),
                              ),
                            ),
                            if (_passwordMode) ...[
                              const SizedBox(height: 12),
                              TextField(
                                controller: _password,
                                enabled: !_busy,
                                obscureText: _hidePassword,
                                autofillHints: const [AutofillHints.password],
                                onSubmitted: (_) => _submit(),
                                decoration: InputDecoration(
                                  labelText: tr('كلمة السر', 'Password'),
                                  prefixIcon: const Icon(Icons.lock_outline),
                                  suffixIcon: IconButton(
                                    onPressed: () => setState(
                                      () => _hidePassword = !_hidePassword,
                                    ),
                                    icon: Icon(
                                      _hidePassword
                                          ? Icons.visibility_outlined
                                          : Icons.visibility_off_outlined,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ] else ...[
                            Text(
                              tr(
                                'أدخل كود التأكيد المرسل إلى',
                                'Enter the code sent to',
                              ),
                            ),
                            Text(
                              _email.text.trim(),
                              textDirection: TextDirection.ltr,
                            ),
                            const SizedBox(height: 14),
                            TextField(
                              key: const ValueKey('otp'),
                              controller: _code,
                              autofocus: true,
                              enabled: !_busy,
                              keyboardType: TextInputType.number,
                              autofillHints: const [AutofillHints.oneTimeCode],
                              onSubmitted: (_) => _submit(),
                              decoration: InputDecoration(
                                labelText: tr(
                                  'كود التأكيد',
                                  'Verification code',
                                ),
                              ),
                            ),
                          ],
                          if (_error != null)
                            Padding(
                              padding: const EdgeInsets.only(top: 12),
                              child: Text(
                                _error!,
                                style: TextStyle(color: scheme.error),
                              ),
                            ),
                          const SizedBox(height: 16),
                          FilledButton(
                            onPressed: _busy ? null : () => _submit(),
                            child: Text(
                              _reset
                                  ? (_sent
                                        ? tr(
                                            'تأكيد وإخراج الأجهزة الأخرى',
                                            'Verify and sign out others',
                                          )
                                        : tr(
                                            'إرسال كود لإخراج الأجهزة الأخرى',
                                            'Send code to sign out others',
                                          ))
                                  : _passwordMode
                                  ? login
                                  : _sent
                                  ? (_create ? signup : login)
                                  : tr(
                                      'إرسال كود التأكيد',
                                      'Send verification code',
                                    ),
                            ),
                          ),
                          if (_busy) const LinearProgressIndicator(),
                          if (_sent)
                            TextButton(
                              onPressed: _busy
                                  ? null
                                  : () => setState(() {
                                      _sent = false;
                                      _error = null;
                                      _code.clear();
                                    }),
                              child: Text(
                                tr(
                                  'تغيير البريد أو طلب كود جديد',
                                  'Change email or request another code',
                                ),
                              ),
                            )
                          else ...[
                            const SizedBox(height: 12),
                            if (!_create)
                              TextButton(
                                onPressed: _busy
                                    ? null
                                    : () => setState(() {
                                        _passwordMode = !_passwordMode;
                                        _error = null;
                                        _reset = false;
                                        _password.clear();
                                      }),
                                child: Text(
                                  _passwordMode
                                      ? tr(
                                          'نسيت كلمة السر؟ ادخل بكود',
                                          'Use a code instead',
                                        )
                                      : tr(
                                          'الدخول بكلمة السر',
                                          'Sign in with password',
                                        ),
                                ),
                              ),
                            OutlinedButton(
                              onPressed: _busy
                                  ? null
                                  : () => _submit(google: true),
                              child: Text(
                                tr(
                                  'المتابعة باستخدام Google',
                                  'Continue with Google',
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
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
