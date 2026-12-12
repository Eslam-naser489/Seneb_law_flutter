import 'package:flutter_test/flutter_test.dart';
import 'package:seneb_law/core/validation/input_rules.dart';
import 'package:seneb_law/features/finance/presentation/finance_forms.dart';

void main() {
  test('contact fields accept optional values and Arabic digits', () {
    expect(InputRules.name('شركة النور ٢'), isNull);
    expect(InputRules.name('١٢٣'), isNotNull);
    expect(InputRules.phone(''), isNull);
    expect(InputRules.phone('+٢٠ ١٠ ١٢٣٤ ٥٦٧٨'), isNull);
    expect(InputRules.phone('abc01012345678'), isNotNull);
    expect(InputRules.whatsapp('٠١٠١٢٣٤٥٦٧٨'), isNull);
    expect(InputRules.nationalId('٢٩٠٠١٠١٠١٠٠٠٠١'), isNull);
    expect(InputRules.nationalId('1234'), isNotNull);
    expect(InputRules.email('office@example.org'), isNull);
    expect(InputRules.email('office@'), isNotNull);
    expect(InputRules.caseNumber('١٢٣/٢٠٢٦'), isNull);
    expect(InputRules.caseNumber('قضية'), isNotNull);
  });

  test('money, dates and integer fields validate the values used on save', () {
    expect(InputRules.amount('١٢٣٫٤٥'), isNull);
    expect(InputRules.amount('١٢٣٫٤٥٦'), isNotNull);
    expect(InputRules.amount('-٢'), isNotNull);
    expect(InputRules.amount('-٢', signed: true), isNull);
    expect(InputRules.amount('صفر'), isNotNull);
    expect(InputRules.amount('٠'), isNotNull);
    expect(InputRules.integer('۳۰'), 30);
    expect(InputRules.integer('3.5'), isNull);
    expect(financeDateError('', optional: true), isNull);
    expect(financeDateError('٢٠٢٦-٠٢-٣٠'), isNotNull);
    expect(parseFinanceDate('٢٠٢٤-٠٢-٢٩'), DateTime(2024, 2, 29));
  });
}
