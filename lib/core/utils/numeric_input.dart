import 'package:flutter/services.dart';

/// Rejects an invalid replacement in full, including pasted text.
class NumericInput extends TextInputFormatter {
  NumericInput({required int integerDigits, int fractionDigits = 2})
      : _draft = RegExp(_pattern(integerDigits, fractionDigits));

  final RegExp _draft;

  static String _pattern(int integers, int fractions) {
    final decimal = fractions == 0 ? '' : '(?:\\.[0-9]{0,$fractions})?';
    return '^(?:[0-9]{1,$integers}$decimal)?\$';
  }

  @override
  TextEditingValue formatEditUpdate(
          TextEditingValue oldValue, TextEditingValue newValue) =>
      _draft.hasMatch(newValue.text) ? newValue : oldValue;
}
