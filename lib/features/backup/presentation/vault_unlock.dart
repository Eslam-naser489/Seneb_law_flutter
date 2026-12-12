import '../../../app/settings/appearance_settings.dart';
import 'dart:io';
import 'archive_picker.dart';
import 'package:flutter/material.dart';
import '../../../core/storage/office_cipher.dart';

class VaultUnlock extends StatefulWidget {
  const VaultUnlock({
    super.key,
    required this.setup,
    this.restore,
    required this.unlock,
  });
  final Future<void> Function(OfficeCipher, File)? restore;
  final bool setup;
  final Future<void> Function(OfficeCipher) unlock;
  @override
  State<VaultUnlock> createState() => _VaultUnlockState();
}

class _VaultUnlockState extends State<VaultUnlock> {
  final phrase = TextEditingController(), confirm = TextEditingController();
  final phraseKey = GlobalKey<FormFieldState<String>>();
  final confirmKey = GlobalKey<FormFieldState<String>>();
  bool busy = false;
  String? error;
  @override
  void dispose() {
    phrase.dispose();
    confirm.dispose();
    super.dispose();
  }

  Future<void> submit({bool recovering = false}) async {
    if (busy) return;
    final valid = phraseKey.currentState!.validate();
    final confirmed =
        recovering || !widget.setup || confirmKey.currentState!.validate();
    if (!valid || !confirmed) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      if (!recovering && widget.setup && phrase.text != confirm.text) {
        throw const FormatException('العبارتان غير متطابقتين.');
      }
      final cipher = OfficeCipher(phrase.text);
      if (recovering) {
        final restored = await withPickedArchive((file) async {
          await widget.restore!(cipher, file);
          return true;
        });
        if (restored != true) return;
      }
      await widget.unlock(cipher);
    } catch (e) {
      if (mounted) {
        setState(
          () => error = e is FormatException
              ? e.message
              : 'تعذر فتح المكتب. تحقق من العبارة وسلامة القاعدة والمرفقات ومساحة التخزين.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.all(24),
          children: [
            Text(
              widget.setup
                  ? context.bilingual(
                      'تأمين بيانات المكتب',
                      'Secure office data',
                    )
                  : context.bilingual(
                      'فتح قاعدة المكتب',
                      'Unlock office database',
                    ),
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            Text(
              widget.setup
                  ? context.bilingual(
                      'اختر عبارة استعادة مستقلة عن أرقام الفريق واحفظها خارج الجهاز. ستحتاج إليها لفتح المكتب واستعادة نسخه على جهاز جديد.',
                      'Choose a recovery phrase separate from staff PINs and store it off this device. You will need it to open the office and restore backups on a new device.',
                    )
                  : context.bilingual(
                      'أدخل عبارة استعادة المكتب، ثم افتح حسابك برقمك الفردي.',
                      'Enter the office recovery phrase, then sign in with your personal PIN.',
                    ),
            ),
            TextFormField(
              key: phraseKey,
              autovalidateMode: AutovalidateMode.onUserInteraction,
              validator: (v) => (v ?? '').trim().length < 12
                  ? context.bilingual(
                      'أدخل عبارة استعادة من ١٢ حرفًا على الأقل.',
                      'Enter a recovery phrase of at least 12 characters.',
                    )
                  : null,
              controller: phrase,
              obscureText: true,
              enableSuggestions: false,
              autocorrect: false,
              decoration: InputDecoration(
                labelText: context.bilingual(
                  'عبارة الاستعادة',
                  'Recovery phrase',
                ),
              ),
            ),
            if (widget.setup)
              TextFormField(
                key: confirmKey,
                autovalidateMode: AutovalidateMode.onUserInteraction,
                validator: (v) => v == phrase.text
                    ? null
                    : context.bilingual(
                        'أعد كتابة عبارة الاستعادة نفسها.',
                        'Re-enter the same recovery phrase.',
                      ),
                controller: confirm,
                obscureText: true,
                decoration: InputDecoration(
                  labelText: context.bilingual(
                    'تأكيد عبارة الاستعادة',
                    'Confirm recovery phrase',
                  ),
                ),
              ),
            if (widget.restore != null)
              OutlinedButton(
                onPressed: busy ? null : () => submit(recovering: true),
                child: Text(
                  context.bilingual(
                    'استعادة مكتب من نسخة مشفرة',
                    'Restore office from an encrypted backup',
                  ),
                ),
              ),
            if (error != null) Text(error!),
            FilledButton(
              onPressed: busy ? null : submit,
              child: Text(
                busy
                    ? context.bilingual('جارٍ الفتح…', 'Unlocking…')
                    : context.bilingual('متابعة', 'Continue'),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
