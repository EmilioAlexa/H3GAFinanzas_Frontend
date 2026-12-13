import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:excel_plus/excel_plus.dart';
import 'package:file_picker/file_picker.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:h3ga_finanzas/app/theme/app_theme.dart';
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
  setUpAll(() async {
    await initializeDateFormatting('es_MX');
    FilePicker.platform = _ExportPicker((_) {});
  });

  test('initial range uses Cancun civil date across UTC day/month/year limits',
      () {
    final controller = ReportesController(
        demoMode: false, now: DateTime.utc(2027, 1, 1, 3, 30));
    addTearDown(controller.dispose);
    expect(controller.state.from, DateTime(2026, 12, 1));
    expect(controller.state.to, DateTime(2026, 12, 31));
    final demo = ReportesController(demoMode: true);
    addTearDown(demo.dispose);
    expect(demo.state.from, DateTime(2025, 4, 4));
    expect(demo.state.to, DateTime(2025, 5, 23));
  });

  testWidgets(
      'global dates remain drafts until Apply and reject inverted range',
      (tester) async {
    final api = _ReportsApi();
    final container = await _mount(tester, api, type: null);
    final controller = container.read(reportesControllerProvider.notifier);
    controller.setFrom(DateTime(2026, 12, 31));
    controller.setTo(DateTime(2026, 1, 1));
    await tester.pumpAndSettle();
    expect(api.requests, hasLength(3));
    expect(find.text('Período consultado · 04/04/2025 – 23/05/2025'),
        findsOneWidget);
    await _apply(tester);
    expect(find.text('La fecha Desde debe ser anterior o igual a Hasta.'),
        findsOneWidget);
    expect(api.requests, hasLength(3));
    expect(container.read(appliedReportFiltersProvider).from,
        DateTime(2025, 4, 4));

    for (final range in [
      (DateTime(2026, 1, 15), DateTime(2026, 1, 15)),
      (DateTime(2026, 2, 1), DateTime(2026, 2, 28)),
      (DateTime(2026, 1, 1), DateTime(2026, 12, 31)),
    ]) {
      final before = api.requests.length;
      controller.setFrom(range.$1);
      controller.setTo(range.$2);
      await tester.pumpAndSettle();
      expect(api.requests, hasLength(before));
      await _apply(tester);
      expect(api.requests, hasLength(before + 3));
      expect(
          api.requests.skip(before).every((r) =>
              r.queryParameters['fecha_desde'] ==
                  range.$1.toIso8601String().substring(0, 10) &&
              r.queryParameters['fecha_hasta'] ==
                  range.$2.toIso8601String().substring(0, 10)),
          isTrue);
      await _apply(tester);
      expect(api.requests, hasLength(before + 3));
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('all five categories and return share applied dates and cache',
      (tester) async {
    final api = _ReportsApi();
    final container = await _mount(tester, api, navigation: true);
    final controller = container.read(reportesControllerProvider.notifier);
    controller.setFrom(DateTime(2026, 1, 1));
    controller.setTo(DateTime(2026, 12, 31));
    await tester.pumpAndSettle();
    await _apply(tester);
    expect(api.requests, hasLength(6));
    for (final type in ReportType.values) {
      final link = find.text(type.title).last;
      await tester.ensureVisible(link);
      await tester.tap(link);
      await tester.pumpAndSettle();
      expect(find.text('Período consultado · 01/01/2026 – 31/12/2026'),
          findsOneWidget);
      expect(container.read(appliedReportFiltersProvider).from,
          DateTime(2026, 1, 1));
      await tester.ensureVisible(find.text('Reportes'));
      await tester.tap(find.text('Reportes'));
      await tester.pumpAndSettle();
    }
    expect(api.requests,
        hasLength(8)); // Three overview + three new range + two uncached.
    expect(
        api.requests.skip(3).every((r) =>
            r.queryParameters['fecha_desde'] == '2026-01-01' &&
            r.queryParameters['fecha_hasta'] == '2026-12-31'),
        isTrue);
    final methodLink = find.text(ReportType.pagosMetodo.title).last;
    await tester.ensureVisible(methodLink);
    await tester.tap(methodLink);
    await tester.pumpAndSettle();
    controller.setPaymentMethod('Efectivo');
    controller.setService('APD');
    await tester.pumpAndSettle();
    await _apply(tester);
    expect(api.requests.last.queryParameters,
        containsPair('metodo_pago', 'Efectivo'));
    expect(api.requests.last.queryParameters, containsPair('servicio', 'APD'));
    expect(api.requests.last.queryParameters,
        containsPair('fecha_hasta', '2026-12-31'));
    expect(tester.takeException(), isNull);
  });

  testWidgets('late response cannot replace the latest applied range',
      (tester) async {
    final api = _ReportsApi();
    final container = await _mount(tester, api);
    final controller = container.read(reportesControllerProvider.notifier);
    api.hold = true;
    controller.setFrom(DateTime(2026, 1, 1));
    controller.setTo(DateTime(2026, 1, 31));
    api.incomeTotal = '22.00';
    await _applyWithoutSettling(tester, container);
    expect(api.responses, hasLength(1));
    controller.setFrom(DateTime(2026, 2, 1));
    controller.setTo(DateTime(2026, 2, 28));
    api.incomeTotal = '33.00';
    await _applyWithoutSettling(tester, container);
    expect(api.responses, hasLength(2));
    api.responses.last();
    await tester.pumpAndSettle();
    expect(
        container
            .read(reportDataProvider(ReportType.ingresos))
            .requireValue
            .total
            .toString(),
        '33');
    api.responses.first();
    await tester.pumpAndSettle();
    expect(
        container
            .read(reportDataProvider(ReportType.ingresos))
            .requireValue
            .total
            .toString(),
        '33');
    expect(find.text('Período consultado · 01/02/2026 – 28/02/2026'),
        findsOneWidget);
  });

  for (final platform in [TargetPlatform.windows, TargetPlatform.android]) {
    for (final width in [390.0, 768.0, 1024.0, 1366.0, 1920.0]) {
      testWidgets('global date pickers fit $width on $platform',
          (tester) async {
        debugDefaultTargetPlatformOverride = platform;
        try {
          await _mount(tester, _ReportsApi(), type: null, width: width);
          expect(find.text('Desde: 04/04/2025'), findsOneWidget);
          expect(find.text('Hasta: 23/05/2025'), findsOneWidget);
          await tester.tap(find.text('Desde: 04/04/2025'));
          await tester.pumpAndSettle();
          expect(find.byType(DatePickerDialog), findsOneWidget);
          await tester.tap(
              find.textContaining(RegExp(r'^cancel', caseSensitive: false)));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
      });
    }
  }

  for (final format in ['PDF', 'Excel']) {
    testWidgets(
        '$format exports applied range and complete loaded model despite new drafts',
        (tester) async {
      Uint8List? exported;
      final originalPicker = FilePicker.platform;
      FilePicker.platform = _ExportPicker((bytes) => exported = bytes);
      addTearDown(() => FilePicker.platform = originalPicker);
      const channel = MethodChannel('net.nfet.printing');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'sharePdf') {
          exported = (call.arguments as Map)['doc'] as Uint8List;
          return 1;
        }
        return null;
      });
      addTearDown(() => TestDefaultBinaryMessengerBinding
          .instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null));
      final api = _ReportsApi();
      final container = await _mount(tester, api, type: ReportType.pagosMetodo);
      final controller = container.read(reportesControllerProvider.notifier);
      controller.setFrom(DateTime(2026, 1, 1));
      controller.setTo(DateTime(2026, 12, 31));
      controller.setPaymentMethod('Efectivo');
      await tester.pumpAndSettle();
      await _apply(tester);
      final requests = api.requests.length;
      controller.setFrom(DateTime(2024, 1, 1));
      controller.setTo(DateTime(2024, 12, 31));
      await tester.pumpAndSettle();
      final button = find.text('Exportar reporte');
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();
      if (format == 'Excel') {
        await tester.tap(find.text('PDF').last);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Excel').last);
        await tester.pumpAndSettle();
      }
      await tester.tap(find.text('Exportar archivo'));
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        for (var i = 0; i < 30 && exported == null; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
      });
      await tester.pumpAndSettle();
      expect(exported, isNotNull);
      if (format == 'Excel') {
        final rows = Excel.decodeBytes(exported!).tables['Reporte']!.rows;
        expect(
            rows[1][0]!.value.toString(), contains('01/01/2026 – 31/12/2026'));
        expect(rows[1][0]!.value.toString(), contains('Efectivo'));
        expect(rows[1][0]!.value.toString(), isNot(contains('2024')));
        expect(rows[2][0]!.value.toString(), 'Total: 125');
        expect(rows.last[1]!.value.toString(), 'Efectivo');
      } else {
        final content = StringBuffer();
        for (final match in RegExp(r'stream\r?\n([\s\S]*?)\r?\n?endstream')
            .allMatches(latin1.decode(exported!))) {
          try {
            content.write(latin1.decode(zlib.decode(latin1.encode(match[1]!))));
          } on FormatException {
            content.write(match[1]);
          }
        }
        expect(content.toString(), contains('01/01/2026'));
        expect(content.toString(), contains('31/12/2026'));
        expect(content.toString(), contains('Efectivo'));
        expect(content.toString(), isNot(contains('2024')));
        final words = RegExp(r'\[\(([^()]*)\)\]TJ')
            .allMatches(content.toString())
            .map((m) => m[1]!)
            .join(' ');
        expect(words, contains('Total: 125'));
        expect(content.toString(), contains('Efectivo'));
      }
      expect(api.requests, hasLength(requests));
      expect(tester.takeException(), isNull);
    });
  }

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
    {ReportType? type = ReportType.ingresos,
    bool navigation = false,
    double width = 430}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, 950);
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

  final router = navigation
      ? GoRouter(initialLocation: '/reportes', routes: [
          GoRoute(
              path: '/reportes',
              builder: (_, __) => const Scaffold(body: ReportesPage())),
          GoRoute(
              path: '/reportes/:tipo',
              builder: (_, state) => Scaffold(
                  body: ReportesPage(
                      reportType:
                          ReportType.fromKey(state.pathParameters['tipo'])))),
        ])
      : null;
  if (router != null) addTearDown(router.dispose);
  await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: router == null
          ? MaterialApp(
              theme: AppTheme.light,
              home: Scaffold(body: ReportesPage(reportType: type)))
          : MaterialApp.router(theme: AppTheme.light, routerConfig: router)));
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
          final body = _response(request);
          void respond() =>
              handler.resolve(Response(requestOptions: request, data: body));
          if (hold) {
            responses.add(respond);
          } else {
            respond();
          }
        }
      }));
    client = FinanzasApi(dio);
  }

  late final FinanzasApi client;
  final requests = <RequestOptions>[];
  int? error;
  bool empty = false;
  bool hold = false;
  String? incomeTotal;
  final responses = <void Function()>[];
  String? previous = '150.00';

  Map<String, Object?> _response(RequestOptions request) {
    final apd = request.queryParameters['servicio'] == 'APD';
    return switch (request.path.split('/').last) {
      'ingresos' => {
          'resumen': {
            'total': incomeTotal ??
                (empty
                    ? '0.00'
                    : apd
                        ? '100.05'
                        : '125.00')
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
            {
              'metodo_pago':
                  request.queryParameters['metodo_pago'] ?? 'Transferencia',
              'monto': '125.00'
            }
          ]
        },
    };
  }
}

Future<void> _applyWithoutSettling(
    WidgetTester tester, ProviderContainer container) async {
  expect(container.read(reportesControllerProvider.notifier).apply(), isTrue);
  container.read(appliedReportFiltersProvider.notifier).state =
      container.read(reportesControllerProvider);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 1));
}

class _ExportPicker extends FilePicker {
  _ExportPicker(this.saved);
  final void Function(Uint8List) saved;
  @override
  Future<String?> saveFile({
    String? dialogTitle,
    String? fileName,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Uint8List? bytes,
    bool lockParentWindow = false,
  }) async {
    saved(bytes!);
    return null;
  }
}
