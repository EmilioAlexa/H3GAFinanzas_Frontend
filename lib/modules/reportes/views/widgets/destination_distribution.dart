import 'package:decimal/decimal.dart';

import '../../models/report_row_model.dart';

/// Presentation-only grouping. The original report rows remain available to
/// tables and exports with their beneficiaries and operation-level metadata.
List<ReportRowModel> groupReportDestinations(
    Iterable<ReportRowModel> rows, Decimal total) {
  final amounts = <String, Decimal>{};
  final titles = <String, String>{};
  for (final row in rows) {
    if (!row.hasAmount) continue;
    final title = row.title.trim().replaceAll(RegExp(r'\s+'), ' ');
    final key = title.toLowerCase();
    titles.putIfAbsent(key, () => title);
    amounts.update(key, (amount) => amount + row.amount,
        ifAbsent: () => row.amount);
  }
  return [
    for (final entry in amounts.entries)
      ReportRowModel(
        title: titles[entry.key]!,
        amount: entry.value,
        percentage: total > Decimal.zero
            ? Decimal.parse(((entry.value * Decimal.fromInt(100)) / total)
                .toDecimal(
                  scaleOnInfinitePrecision: 2,
                  toBigInt: (value) => value.round(),
                )
                .toStringAsFixed(2))
            : null,
      ),
  ];
}
