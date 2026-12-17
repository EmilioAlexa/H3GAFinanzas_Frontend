import 'package:decimal/decimal.dart';

import '../../../core/network/finanzas_api.dart';
import '../fixtures/reportes_demo_fixtures.dart';
import '../models/report_data_model.dart';
import '../models/report_filters_model.dart';
import '../models/report_point_model.dart';
import '../models/report_row_model.dart';
import '../models/report_type_model.dart';

class ReportesRepository {
  const ReportesRepository({required this.demoMode, this.api});

  final bool demoMode;
  final FinanzasApi? api;

  Future<ReportDataModel> load(
      ReportType type, ReportFiltersModel filters) async {
    if (demoMode) return findDemo(type)!;
    final response = await api!.dio
        .get<dynamic>('/finanzas/reportes/${type.key}', queryParameters: {
      'fecha_desde': filters.from.toIso8601String().substring(0, 10),
      'fecha_hasta': filters.to.toIso8601String().substring(0, 10),
      'granularidad': filters.granularity.toLowerCase(),
      'comparar': filters.compare,
      if (filters.service != 'Todos los servicios') 'servicio': filters.service,
      if (filters.saleType != 'Todos los tipos') 'tipo_venta': filters.saleType,
      if (!filters.paymentMethod.startsWith('Todos'))
        'metodo_pago': filters.paymentMethod,
    });
    final body = apiMap(response.data);
    final summary = apiMap(body['resumen']);
    final comparison = apiMap(body['comparacion']);
    Decimal money(Object? value) =>
        Decimal.parse(apiText(value).isEmpty ? '0' : apiText(value));
    final rows = (body['datos'] as List).map(apiMap).toList();
    final reportTotal = money(summary['total']);
    // `datos` is the complete filtered aggregate returned by this endpoint;
    // compute against it before any presentation filtering can take place.
    final imssTotal = type == ReportType.imss
        ? rows.fold(Decimal.zero,
            (sum, row) => sum + money(row['monto_comision'] ?? row['monto']))
        : Decimal.zero;
    final rawIncomePoints = [
      for (final r in rows)
        if (apiText(r['monto']).isNotEmpty && apiText(r['periodo']).isNotEmpty)
          ReportPointModel(
            label: apiText(r['periodo']),
            amount: money(r['monto']),
          ),
    ];
    final previousRows =
        (comparison['datos'] as List? ?? []).map(apiMap).toList();
    final rawPreviousPoints = [
      for (final r in previousRows)
        if (apiText(r['monto']).isNotEmpty && apiText(r['periodo']).isNotEmpty)
          ReportPointModel(
            label: apiText(r['periodo']),
            amount: money(r['monto']),
          ),
    ];
    final currentPeriod = apiMap(body['periodo']);
    final previousPeriod = apiMap(comparison['periodo_anterior']);
    final alignedSeries = type == ReportType.ingresos && filters.compare
        ? _alignComparisonSeries(
            granularity: filters.granularity,
            currentFrom: apiText(currentPeriod['desde']),
            currentThrough: apiText(currentPeriod['hasta']),
            previousFrom: apiText(previousPeriod['desde']),
            previousThrough: apiText(previousPeriod['hasta']),
            currentPoints: rawIncomePoints,
            previousPoints: rawPreviousPoints,
          )
        : null;
    return ReportDataModel(
      type: type,
      serverCalculated: true,
      total: reportTotal,
      personalTotal: money(summary['total_personas']),
      variation: comparison['variacion_porcentual'] == null
          ? null
          : money(comparison['variacion_porcentual']),
      comparisonTotal: comparison['total_anterior'] == null
          ? null
          : money(comparison['total_anterior']),
      rows: [
        for (final r in rows)
          ReportRowModel(
            title: apiText(r['destino'] ??
                r['tipo_venta'] ??
                r['metodo_pago'] ??
                r['contrato'] ??
                r['periodo']),
            subtitle: apiText(r['beneficiario'] ?? r['periodo']),
            period: r['periodo']?.toString(),
            average: r['porcentaje_aplicado_promedio'] == null
                ? null
                : money(r['porcentaje_aplicado_promedio']),
            service: r['servicio']?.toString(),
            amount: money(r['monto_comision'] ?? r['monto']),
            hasAmount: apiText(r['monto_comision'] ?? r['monto']).isNotEmpty,
            count: (r['cantidad_pagos'] as num?)?.toInt(),
            percentage: switch (type) {
              ReportType.ingresos => reportTotal <= Decimal.zero
                  ? null
                  : _sharePercent(
                      money(r['monto']),
                      reportTotal,
                    ),
              ReportType.imss => imssTotal <= Decimal.zero
                  ? null
                  : _sharePercent(
                      money(r['monto_comision'] ?? r['monto']),
                      imssTotal,
                    ),
              _ => r['porcentaje_del_total'] == null
                  ? null
                  : money(r['porcentaje_del_total']),
            },
            status: r['estado_comision']?.toString(),
          )
      ],
      points: type == ReportType.ingresos
          ? alignedSeries?.current ?? rawIncomePoints
          : [],
      comparisonPoints: alignedSeries?.previous ?? const [],
      serviceBreakdown: [
        for (final r in (body['por_servicio'] as List? ?? []).map(apiMap))
          if (apiText(r['monto']).isNotEmpty &&
              apiText(r['servicio']).isNotEmpty)
            ReportRowModel(
                title: apiText(r['servicio']),
                amount: money(r['monto']),
                percentage:
                    r['porcentaje'] == null ? null : money(r['porcentaje']))
      ],
    );
  }

  List<ReportDataModel> listDemo() =>
      List.unmodifiable(ReportesDemoFixtures.reports.values);

  ReportDataModel? findDemo(ReportType type) =>
      ReportesDemoFixtures.reports[type];
}

Decimal _sharePercent(Decimal amount, Decimal total) =>
    Decimal.parse(((amount * Decimal.fromInt(100)) / total)
        .toDecimal(
          scaleOnInfinitePrecision: 2,
          toBigInt: (value) => value.round(),
        )
        .toStringAsFixed(2));

({List<ReportPointModel> current, List<ReportPointModel> previous})?
    _alignComparisonSeries({
  required String granularity,
  required String currentFrom,
  required String currentThrough,
  required String previousFrom,
  required String previousThrough,
  required List<ReportPointModel> currentPoints,
  required List<ReportPointModel> previousPoints,
}) {
  if ([currentFrom, currentThrough, previousFrom, previousThrough]
      .any((value) => value.isEmpty)) {
    return null;
  }
  if (currentPoints.isEmpty && previousPoints.isEmpty) {
    return (current: const [], previous: const []);
  }

  final currentBuckets =
      _reportBuckets(currentFrom, currentThrough, granularity);
  final previousBuckets =
      _reportBuckets(previousFrom, previousThrough, granularity);
  if (currentBuckets.isEmpty || previousBuckets.isEmpty) return null;
  return (
    current: _fillBuckets(currentBuckets, currentPoints, granularity),
    previous: _fillBuckets(previousBuckets, previousPoints, granularity),
  );
}

List<ReportPointModel> _fillBuckets(
  List<String> buckets,
  List<ReportPointModel> points,
  String granularity,
) {
  final amounts = <String, Decimal>{};
  for (final point in points) {
    final date = _parseReportDate(point.label);
    if (date == null) continue;
    final key = _bucketKey(date, granularity);
    amounts.update(key, (amount) => amount + point.amount,
        ifAbsent: () => point.amount);
  }
  return [
    for (final bucket in buckets)
      ReportPointModel(label: bucket, amount: amounts[bucket] ?? Decimal.zero),
  ];
}

List<String> _reportBuckets(String from, String through, String granularity) {
  final first = _parseReportDate(from);
  final last = _parseReportDate(through);
  if (first == null || last == null || last.isBefore(first)) return const [];
  final start = _bucketDate(first, granularity);
  final end = _bucketDate(last, granularity);
  final buckets = <String>[];
  var cursor = start;
  while (!cursor.isAfter(end)) {
    buckets.add(_dateKey(cursor));
    cursor = switch (granularity.toLowerCase()) {
      'semanal' => cursor.add(const Duration(days: 7)),
      'anual' => DateTime.utc(cursor.year + 1),
      _ => DateTime.utc(cursor.year, cursor.month + 1),
    };
  }
  return buckets;
}

DateTime _bucketDate(DateTime date, String granularity) =>
    switch (granularity.toLowerCase()) {
      'semanal' =>
        date.subtract(Duration(days: (date.weekday - DateTime.friday + 7) % 7)),
      'anual' => DateTime.utc(date.year),
      _ => DateTime.utc(date.year, date.month),
    };

String _bucketKey(DateTime date, String granularity) =>
    _dateKey(_bucketDate(date, granularity));

String _dateKey(DateTime date) => '${date.year.toString().padLeft(4, '0')}-'
    '${date.month.toString().padLeft(2, '0')}-'
    '${date.day.toString().padLeft(2, '0')}';

DateTime? _parseReportDate(String value) {
  final normalized = switch (value.length) {
    4 => '$value-01-01',
    7 => '$value-01',
    _ => value,
  };
  return DateTime.tryParse(normalized)?.toUtc();
}
