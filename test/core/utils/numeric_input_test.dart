import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:h3ga_finanzas/core/utils/numeric_input.dart';

void main() {
  const prior = TextEditingValue(
      text: '42.50', selection: TextSelection.collapsed(offset: 5));

  test(
      'decimal input keeps valid pasted amounts, a decimal draft, zero and empty',
      () {
    final input = NumericInput(integerDigits: 8);
    for (final value in ['', '0', '0.00', '42.', '12345678.90']) {
      final edit = TextEditingValue(
          text: value,
          selection: TextSelection.collapsed(offset: value.length));
      expect(input.formatEditUpdate(prior, edit), edit);
    }
  });
  test('invalid paste preserves the prior value and selection in full', () {
    final input = NumericInput(integerDigits: 8);
    for (final value in [
      'x123',
      '-42',
      '1,25',
      '1.000,99',
      '1.2.3',
      '1.234',
      '123456789',
      '12\n'
    ]) {
      expect(
          input.formatEditUpdate(prior, TextEditingValue(text: value)), prior);
    }
  });
  test('whole numbers use a separate format from amounts and percentages', () {
    final integer = NumericInput(integerDigits: 5, fractionDigits: 0);
    final percent = NumericInput(integerDigits: 3);
    const zero = TextEditingValue(text: '0');
    expect(
        integer
            .formatEditUpdate(zero, const TextEditingValue(text: '32767'))
            .text,
        '32767');
    expect(integer.formatEditUpdate(zero, const TextEditingValue(text: '1.1')),
        zero);
    expect(
        percent
            .formatEditUpdate(zero, const TextEditingValue(text: '100.00'))
            .text,
        '100.00');
    expect(
        percent.formatEditUpdate(zero, const TextEditingValue(text: '1234.50')),
        zero);
  });
}
