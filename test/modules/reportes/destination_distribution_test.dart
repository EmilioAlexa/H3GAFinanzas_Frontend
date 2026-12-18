import 'package:decimal/decimal.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:h3ga_finanzas/modules/reportes/models/report_row_model.dart';
import 'package:h3ga_finanzas/modules/reportes/views/widgets/destination_distribution.dart';

void main() {
  test(
      'groups the whole interval by concept without beneficiary or operation metadata',
      () {
    final source = [
      ReportRowModel(
          title: ' Asesor ',
          subtitle: 'Ana',
          amount: Decimal.parse('4500.01'),
          count: 4,
          percentage: Decimal.fromInt(99)),
      ReportRowModel(
          title: 'asesor',
          subtitle: 'Luis',
          amount: Decimal.parse('499.99'),
          count: 4),
      ReportRowModel(
          title: 'Director', subtitle: 'Marta', amount: Decimal.fromInt(2000)),
      ReportRowModel(title: 'Empresa', amount: Decimal.fromInt(3000)),
    ];
    final grouped = groupReportDestinations(source, Decimal.fromInt(10000));
    expect(grouped.map((r) => r.title), ['Asesor', 'Director', 'Empresa']);
    expect(grouped.map((r) => r.amount),
        [Decimal.fromInt(5000), Decimal.fromInt(2000), Decimal.fromInt(3000)]);
    expect(grouped.map((r) => r.percentage),
        [Decimal.fromInt(50), Decimal.fromInt(20), Decimal.fromInt(30)]);
    expect(grouped.fold(Decimal.zero, (sum, row) => sum + row.amount),
        Decimal.fromInt(10000));
    expect(
        grouped.every(
            (r) => r.subtitle == null && r.count == null && r.status == null),
        isTrue);
    expect(source.first.subtitle, 'Ana');
    expect(source.first.percentage, Decimal.fromInt(99));
    expect(source, hasLength(4));
  });

  test('keeps already aggregated rows and real additional concepts', () {
    final source = [
      ReportRowModel(title: 'IMSS', amount: Decimal.fromInt(60)),
      ReportRowModel(title: 'Concepto especial', amount: Decimal.fromInt(40)),
    ];
    final result = groupReportDestinations(source, Decimal.fromInt(100));
    expect(result.map((r) => r.title), ['IMSS', 'Concepto especial']);
    expect(result.map((r) => r.amount), source.map((r) => r.amount));
    expect(result.map((r) => r.percentage),
        [Decimal.fromInt(60), Decimal.fromInt(40)]);
  });

  test('uses Decimal sums and two-decimal display percentages', () {
    final rows = [
      ReportRowModel(title: 'Asesor', amount: Decimal.parse('0.10')),
      ReportRowModel(title: 'Asesor', amount: Decimal.parse('0.20')),
      ReportRowModel(title: 'Empresa', amount: Decimal.parse('0.60')),
    ];
    final grouped = groupReportDestinations(rows, Decimal.parse('0.90'));
    expect(grouped.first.amount, Decimal.parse('0.30'));
    expect(grouped.first.percentage, Decimal.parse('33.33'));
    expect(grouped.last.percentage, Decimal.parse('66.67'));
  });

  test(
      'zero total keeps percentage undefined and incomplete amounts are excluded',
      () {
    final grouped = groupReportDestinations([
      ReportRowModel(title: 'Asesor', amount: Decimal.zero),
      ReportRowModel(
          title: 'Empresa', amount: Decimal.fromInt(5), hasAmount: false),
    ], Decimal.zero);
    expect(grouped.single.percentage, isNull);
    expect(grouped.single.title, 'Asesor');
    expect(groupReportDestinations([], Decimal.zero), isEmpty);
  });

  test(
      'mismatched total never redistributes or normalizes the supplied amounts',
      () {
    final grouped = groupReportDestinations([
      ReportRowModel(title: 'Asesor', amount: Decimal.fromInt(25)),
      ReportRowModel(title: 'Empresa', amount: Decimal.fromInt(25)),
    ], Decimal.fromInt(100));
    expect(grouped.map((r) => r.percentage),
        [Decimal.fromInt(25), Decimal.fromInt(25)]);
    expect(grouped.fold(Decimal.zero, (sum, r) => sum + r.amount),
        Decimal.fromInt(50));
  });
}
