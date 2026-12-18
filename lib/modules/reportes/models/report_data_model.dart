import 'package:decimal/decimal.dart';

import 'report_point_model.dart';
import 'report_row_model.dart';
import 'report_type_model.dart';

class ReportDataModel {
  const ReportDataModel({
    required this.type,
    required this.total,
    required this.rows,
    this.points = const [],
    this.comparisonPoints = const [],
    this.serverCalculated = false,
    this.personalTotal,
    this.variation,
    this.comparisonTotal,
    this.serviceBreakdown = const [],
  });

  final bool serverCalculated;
  final Decimal? personalTotal;
  final Decimal? variation;
  final ReportType type;
  final Decimal total;
  final List<ReportRowModel> rows;
  final List<ReportPointModel> points;

  /// Only complete, comparable historical buckets may populate this series.
  /// The current API adapter supplies totals only and leaves this empty.
  final List<ReportPointModel> comparisonPoints;
  final Decimal? comparisonTotal;
  final List<ReportRowModel> serviceBreakdown;
}
