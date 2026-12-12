import '../money/money.dart';
import '../security/pin_hasher.dart';

class InputRules {
  static String? requiredText(String? input, {int? limit}) {
    final value = input?.trim() ?? '';
    if (value.isEmpty) return 'هذا الحقل مطلوب.';
    if (limit != null && value.length > limit) {
      return 'الحد الأقصى $limit حرفًا.';
    }
    return null;
  }

  static String? name(String? input) {
    final required = requiredText(input, limit: 150);
    if (required != null) return required;
    return RegExp(r'\p{L}', unicode: true).hasMatch(input!)
        ? null
        : 'اكتب الاسم بالحروف؛ يمكن أن يتضمن أرقامًا.';
  }

  static String? phone(String? input) {
    final value = PinHasher.normalize(input?.trim() ?? '');
    if (value.isEmpty) return null;
    final compact = value.replaceAll(RegExp(r'[\s()\-]'), '');
    return RegExp(r'^\+?[0-9]{7,15}$').hasMatch(compact)
        ? null
        : 'أدخل رقم هاتف من ٧ إلى ١٥ رقمًا، مع رمز الدولة عند الحاجة.';
  }

  static String? whatsapp(String? input) {
    final error = phone(input);
    final value = PinHasher.normalize(
      input?.trim() ?? '',
    ).replaceAll(RegExp(r'[\s()\-]'), '');
    if (error != null || value.isEmpty) return error;
    return RegExp(
          r'^(01[0-9]{9}|(?:00)?201[0-9]{9}|\+[1-9][0-9]{7,14})$',
        ).hasMatch(value)
        ? null
        : 'اكتب رقم موبايل مصريًا أو رقمًا دوليًا يبدأ بعلامة +.';
  }

  static String? email(String? input) {
    final value = input?.trim() ?? '';
    return value.isEmpty ||
            RegExp(r'^[^\s@]+@[^\s@.]+(?:\.[^\s@.]+)+$').hasMatch(value)
        ? null
        : 'أدخل بريدًا بصيغة name@example.com.';
  }

  static String? nationalId(String? input) {
    final value = PinHasher.normalize(input?.trim() ?? '');
    return value.isEmpty || RegExp(r'^[0-9]{14}$').hasMatch(value)
        ? null
        : 'الرقم القومي يجب أن يتكون من ١٤ رقمًا.';
  }

  static String? caseNumber(String? input) {
    if (input == null || input.trim().isEmpty) return 'برجاء إدخال رقم القضية';
    return RegExp(r'[0-9]').hasMatch(PinHasher.normalize(input))
        ? null
        : 'أدخل رقم القضية، مثل ١٢٣ لسنة ٢٠٢٦.';
  }

  static String? amount(String? input, {bool signed = false}) {
    if (input == null || input.trim().isEmpty) return 'أدخل المبلغ بالجنيه.';
    try {
      final value = Money.parse(input).amountMinor;
      if (value == 0) return 'المبلغ لا يمكن أن يكون صفرًا.';
      if (!signed && value < 0) return 'أدخل مبلغًا أكبر من صفر.';
    } on FormatException catch (e) {
      return e.message;
    } on RangeError {
      return 'المبلغ خارج النطاق المسموح.';
    }
    return null;
  }

  static int? integer(String? input) {
    final value = PinHasher.normalize(input?.trim() ?? '');
    return RegExp(r'^[0-9]+$').hasMatch(value) ? int.tryParse(value) : null;
  }
}
