import 'package:flutter_test/flutter_test.dart';
import 'package:ploutos/core/money/money.dart';

void main() {
  group('Money.tryParse', () {
    final cases = <String, int?>{
      '12': 1200,
      '12.5': 1250,
      '12,50': 1250,
      '-4.80': -480,
      '+3200': 320000,
      '1.234,56': 123456,
      '1,234.56': 123456,
      '1 234,56': 123456,
      '1.234': 123400,
      '€ 9.99': 999,
      '': null,
      'abc': null,
      '1.2.3,x': null,
    };
    cases.forEach((input, expected) {
      test('"$input" -> $expected', () {
        expect(Money.tryParse(input, 'EUR')?.minor, expected);
      });
    });

    test('zero-decimal currency', () {
      expect(Money.tryParse('1500', 'JPY')!.minor, 1500);
      expect(Money.tryParse('1,500', 'JPY')!.minor, 1500);
    });
  });

  test('arithmetic is exact', () {
    var total = const Money.zero('EUR');
    for (var i = 0; i < 10; i++) {
      total += const Money(10, 'EUR'); // 0.10 ten times
    }
    expect(total, const Money(100, 'EUR'));
  });

  test('mixing currencies throws', () {
    expect(() => const Money(1, 'EUR') + const Money(1, 'USD'), throwsArgumentError);
  });

  test('format', () {
    expect(const Money(-480, 'EUR').format(locale: 'en'), '-€4.80');
    expect(const Money(320000, 'EUR').format(locale: 'en', signed: true), '+€3,200.00');
  });
}
