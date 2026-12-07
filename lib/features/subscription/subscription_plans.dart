import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

class SubscriptionPlans extends StatelessWidget {
  const SubscriptionPlans({super.key});

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text('الباقات وطرق الدفع', style: Theme.of(context).textTheme.titleLarge),
      for (final plan in const [
        ('شهر واحد', 300),
        ('٦ شهور', 1500),
        ('سنة كاملة', 3000),
      ])
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        plan.$1,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                    Text(
                      '${plan.$2} ج.م',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      icon: const Icon(
                        Icons.send_rounded,
                        color: Color(0xff79449a),
                      ),
                      label: const Text('إنستا باي'),
                      onPressed: () => _payment(context, plan, true),
                    ),
                    OutlinedButton.icon(
                      icon: const Icon(
                        Icons.account_balance_wallet_rounded,
                        color: Color(0xffbe1732),
                      ),
                      label: const Text('فودافون كاش'),
                      onPressed: () => _payment(context, plan, false),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
    ],
  );

  static Future<void> _payment(
    BuildContext context,
    (String, int) plan,
    bool insta,
  ) {
    const ipn = 'https://ipn.eg/S/eslam_nasser123/instapay/9c8NkM';
    const wallet = '01003445139';
    final canDial = defaultTargetPlatform == TargetPlatform.android;
    final recipient = insta ? 'eslam_nasser123@instapay' : wallet;
    return showDialog<void>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text('${insta ? 'إنستا باي' : 'فودافون كاش'} · ${plan.$1}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'المبلغ المطلوب: ${plan.$2} جنيه',
              style: Theme.of(dialog).textTheme.titleLarge,
            ),
            const SizedBox(height: 12),
            SelectableText(recipient, textDirection: TextDirection.ltr),
            const SizedBox(height: 8),
            Text(
              insta
                  ? 'افتح رابط المستلم، وأدخل مبلغ الباقة ثم راجع التحويل في إنستا باي.'
                  : 'من خط فودافون اطلب الكود التالي، وأدخل رقم المحفظة ومبلغ الباقة ثم أكّد من هاتفك.',
            ),
            if (!insta)
              const SelectableText('*9*7#', textDirection: TextDirection.ltr),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('إغلاق'),
          ),
          TextButton(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: recipient));
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('تم نسخ بيانات المستلم')),
                );
              }
            },
            child: const Text('نسخ المستلم'),
          ),
          if (insta || canDial)
            FilledButton(
              onPressed: () async {
                final uri = Uri.parse(insta ? ipn : 'tel:*9*7%23');
                try {
                  if (await launchUrl(
                    uri,
                    mode: LaunchMode.externalApplication,
                  )) {
                    return;
                  }
                } on PlatformException {
                  /* Show the same manual fallback. */
                }
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text(
                        'تعذّر فتح تطبيق الدفع. استخدم بيانات المستلم الظاهرة.',
                      ),
                    ),
                  );
                }
              },
              child: Text(insta ? 'فتح رابط إنستا باي' : 'فتح الاتصال'),
            ),
        ],
      ),
    );
  }
}
