import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'subscription_plans.dart';

import 'subscription_controller.dart';
import 'subscription_status.dart';

/// شريط صغير أعلى الشاشة يظهر فقط لما فيه حاجة المستخدم لازم يعرفها.
class SubscriptionBanner extends StatelessWidget {
  const SubscriptionBanner({
    super.key,
    required this.controller,
    required this.onOpen,
  });
  final SubscriptionController controller;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) {
      if (!controller.enabled) return const SizedBox.shrink();
      final days = controller.daysLeft;
      final String text;
      if (controller.email == null) {
        text = 'أكّد بريدك الإلكتروني لعرض اشتراكك';
      } else if (!controller.canEdit) {
        text = controller.status.state == SubscriptionState.unknown
            ? 'لم يتم التحقق من الاشتراك. اتصل بالإنترنت. التطبيق قراءة فقط.'
            : 'اشتراكك غير ساري. التطبيق قراءة فقط.';
      } else if (days != null && days <= 5) {
        text = 'اشتراكك ينتهي خلال $days يوم.';
      } else {
        text = 'اشتراكك ساري · تفاصيل الاشتراك والتجديد';
      }
      return Material(
        color: controller.canEdit
            ? const Color(0xFFFFF3CD)
            : const Color(0xFFFFE0E0),
        child: SafeArea(
          bottom: false,
          child: Directionality(
            textDirection: TextDirection.rtl,
            child: InkWell(
              onTap: onOpen,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'الباقات والاشتراكات · $text',
                        style: const TextStyle(
                          color: Colors.black87,
                          fontSize: 13,
                          decoration: TextDecoration.none,
                        ),
                      ),
                    ),
                    const Icon(Icons.chevron_left, size: 18),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}

class SubscriptionScreen extends StatefulWidget {
  const SubscriptionScreen({super.key, required this.controller});
  final SubscriptionController controller;

  @override
  State<SubscriptionScreen> createState() => _SubscriptionScreenState();
}

class _SubscriptionScreenState extends State<SubscriptionScreen> {
  late final _email = TextEditingController(text: widget.controller.email);
  final _code = TextEditingController();
  final _activation = TextEditingController();
  String? _activationFeedback;
  @override
  void dispose() {
    _email.dispose();
    _code.dispose();
    _activation.dispose();
    super.dispose();
  }

  bool _sent = false;
  String? _error;

  String _date(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

  String _statusText(SubscriptionController c) {
    switch (c.status.state) {
      case SubscriptionState.active:
        final end = c.status.expiresAt;
        return c.canEdit
            ? 'ساري حتى ${end == null ? '' : _date(end)} (باقي ${c.daysLeft} يوم)'
            : 'ساري لكن يحتاج فحص من الإنترنت. اتصل بالإنترنت.';
      case SubscriptionState.expired:
        return 'منتهي. التطبيق قراءة فقط.';
      case SubscriptionState.notFound:
        return 'بريدك مؤكّد. أدخل كود الاشتراك المرسل من مسؤول Seneb.';
      case SubscriptionState.unknown:
        return c.email == null
            ? 'في انتظار تأكيد البريد'
            : 'في انتظار فحص الاشتراك';
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: ListenableBuilder(
        listenable: c,
        builder: (context, _) => Scaffold(
          appBar: AppBar(
            title: const Text('الباقات والاشتراكات'),
            leading: BackButton(onPressed: () => context.go('/dashboard')),
          ),
          body: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 24, 16, 40),
                children: [
                  Card(
                    color: Theme.of(context).colorScheme.primaryContainer,
                    child: ListTile(
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 10,
                      ),
                      leading: const Icon(Icons.verified_user_outlined),
                      title: const Text('حالة الاشتراك'),
                      subtitle: Text(_statusText(c)),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            'تفعيل باقة الاشتراك',
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                          const SizedBox(height: 16),
                          TextField(
                            controller: _activation,
                            textDirection: TextDirection.ltr,
                            autocorrect: false,
                            enableSuggestions: false,
                            onChanged: (_) {
                              if (_activationFeedback != null) {
                                setState(() => _activationFeedback = null);
                              }
                            },
                            decoration: const InputDecoration(
                              labelText: 'كود تفعيل الاشتراك',
                              hintText: 'الصق كود الاشتراك هنا',
                              helperText:
                                  '٣٢ خانة من رسالة «كود تفعيل اشتراك Seneb»',
                            ),
                          ),
                          const SizedBox(height: 12),
                          if (c.email != null)
                            Text('الإيميل المؤكد: ${c.email}')
                          else if (c.service.loginEmail != null)
                            const Text('سجّل الدخول مجددًا من قائمة الحساب لتأكيد الاشتراك.')
                          else ...[
                            const Text(
                              'أكّد الإيميل اللي وصله كود الاشتراك عشان تفعّل الباقة.',
                            ),
                            const SizedBox(height: 8),
                            TextField(
                              controller: _email,
                              textDirection: TextDirection.ltr,
                              enabled: !c.busy,
                              onChanged: (_) => setState(() {
                                _sent = false;
                                _error = null;
                                _code.clear();
                              }),
                              keyboardType: TextInputType.emailAddress,
                              decoration: const InputDecoration(
                                labelText: 'الإيميل',
                                hintText: 'name@example.com',
                              ),
                            ),
                            const SizedBox(height: 12),
                            FilledButton(
                              onPressed: c.busy
                                  ? null
                                  : () async {
                                      final err = await c.sendCode(_email.text);
                                      if (mounted) {
                                        setState(() {
                                          _error = err;
                                          _sent = err == null;
                                        });
                                      }
                                    },
                              child: Text(
                                _sent
                                    ? 'إعادة إرسال كود الدخول'
                                    : 'إرسال كود الدخول',
                              ),
                            ),
                            if (_sent) ...[
                              const SizedBox(height: 12),
                              Text(
                                'افتح آخر رسالة على ${_email.text.trim()} وانسخ الأرقام هنا.',
                              ),
                              TextField(
                                controller: _code,
                                autofillHints: const [
                                  AutofillHints.oneTimeCode,
                                ],
                                textDirection: TextDirection.ltr,
                                maxLength: 8,
                                keyboardType: TextInputType.number,
                                decoration: const InputDecoration(
                                  labelText: 'كود الدخول · ٦ إلى ٨ أرقام',
                                ),
                              ),
                              const SizedBox(height: 12),
                              FilledButton(
                                onPressed: c.busy
                                    ? null
                                    : () async {
                                        final err = await c.verify(
                                          _email.text,
                                          _code.text,
                                        );
                                        if (mounted) {
                                          setState(() => _error = err);
                                        }
                                      },
                                child: const Text('تأكيد'),
                              ),
                            ],
                            if (_error != null)
                              Padding(
                                padding: const EdgeInsets.only(top: 8),
                                child: Text(
                                  _error!,
                                  style: TextStyle(
                                    color: Theme.of(context).colorScheme.error,
                                  ),
                                ),
                              ),
                          ],
                          const SizedBox(height: 12),
                          FilledButton(
                            onPressed: c.busy || c.email == null
                                ? null
                                : () async {
                                    final message = await c.activate(
                                      _activation.text,
                                    );
                                    if (!mounted) return;
                                    setState(
                                      () => _activationFeedback = message,
                                    );
                                  },
                            child: const Text('تفعيل الاشتراك'),
                          ),
                          if (_activationFeedback != null)
                            Text(_activationFeedback!),
                          if (c.email != null) ...[
                            const SizedBox(height: 12),
                            OutlinedButton(
                              onPressed: c.busy ? null : () => c.refresh(),
                              child: Text(
                                c.busy ? 'جاري الفحص...' : 'تحديث الحالة',
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  const SubscriptionPlans(),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
