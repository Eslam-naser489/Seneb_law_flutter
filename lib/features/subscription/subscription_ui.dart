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
                        text,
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
        return 'بريدك مؤكّد. أدخل كود الاشتراك المرسل من مسؤول سينب.';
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
            title: const Text('الاشتراك'),
            leading: BackButton(onPressed: () => context.go('/dashboard')),
          ),
          body: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 24, 16, 40),
                children: [const SubscriptionPlans()],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
