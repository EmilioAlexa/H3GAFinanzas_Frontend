import 'package:dio/dio.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:h3ga_finanzas/core/network/finanzas_api.dart';
import 'package:h3ga_finanzas/core/storage/token_storage.dart';
import 'package:h3ga_finanzas/modules/auth/auth.dart';
import 'package:h3ga_finanzas/modules/reportes/controllers/reportes_controller.dart';
import 'package:h3ga_finanzas/modules/reportes/models/report_filters_model.dart';
import 'package:h3ga_finanzas/modules/reportes/models/report_type_model.dart';
import 'package:h3ga_finanzas/modules/reportes/repositories/reportes_repository.dart';
import 'package:h3ga_finanzas/modules/reportes/views/pages/reportes_page.dart';
import 'package:h3ga_finanzas/modules/reportes/views/widgets/report_charts.dart';
import 'package:intl/date_symbol_data_local.dart';

void main() {
  setUpAll(() => initializeDateFormatting('es_MX'));

  testWidgets('server buckets, comparison and request deduplication',
      (tester) async {
    final api = _ReportsApi();
    final container = await _mount(tester, api);
    expect(api.requests, hasLength(1));
    var chart = _lineChart(tester);
    expect(
        chart.lineBarsData.single.spots.map((spot) => spot.y), [100.05, 24.95]);
    expect(_tooltip(chart), '04/04/2025 – 10/04/2025\n\$100.05 MXN');

    final controller = container.read(reportesControllerProvider.notifier);
    controller.setGranularity('Mensual');
    controller.setCompare(true);
    await tester.pumpAndSettle();
    expect(api.requests, hasLength(1));
    await _apply(tester);
    expect(api.requests, hasLength(2));
    expect(api.requests.last.queryParameters, {
      'fecha_desde': '2025-04-04',
      'fecha_hasta': '2025-05-23',
      'granularidad': 'mensual',
      'comparar': true,
    });
    chart = _lineChart(tester);
    expect(_tooltip(chart), 'Periodo actual\nabril 2025\n\$125.00 MXN');
    expect(chart.lineBarsData.single.spots, hasLength(1));
    expect(find.text('-16.7%'), findsWidgets);
    expect(find.text(r'$150.00 MXN'), findsOneWidget);
    await _apply(tester);
    expect(api.requests, hasLength(2));

    api.previous = null;
    controller.setGranularity('Anual');
    await tester.pumpAndSettle();
    await _apply(tester);
    expect(api.requests, hasLength(3));
    expect(api.requests.last.queryParameters['granularidad'], 'anual');
    chart = _lineChart(tester);
    expect(_tooltip(chart), 'Periodo actual\n2025\n\$125.00 MXN');
    expect(chart.lineBarsData.single.spots, hasLength(1));
    expect(find.text('Sin datos suficientes para comparar'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'service and destination bars use exact received values and details',
      (tester) async {
    final api = _ReportsApi();
    final container = await _mount(tester, api, type: null);
    expect(api.requests.map((r) => r.path).toSet(), {
      '/finanzas/reportes/ingresos',
      '/finanzas/reportes/imss',
      '/finanzas/reportes/comisiones-destino'
    });
    expect(api.requests, hasLength(3));
    final distributions = find.byType(ReportDistributionChart);
    expect(distributions, findsNWidgets(2));
    final service =
        find.descendant(of: distributions.first, matching: find.text('APD'));
    await tester.ensureVisible(service);
    await tester.tap(service);
    await tester.pumpAndSettle();
    expect(
        find.text(
            'APD\n\$100.05 MXN\n80.04% del total\n04/04/2025 – 23/05/2025'),
        findsNothing);
    expect(
        find.descendant(
            of: distributions.first, matching: find.text(r'$100.05 MXN')),
        findsOneWidget);
    expect(
        find.descendant(of: distributions.first, matching: find.text('80.04%')),
        findsOneWidget);
    expect(
        find.text('El desglose recibido no coincide con el total del periodo.'),
        findsNothing);
    final donut = find.descendant(
        of: distributions.first, matching: find.byType(PieChart));
    expect(
        tester
            .widget<PieChart>(donut)
            .data
            .sections
            .map((section) => section.value),
        [100.05, 24.95]);
    expect(
        find.descendant(
            of: distributions.first, matching: find.text(r'$125.00')),
        findsOneWidget);
    expect(find.text('Distribución de recursos por destino'), findsOneWidget);
    final destination =
        find.descendant(of: distributions.last, matching: find.text('Empresa'));
    await tester.ensureVisible(destination);
    await tester.tap(destination);
    await tester.pumpAndSettle();
    expect(
        find.text(
            'Empresa\n\$15.00 MXN\n100% del total\n04/04/2025 – 23/05/2025'),
        findsOneWidget);
    expect(api.requests, hasLength(3));

    container.read(reportesControllerProvider.notifier).setService('APD');
    await tester.pumpAndSettle();
    expect(api.requests, hasLength(3));
    await _apply(tester);
    expect(api.requests, hasLength(6));
    expect(
        api.requests
            .skip(3)
            .every((r) => r.queryParameters['servicio'] == 'APD'),
        isTrue);
    expect(
        find.descendant(
            of: distributions.first, matching: find.byType(PieChart)),
        findsOneWidget);
  });

  testWidgets('empty income is shown as empty, not filled with demo points',
      (tester) async {
    await _mount(tester, _ReportsApi()..empty = true);
    expect(
        find.text('Sin ingresos disponibles para el periodo.'), findsOneWidget);
    expect(find.byType(LineChart), findsNothing);
  });

  for (final status in [403, 429, 500]) {
    testWidgets('HTTP $status stays an error with no automatic retry',
        (tester) async {
      final api = _ReportsApi()..error = status;
      await _mount(tester, api);
      expect(find.text('No se pudieron cargar los reportes'), findsOneWidget);
      expect(find.byType(LineChart), findsNothing);
      await tester.pump(const Duration(seconds: 3));
      expect(api.requests, hasLength(1));
      api.error = null;
      await tester.tap(find.text('Reintentar'));
      await tester.pumpAndSettle();
      expect(api.requests, hasLength(2));
      expect(find.byType(LineChart), findsOneWidget);
    });
  }

  for (final type in [
    ReportType.imss,
    ReportType.comisionesTipoVenta,
    ReportType.pagosMetodo
  ]) {
    testWidgets('${type.key} keeps its server-backed table and existing layout',
        (tester) async {
      final api = _ReportsApi();
      await _mount(tester, api, type: type);
      expect(api.requests.single.path, '/finanzas/reportes/${type.key}');
      expect(
          find.text(switch (type) {
            ReportType.imss => 'M40-001',
            ReportType.comisionesTipoVenta => 'Marketing',
            _ => 'Transferencia',
          }),
          findsWidgets);
      expect(find.byType(LineChart), findsNothing);
      expect(find.byType(BarChart), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
}

LineChartData _lineChart(WidgetTester tester) =>
    tester.widget<LineChart>(find.byType(LineChart)).data;

String _tooltip(LineChartData chart) {
  final bar = chart.lineBarsData.single;
  return chart.lineTouchData.touchTooltipData
      .getTooltipItems([LineBarSpot(bar, 0, bar.spots.first)])
      .single!
      .text;
}

Future<void> _apply(WidgetTester tester) async {
  final button = find.text('Aplicar filtros');
  await tester.ensureVisible(button);
  await tester.tap(button);
  await tester.pumpAndSettle();
}

Future<ProviderContainer> _mount(WidgetTester tester, _ReportsApi api,
    {ReportType? type = ReportType.ingresos}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(430, 950);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final container = ProviderContainer(overrides: [
    authControllerProvider.overrideWith((ref) => AuthController(
        AuthRepository(Dio(), const TokenStorage(FlutterSecureStorage())),
        demoMode: true,
        demoRole: UserRole.administrador)),
    reportesRepositoryProvider.overrideWith(
        (ref) => ReportesRepository(demoMode: false, api: api.client)),
    reportesControllerProvider
        .overrideWith((ref) => ReportesController(demoMode: true)),
    appliedReportFiltersProvider.overrideWith((ref) => ReportFiltersModel(
        from: DateTime(2025, 4, 4), to: DateTime(2025, 5, 23))),
  ]);
  addTearDown(container.dispose);
  await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child:
          MaterialApp(home: Scaffold(body: ReportesPage(reportType: type)))));
  await tester.pumpAndSettle();
  return container;
}

class _ReportsApi {
  _ReportsApi() {
    final dio = Dio()
      ..interceptors.add(InterceptorsWrapper(onRequest: (request, handler) {
        requests.add(request);
        if (error case final status?) {
          handler.reject(DioException.badResponse(
              statusCode: status,
              requestOptions: request,
              response: Response(requestOptions: request, statusCode: status)));
        } else {
          handler.resolve(
              Response(requestOptions: request, data: _response(request)));
        }
      }));
    client = FinanzasApi(dio);
  }

  late final FinanzasApi client;
  final requests = <RequestOptions>[];
  int? error;
  bool empty = false;
  String? previous = '150.00';

  Map<String, Object?> _response(RequestOptions request) {
    final apd = request.queryParameters['servicio'] == 'APD';
    return switch (request.path.split('/').last) {
      'ingresos' => {
          'resumen': {
            'total': empty
                ? '0.00'
                : apd
                    ? '100.05'
                    : '125.00'
          },
          'datos': empty
              ? []
              : switch (request.queryParameters['granularidad']) {
                  'mensual' => [
                      {'periodo': '2025-04', 'monto': '125.00'}
                    ],
                  'anual' => [
                      {'periodo': '2025', 'monto': '125.00'}
                    ],
                  _ => [
                      {'periodo': '2025-04-04', 'monto': '100.05'},
                      if (!apd) {'periodo': '2025-04-11', 'monto': '24.95'},
                    ],
                },
          'comparacion': request.queryParameters['comparar'] == true &&
                  previous != null
              ? {'total_anterior': previous, 'variacion_porcentual': '-16.7'}
              : null,
          'por_servicio': empty
              ? []
              : [
                  {
                    'servicio': 'APD',
                    'monto': '100.05',
                    'porcentaje': apd ? '100' : '80.04'
                  },
                  if (!apd)
                    {
                      'servicio': 'Modalidad 40',
                      'monto': '24.95',
                      'porcentaje': '19.96'
                    },
                ],
        },
      'imss' => {
          'resumen': {'total': '20.00'},
          'datos': [
            {'contrato': 'M40-001', 'servicio': 'M40', 'monto': '20.00'}
          ]
        },
      'comisiones-destino' => {
          'resumen': {'total': '15.00', 'total_personas': '0'},
          'datos': [
            {
              'destino': 'Empresa',
              'beneficiario': 'Remanente',
              'monto_comision': '15.00'
            }
          ]
        },
      'comisiones-tipo-venta' => {
          'resumen': {'total': '15.00'},
          'datos': [
            {
              'tipo_venta': 'Marketing',
              'servicio': 'APD',
              'monto_comision': '15.00'
            }
          ]
        },
      _ => {
          'resumen': {'total': '125.00'},
          'datos': [
            {'metodo_pago': 'Transferencia', 'monto': '125.00'}
          ]
        },
    };
  }
}
