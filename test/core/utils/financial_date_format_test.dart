import 'package:flutter_test/flutter_test.dart';
import 'package:h3ga_finanzas/core/utils/financial_date_format.dart';

void main() {
  test('converts audit instants to Cancún and respects day changes', () {
    expect(FinancialDateFormat.instant('2026-12-10T19:56:45.608Z'),
        '10/12/2026 · 14:56 h');
    expect(FinancialDateFormat.instant('2026-12-11T04:30:00Z'),
        '10/12/2026 · 23:30 h');
    expect(FinancialDateFormat.instant('2026-12-10T14:56:45-05:00'),
        '10/12/2026 · 14:56 h');
    expect(FinancialDateFormat.instant('2026-12-10'), 'No registrado');
    expect(FinancialDateFormat.civil(DateTime.utc(2026, 12, 10)), '10/12/2026');
  });

  test('displays the inclusive Thursday of a Friday–Thursday cut', () {
    expect(
        FinancialDateFormat.cutPeriod(
            '2026-12-11T05:00:00Z', '2026-12-18T05:00:00Z'),
        'Del 11/12/2026 al 17/12/2026');
  });
}
