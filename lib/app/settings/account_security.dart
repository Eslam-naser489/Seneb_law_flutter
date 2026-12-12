import 'package:flutter/material.dart';
import '../../core/security/pin_hasher.dart';
import '../../features/auth/account_session.dart';
import '../../features/subscription/subscription_service.dart';
import 'appearance_settings.dart';

class AccountSecurity extends StatefulWidget {
  const AccountSecurity({super.key, required this.session});
  final AccountSession session;
  @override
  State<AccountSecurity> createState() => _AccountSecurityState();
}

class _AccountSecurityState extends State<AccountSecurity> {
  bool _loading = false;
  String tr(String ar, String en) => context.bilingual(ar, en);
  Future<void> _refresh() async {
    setState(() => _loading = true);
    try {
      await widget.session.auth.check();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              tr(
                'تعذر تحديث الأجهزة. راجع اتصالك.',
                'Unable to refresh devices. Check your connection.',
              ),
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _secure(bool password) async {
    final done = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) =>
          _VerifyDialog(session: widget.session, password: password),
    );
    if (done == true && mounted) {
      setState(() {});
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            password
                ? tr(
                    'تم تغيير كلمة السر وتسجيل خروج الأجهزة الأخرى.',
                    'Password changed and other devices signed out.',
                  )
                : tr(
                    'تم تسجيل خروج الأجهزة الأخرى.',
                    'Other devices signed out.',
                  ),
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = widget.session.auth;
    final scheme = Theme.of(context).colorScheme;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          Container(
            color: const Color(0xff102746),
            padding: const EdgeInsets.all(18),
            child: Row(
              children: [
                const CircleAvatar(
                  backgroundColor: Color(0xff263f61),
                  child: Icon(
                    Icons.verified_user_outlined,
                    color: Color(0xffefc472),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        tr('الحساب والأمان', 'Account security'),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Text(
                        auth.email,
                        style: const TextStyle(color: Color(0xffd1dfef)),
                        textDirection: TextDirection.ltr,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          ListTile(
            leading: const Icon(Icons.password_rounded),
            title: Text(
              tr('تعيين أو تغيير كلمة السر', 'Set or change password'),
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _secure(true),
          ),
          const Divider(height: 1),
          ListTile(
            title: Text(
              tr('الأجهزة المتصلة', 'Connected devices'),
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            subtitle: Text(
              tr(
                'مستخدم ${auth.devices.length} من جهازين',
                '${auth.devices.length} of 2 devices used',
              ),
            ),
            trailing: IconButton(
              tooltip: tr('تحديث الأجهزة', 'Refresh devices'),
              onPressed: _loading ? null : _refresh,
              icon: const Icon(Icons.refresh),
            ),
          ),
          if (_loading) const LinearProgressIndicator(),
          for (final device in auth.devices)
            ListTile(
              leading: Icon(
                device['platform'] == 'Android'
                    ? Icons.phone_android
                    : Icons.desktop_windows_outlined,
              ),
              title: Text(device['platform'] as String),
              subtitle: Text(
                device['current'] == true
                    ? tr('هذا الجهاز', 'This device')
                    : tr(
                        'آخر اتصال: ${_seen(device)}',
                        'Last active: ${_seen(device)}',
                      ),
              ),
              trailing: device['current'] == true
                  ? Icon(Icons.check_circle, color: scheme.primary)
                  : null,
            ),
          ListTile(
            leading: Icon(Icons.phonelink_erase, color: scheme.error),
            title: Text(
              tr('تسجيل الخروج من الأجهزة الأخرى', 'Sign out other devices'),
            ),
            onTap: () => _secure(false),
          ),
          ListTile(
            leading: const Icon(Icons.logout),
            title: Text(
              tr('تسجيل الخروج من هذا الجهاز', 'Sign out on this device'),
            ),
            onTap: widget.session.onRevoked,
          ),
        ],
      ),
    );
  }

  String _seen(Map<String, dynamic> device) {
    final time = DateTime.tryParse(device['seen'] as String)?.toLocal();
    if (time == null) return '—';
    final local = MaterialLocalizations.of(context);
    return '${local.formatShortDate(time)} · ${local.formatTimeOfDay(TimeOfDay.fromDateTime(time))}';
  }
}

class _VerifyDialog extends StatefulWidget {
  const _VerifyDialog({required this.session, required this.password});
  final AccountSession session;
  final bool password;
  @override
  State<_VerifyDialog> createState() => _VerifyDialogState();
}

class _VerifyDialogState extends State<_VerifyDialog> {
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  final _otp = TextEditingController();
  bool _busy = false, _sent = false, _hidden = true;
  String? _error;
  String tr(String ar, String en) => context.bilingual(ar, en);
  @override
  void dispose() {
    _password.dispose();
    _confirm.dispose();
    _otp.dispose();
    super.dispose();
  }

  Future<void> _submit({bool resend = false}) async {
    if (_busy) return;
    final auth = widget.session.auth;
    final code = PinHasher.normalize(_otp.text.trim());
    final password = _password.text;
    if (widget.password &&
        (password.trim().length < 10 ||
            password.length > 72 ||
            !RegExp(r'[0-9٠-٩]').hasMatch(password) ||
            !RegExp(r'[a-zA-Zء-ي]').hasMatch(password))) {
      setState(
        () => _error = tr(
          'استخدم من ١٠ إلى ٧٢ حرفًا تشمل حروفًا وأرقامًا.',
          'Use 10–72 characters with letters and numbers.',
        ),
      );
      return;
    }
    if (widget.password && password != _confirm.text) {
      setState(
        () =>
            _error = tr('كلمتا السر غير متطابقتين.', 'Passwords do not match.'),
      );
      return;
    }
    if (_sent && !resend && !RegExp(r'^\d{6,8}$').hasMatch(code)) {
      setState(
        () => _error = tr(
          'أدخل كود التحقق كاملًا.',
          'Enter the full verification code.',
        ),
      );
      return;
    }
    setState(() {
      _error = null;
      _busy = true;
    });
    try {
      if (!_sent || resend) {
        await auth.sendCode(auth.email, create: false);
        if (mounted) {
          _otp.clear();
          _sent = true;
        }
      } else {
        await auth.secureAccount(
          code,
          password: widget.password ? password : null,
        );
        if (mounted) Navigator.pop(context, true);
      }
    } on AuthRejected catch (e) {
      if (mounted) {
        _error = e.code == 429
            ? tr(
                'انتظر دقيقة قبل طلب كود جديد.',
                'Wait one minute before resending.',
              )
            : e.code == 422
            ? tr(
                'اختر كلمة سر مختلفة وأقوى.',
                'Choose a different, stronger password.',
              )
            : tr(
                'تعذر التحقق. راجع الكود أو اطلب كودًا جديدًا.',
                'Verification failed. Check the code or request a new one.',
              );
      }
    } catch (_) {
      if (mounted) {
        _error = tr(
          'تعذر تأكيد النتيجة. راجع الاتصال وحالة الحساب.',
          'Could not confirm the result. Check your connection and account.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy,
    child: AlertDialog(
      title: Text(
        widget.password
            ? tr('تغيير كلمة السر', 'Change password')
            : tr('إخراج الأجهزة الأخرى', 'Sign out other devices'),
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              tr(
                'بعد التأكيد سيظل هذا الجهاز وحده مسجلًا.',
                'Only this device will stay signed in after confirmation.',
              ),
            ),
            if (widget.password) ...[
              const SizedBox(height: 14),
              TextField(
                controller: _password,
                obscureText: _hidden,
                enabled: !_busy,
                autofillHints: const [AutofillHints.newPassword],
                decoration: InputDecoration(
                  labelText: tr('كلمة السر الجديدة', 'New password'),
                  helperText: tr(
                    '١٠ أحرف على الأقل تشمل حروفًا وأرقامًا',
                    'At least 10 characters, letters and numbers',
                  ),
                  helperMaxLines: 2,
                  suffixIcon: IconButton(
                    onPressed: () => setState(() => _hidden = !_hidden),
                    icon: Icon(
                      _hidden
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _confirm,
                obscureText: _hidden,
                enabled: !_busy,
                decoration: InputDecoration(
                  labelText: tr('تأكيد كلمة السر', 'Confirm password'),
                ),
              ),
            ],
            const SizedBox(height: 14),
            Text(widget.session.auth.email, textDirection: TextDirection.ltr),
            if (_sent) ...[
              const SizedBox(height: 12),
              TextField(
                controller: _otp,
                enabled: !_busy,
                keyboardType: TextInputType.number,
                autofillHints: const [AutofillHints.oneTimeCode],
                decoration: InputDecoration(
                  labelText: tr(
                    'كود التحقق بالبريد',
                    'Email verification code',
                  ),
                ),
              ),
              TextButton(
                onPressed: _busy ? null : () => _submit(resend: true),
                child: Text(tr('إعادة إرسال الكود', 'Resend code')),
              ),
            ],
            if (_error != null)
              Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            if (_busy) const LinearProgressIndicator(),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context),
          child: Text(tr('إلغاء', 'Cancel')),
        ),
        FilledButton(
          onPressed: _busy ? null : () => _submit(),
          child: Text(
            _sent
                ? tr('تأكيد', 'Confirm')
                : tr('إرسال كود التحقق', 'Send code'),
          ),
        ),
      ],
    ),
  );
}
