import 'package:decimal/decimal.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:h3ga_finanzas/core/network/finanzas_api.dart';
import 'package:h3ga_finanzas/modules/reportes/models/report_filters_model.dart';
import 'package:h3ga_finanzas/modules/reportes/models/report_type_model.dart';
import 'package:h3ga_finanzas/modules/reportes/repositories/reportes_repository.dart';

void main() {
  Future<dynamic> loadApiReport({
    required ReportType type,
    required List<Map<String, Object?>> rows,
    required String total,
    String granularity = 'Mensual',
  }) async {
    final dio = Dio()
      ..interceptors.add(InterceptorsWrapper(onRequest: (request, handler) {
        handler.resolve(Response(requestOptions: request, data: {
          'resumen': {'total': total},
          'datos': rows,
          'comparacion': <String, Object?>{},
          'por_servicio': <Map<String, Object?>>[],
        }));
      }));
    return ReportesRepository(demoMode: false, api: FinanzasApi(dio)).load(
      type,
      ReportFiltersModel(
        from: DateTime(2026, 1),
        to: DateTime(2026, 12, 31),
        granularity: granularity,
        compare: false,
      ),
    );
  }

  test('demo repository contains only the five report routes in OpenAPI', () {
    const repository = ReportesRepository(demoMode: true);
    expect(
      repository.listDemo().map((report) => report.type).toSet(),
      ReportType.values.toSet(),
    );
  });

  test('commission destination demo total reconciles exactly', () {
    const repository = ReportesRepository(demoMode: true);
    final report = repository.findDemo(ReportType.comisionesDestino)!;
    final total =
        report.rows.fold(Decimal.zero, (sum, row) => sum + row.amount);
    expect(total, Decimal.parse('40000'));
    expect(report.total, total);
  });

  test('IMSS demo contains only supported service modalities', () {
    const repository = ReportesRepository(demoMode: true);
    final report = repository.findDemo(ReportType.imss)!;
    expect(
        report.rows.every((row) => {
              'Modalidad 10',
              'Modalidad 40',
              'M40 Retroactiva'
            }.contains(row.service)),
        isTrue);
    expect(report.total, Decimal.parse('15000'));
  });

  test('income period shares use the complete filtered total', () async {
    final report = await loadApiReport(
      type: ReportType.ingresos,
      total: '74400.00',
      rows: [
        {'periodo': '2026-11-01', 'monto': '60250.00'},
        {'periodo': '2026-12-01', 'monto': '14150.00'},
      ],
    );
    expect(report.rows.map((row) => row.percentage), [
      Decimal.parse('80.98'),
      Decimal.parse('19.02'),
    ]);
    expect(
        report.rows.fold(Decimal.zero, (total, row) => total + row.percentage!),
        Decimal.parse('100.00'));
  });

  test('income shares work for weekly, monthly and annual aggregates',
      () async {
    for (final granularity in ['Semanal', 'Mensual', 'Anual']) {
      final report = await loadApiReport(
        type: ReportType.ingresos,
        granularity: granularity,
        total: '100.00',
        rows: [
          {'periodo': 'period-1', 'monto': '25.00'},
          {'periodo': 'period-2', 'monto': '75.00'},
        ],
      );
      expect(
          report.rows.map((row) => row.percentage),
          [
            Decimal.parse('25.00'),
            Decimal.parse('75.00'),
          ],
          reason: granularity);
    }
  });

  test('zero income total leaves shares unavailable', () async {
    final report = await loadApiReport(
      type: ReportType.ingresos,
      total: '0.00',
      rows: [
        {'periodo': '2026-11-01', 'monto': '0.00'},
      ],
    );
    expect(report.rows.single.percentage, isNull);
  });

  test('IMSS column value is participation, not applied contractual rate',
      () async {
    final report = await loadApiReport(
      type: ReportType.imss,
      total: '100.00',
      rows: [
        {
          'contrato': 'contract-a',
          'monto_comision': '40.00',
          'porcentaje_aplicado_promedio': '25.00',
        },
        {
          'contrato': 'contract-b',
          'monto_comision': '60.00',
          'porcentaje_aplicado_promedio': null,
        },
      ],
    );
    expect(report.rows.map((row) => row.percentage), [
      Decimal.parse('40.00'),
      Decimal.parse('60.00'),
    ]);
    expect(report.rows.first.average, Decimal.parse('25.00'));
    expect(
        report.rows.fold(Decimal.zero, (total, row) => total + row.percentage!),
        Decimal.parse('100.00'));
  });

  test('IMSS rows without a positive report total have no derived share',
      () async {
    final report = await loadApiReport(
      type: ReportType.imss,
      total: '0.00',
      rows: [
        {'contrato': 'contract-a', 'monto_comision': '0.00'},
      ],
    );
    expect(report.rows.single.percentage, isNull);
  });

  test('API comparison builds aligned income series and fills empty buckets',
      () async {
    final dio = Dio()
      ..interceptors.add(InterceptorsWrapper(onRequest: (request, handler) {
        handler.resolve(Response(requestOptions: request, data: {
          'periodo': {'desde': '2026-03-01', 'hasta': '2026-03-31'},
          'resumen': {'total': '12000.00'},
          'datos': [
            {'periodo': '2026-03-01', 'monto': '12000.00'},
          ],
          'comparacion': {
            'periodo_anterior': {
              'desde': '2026-02-01',
              'hasta': '2026-02-28',
            },
            'total_anterior': '0.00',
            'variacion_porcentual': null,
            'datos': <Map<String, String>>[],
          },
          'por_servicio': <Map<String, String>>[],
        }));
      }));
    final repository = ReportesRepository(
      demoMode: false,
      api: FinanzasApi(dio),
    );
    final report = await repository.load(
      ReportType.ingresos,
      ReportFiltersModel(
        from: DateTime(2026, 3),
        to: DateTime(2026, 3, 31),
        granularity: 'Mensual',
        compare: true,
      ),
    );

    expect(report.points.map((point) => point.label), ['2026-03-01']);
    expect(report.points.single.amount, Decimal.parse('12000.00'));
    expect(report.comparisonPoints.map((point) => point.label), ['2026-02-01']);
    expect(report.comparisonPoints.single.amount, Decimal.zero);
    expect(report.variation, isNull);
  });

  test('API keeps both series empty when both selected periods have no income',
      () async {
    final dio = Dio()
      ..interceptors.add(InterceptorsWrapper(onRequest: (request, handler) {
        handler.resolve(Response(requestOptions: request, data: {
          'periodo': {'desde': '2026-03-01', 'hasta': '2026-03-31'},
          'resumen': {'total': '0.00'},
          'datos': <Map<String, String>>[],
          'comparacion': {
            'periodo_anterior': {
              'desde': '2026-02-01',
              'hasta': '2026-02-28',
            },
            'total_anterior': '0.00',
            'variacion_porcentual': null,
            'datos': <Map<String, String>>[],
          },
          'por_servicio': <Map<String, String>>[],
        }));
      }));
    final report = await ReportesRepository(
      demoMode: false,
      api: FinanzasApi(dio),
    ).load(
      ReportType.ingresos,
      ReportFiltersModel(
        from: DateTime(2026, 3),
        to: DateTime(2026, 3, 31),
        granularity: 'Mensual',
        compare: true,
      ),
    );
    expect(report.points, isEmpty);
    expect(report.comparisonPoints, isEmpty);
    expect(report.comparisonTotal, Decimal.zero);
    expect(report.variation, isNull);
  });
}
