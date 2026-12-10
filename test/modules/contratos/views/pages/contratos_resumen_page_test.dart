import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:h3ga_finanzas/app/config/env.dart';
import 'package:h3ga_finanzas/app/theme/app_theme.dart';
import 'package:h3ga_finanzas/core/network/api_client.dart';
import 'package:h3ga_finanzas/core/storage/token_storage.dart';
import 'package:h3ga_finanzas/core/widgets/app_badge.dart';
import 'package:h3ga_finanzas/core/widgets/app_metric_card.dart';
import 'package:h3ga_finanzas/modules/auth/auth.dart';
import 'package:h3ga_finanzas/modules/contratos/contratos.dart';

void main() {
  for (final role in UserRole.values) {
    testWidgets('$role metrics use every authorized page with no extra queries',
        (tester) async {
      final api = _Api();
      final rows = role == UserRole.asesor
          ? [_row('a')]
          : [_row('a'), _row('b', days: 45)];
      api.pages = [
        [rows.first, _row('draft', state: 'Borrador')],
        [
          ...rows.skip(1),
          _row('finished', state: 'Finalizado'),
          _row('cancelled', state: 'Cancelado'),
          _row('approval', state: 'Pendiente de aprobación'),
        ],
      ];
      await _mount(tester, api: api, role: role);
      expect(_metric(tester, 'Contratos activos').value, '${rows.length}');
      expect(_metric(tester, 'Por finalizar').value, '1');
      expect(_metric(tester, 'Saldo por cobrar programado').value, r'$125.25');
      expect(
          _metric(tester, 'Contratos activos').detail, 'Total de la cartera');
      expect(_metric(tester, 'Por finalizar').detail, 'Próximos 30 días');
      expect(_metric(tester, 'Saldo por cobrar programado').detail,
          'De obligaciones programadas');
      final badges =
          tester.widgetList<AppBadge>(find.byType(AppBadge)).toList();
      expect(badges.where((b) => b.label == 'Activo'), hasLength(rows.length));
      expect(
          badges
              .where((b) => b.label == 'Activo')
              .every((b) => b.tone == AppBadgeTone.success),
          isTrue);
      for (final entry in {
        'Borrador': AppBadgeTone.neutral,
        'Finalizado': AppBadgeTone.info,
        'Cancelado': AppBadgeTone.danger,
      }.entries) {
        expect(
            badges.singleWhere((b) => b.label == entry.key).tone, entry.value);
      }
      if (rows.length > 1) {
        expect(find.text('FOLIO-approval'), findsNothing);
        await _turnPage(tester, 'Página siguiente');
      }
      expect(find.text('FOLIO-approval'), findsOneWidget);
      expect(
          tester
              .widgetList<AppBadge>(find.byType(AppBadge))
              .singleWhere((b) => b.label == 'Pendiente de aprobación')
              .tone,
          AppBadgeTone.neutral);
      expect(find.text('M40202500001'), findsNothing);
      expect(api.requests.map((r) => r.queryParameters['page']), [1, 2]);
      expect(
          api.requests.every((r) =>
              r.path == '/finanzas/contratos' &&
              r.method == 'GET' &&
              r.queryParameters['limit'] == 100),
          isTrue);

      // Searching and filtering affect the table, not the portfolio summary.
      await tester.enterText(
          find.byKey(const Key('contratos-search')), 'draft');
      await tester.pumpAndSettle();
      expect(find.text('FOLIO-draft'), findsOneWidget);
      expect(find.text('FOLIO-a'), findsNothing);
      expect(_metric(tester, 'Contratos activos').value, '${rows.length}');
      await tester.enterText(find.byKey(const Key('contratos-search')), '');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Filtros'));
      await tester.pumpAndSettle();
      final stateFilter = tester.widget<DropdownButtonFormField<String>>(
          find.byWidgetPredicate((w) =>
              w is DropdownButtonFormField<String> &&
              w.decoration.hintText == 'Estado'));
      final stateButton = tester.widget<DropdownButton<String>>(find.descendant(
          of: find.byWidget(stateFilter),
          matching: find.byType(DropdownButton<String>)));
      expect(stateButton.items!.map((item) => item.value),
          ['Todos los estados', 'Activo', 'Finalizado', 'Cancelado']);
      stateFilter.onChanged!('Finalizado');
      await tester.pumpAndSettle();
      expect(find.text('FOLIO-finished'), findsOneWidget);
      expect(find.text('FOLIO-a'), findsNothing);
      expect(_metric(tester, 'Contratos activos').value, '${rows.length}');
      expect(api.requests, hasLength(2));
      expect(api.summaryRequests, hasLength(1));
      expect(tester.takeException(), isNull);
    }, skip: AppEnv.demoMode);
  }

  for (final role in UserRole.values) {
    testWidgets(
        '$role paginates and combines local filters without new requests',
        (tester) async {
      final api = _Api()..pages = [_portfolio()];
      await _mount(tester, api: api, role: role);
      _expectPage(tester, 'Mostrando 1–5 de 13 contratos', '1 de 3',
          previous: false, next: true);
      expect(find.text('FOLIO-0'), findsOneWidget);
      expect(find.text('FOLIO-4'), findsOneWidget);
      expect(find.text('FOLIO-5'), findsNothing);
      await _turnPage(tester, 'Página siguiente');
      _expectPage(tester, 'Mostrando 6–10 de 13 contratos', '2 de 3',
          previous: true, next: true);
      expect(find.text('FOLIO-0'), findsNothing);
      expect(find.text('FOLIO-5'), findsOneWidget);
      expect(find.text('FOLIO-9'), findsOneWidget);
      await _turnPage(tester, 'Página siguiente');
      _expectPage(tester, 'Mostrando 11–13 de 13 contratos', '3 de 3',
          previous: true, next: false);
      expect(find.text('FOLIO-11'), findsOneWidget);
      expect(find.text('FOLIO-12'), findsOneWidget);
      expect(find.text('Borrador'), findsOneWidget);
      expect(find.text('Pendiente de aprobación'), findsOneWidget);
      await _turnPage(tester, 'Página anterior');
      expect(find.text('2 de 3'), findsOneWidget);
      // Opening the existing panel does not reset normal page navigation.
      await tester.ensureVisible(find.text('Filtros'));
      await tester.tap(find.text('Filtros'));
      await tester.pumpAndSettle();
      expect(find.text('2 de 3'), findsOneWidget);
      await _chooseFilter(tester, 'Estado', 'Activo');
      _expectPage(tester, 'Mostrando 1–5 de 9 contratos', '1 de 2',
          previous: false, next: true);
      await _turnPage(tester, 'Página siguiente');
      await _chooseFilter(tester, 'Servicio', 'Modalidad 40');
      _expectPage(tester, 'Mostrando 1–5 de 5 contratos', '1 de 1',
          previous: false, next: false);
      await tester.enterText(
          find.byKey(const Key('contratos-search')), 'folio-8');
      await tester.pumpAndSettle();
      expect(find.text('Mostrando 1–1 de 1 contratos'), findsOneWidget);
      expect(find.text('FOLIO-8'), findsOneWidget);
      await tester.enterText(
          find.byKey(const Key('contratos-search')), 'Cliente');
      await tester.pumpAndSettle();
      expect(find.text('Mostrando 1–5 de 5 contratos'), findsOneWidget);
      await _chooseFilter(tester, 'Servicio', 'Todos los servicios');
      for (final (status, id) in [('Finalizado', '9'), ('Cancelado', '10')]) {
        await _chooseFilter(tester, 'Estado', status);
        expect(find.text('Mostrando 1–1 de 1 contratos'), findsOneWidget);
        expect(find.text('FOLIO-$id'), findsOneWidget);
      }
      await _chooseFilter(tester, 'Estado', 'Todos los estados');
      await tester.enterText(find.byKey(const Key('contratos-search')), '');
      await tester.pumpAndSettle();
      expect(find.text('Mostrando 1–5 de 13 contratos'), findsOneWidget);
      await tester.enterText(
          find.byKey(const Key('contratos-search')), 'missing');
      await tester.pumpAndSettle();
      _expectPage(tester, 'Mostrando 0–0 de 0 contratos', '1 de 1',
          previous: false, next: false);
      expect(find.text('Sin contratos para mostrar'), findsOneWidget);
      expect(_metric(tester, 'Contratos activos').value, '9');
      expect(_metric(tester, 'Saldo por cobrar programado').value, r'$125.25');
      expect(api.requests, hasLength(1));
      expect(api.summaryRequests, hasLength(1));
      expect(tester.takeException(), isNull);
    }, skip: AppEnv.demoMode);
  }

  testWidgets('clamps an advanced page after the authorized collection shrinks',
      (tester) async {
    final api = _Api()..pages = [_portfolio()];
    await _mount(tester, api: api);
    await _turnPage(tester, 'Página siguiente');
    await _turnPage(tester, 'Página siguiente');
    api.pages = [
      [_row('remaining')]
    ];
    final container =
        ProviderScope.containerOf(tester.element(find.byType(ContratosPage)));
    final reload = container
        .read(contratosControllerProvider(UserRole.administrador).notifier)
        .load();
    await tester.pumpAndSettle();
    await reload;
    await tester.pumpAndSettle();
    _expectPage(tester, 'Mostrando 1–1 de 1 contratos', '1 de 1',
        previous: false, next: false);
    expect(find.text('FOLIO-remaining'), findsOneWidget);
    expect(tester.takeException(), isNull);
  }, skip: AppEnv.demoMode);

  testWidgets(
      'incomplete dates and values retain neutral cards and original subtitles',
      (tester) async {
    final api = _Api()
      ..pages = [
        [_row('a'), _row('b', days: null)]
      ];
    await _mount(tester, api: api);
    expect(_metric(tester, 'Contratos activos').value, '2');
    expect(_metric(tester, 'Por finalizar').value, '—');
    expect(_metric(tester, 'Saldo por cobrar programado').value, '—');
    expect(find.text('Pendiente de integración'), findsNothing);
    expect(tester.takeException(), isNull);
  }, skip: AppEnv.demoMode);

  testWidgets(
      'summary read failure preserves the list and active count with neutral indicators',
      (tester) async {
    final api = _Api()
      ..pages = [
        [_row('a')]
      ]
      ..summaryError = true;
    await _mount(tester, api: api);
    expect(_metric(tester, 'Contratos activos').value, '1');
    expect(_metric(tester, 'Por finalizar').value, '—');
    expect(_metric(tester, 'Saldo por cobrar programado').value, '—');
    expect(find.text('FOLIO-a'), findsOneWidget);
    expect(api.summaryRequests, hasLength(1));
    expect(tester.takeException(), isNull);
  }, skip: AppEnv.demoMode);

  testWidgets('empty real response has no fixtures and exact zero values',
      (tester) async {
    final api = _Api()..pages = [[]];
    await _mount(tester, api: api);
    expect(_metric(tester, 'Contratos activos').value, '0');
    expect(_metric(tester, 'Por finalizar').value, '0');
    expect(_metric(tester, 'Saldo por cobrar programado').value, r'$0.00');
    expect(find.text('Sin contratos para mostrar'), findsOneWidget);
    _expectPage(tester, 'Mostrando 0–0 de 0 contratos', '1 de 1',
        previous: false, next: false);
    expect(find.text('M40202500001'), findsNothing);
    expect(api.requests, hasLength(1));
    expect(tester.takeException(), isNull);
  }, skip: AppEnv.demoMode);

  for (final (label, action, expected) in [
    ('detail', 'Abrir contrato FOLIO-a', 'Detalle a'),
    ('create', 'Crear contrato', 'Alta de contrato'),
  ]) {
    testWidgets('$label navigation preserves its original route',
        (tester) async {
      final api = _Api()
        ..pages = [
          [_row('a')]
        ];
      await _mount(tester, api: api);
      final button =
          label == 'detail' ? find.byTooltip(action) : find.text(action);
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(find.text(expected), findsOneWidget);
      expect(api.requests, hasLength(1));
      expect(tester.takeException(), isNull);
    }, skip: AppEnv.demoMode);
  }

  for (final platform in [TargetPlatform.windows, TargetPlatform.android]) {
    for (final width in [390.0, 768.0, 1366.0, 1440.0, 1920.0]) {
      testWidgets('metric layout at $width on $platform', (tester) async {
        debugDefaultTargetPlatformOverride = platform;
        try {
          final api = _Api()..pages = [_portfolio()];
          await _mount(tester, api: api, width: width);
          expect(find.byType(AppMetricCard), findsNWidgets(3));
          expect(_metric(tester, 'Contratos activos').icon,
              Icons.description_outlined);
          expect(_metric(tester, 'Por finalizar').tone, AppMetricTone.warning);
          expect(_metric(tester, 'Saldo por cobrar programado').icon,
              Icons.bar_chart_outlined);
          final cards = find.byType(AppMetricCard);
          expect(tester.getSize(cards.at(0)).width,
              tester.getSize(cards.at(1)).width);
          expect(tester.getSize(cards.at(1)).width,
              tester.getSize(cards.at(2)).width);
          expect(api.requests, hasLength(1));
          await _turnPage(tester, 'Página siguiente');
          expect(find.text('Mostrando 6–10 de 13 contratos'), findsOneWidget);
          expect(tester.takeException(), isNull);
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
      }, skip: AppEnv.demoMode);
    }
  }

  testWidgets('demo preserves original metrics, secondary texts and badges',
      (tester) async {
    await _mount(tester, demo: true);
    expect(_metric(tester, 'Contratos activos').value, '248');
    expect(_metric(tester, 'Por finalizar').value, '17');
    expect(_metric(tester, 'Saldo por cobrar programado').value, '—');
    expect(_metric(tester, 'Por finalizar').detail, 'Próximos 30 días');
    expect(find.text('M40202500001'), findsOneWidget);
    final badges = tester.widgetList<AppBadge>(find.byType(AppBadge));
    expect(
        badges.any(
            (b) => b.label == 'En proceso' && b.tone == AppBadgeTone.warning),
        isTrue);
    expect(
        badges
            .any((b) => b.label == 'Pausado' && b.tone == AppBadgeTone.danger),
        isTrue);
    expect(tester.takeException(), isNull);
  }, skip: !AppEnv.demoMode);
}

Future<void> _chooseFilter(
    WidgetTester tester, String label, String value) async {
  final field = find.byWidgetPredicate((w) =>
      w is DropdownButtonFormField<String> && w.decoration.hintText == label);
  await tester.ensureVisible(field);
  await tester.tap(field);
  await tester.pumpAndSettle();
  await tester.tap(find.text(value).last);
  await tester.pumpAndSettle();
}

Future<void> _turnPage(WidgetTester tester, String tooltip) async {
  final button = find.byTooltip(tooltip);
  await tester.ensureVisible(button);
  await tester.tap(button);
  await tester.pumpAndSettle();
}

void _expectPage(WidgetTester tester, String range, String page,
    {required bool previous, required bool next}) {
  expect(find.text(range), findsOneWidget);
  expect(find.text(page), findsOneWidget);
  expect(
      tester
              .widget<IconButton>(find.byWidgetPredicate(
                  (w) => w is IconButton && w.tooltip == 'Página anterior'))
              .onPressed !=
          null,
      previous);
  expect(
      tester
              .widget<IconButton>(find.byWidgetPredicate(
                  (w) => w is IconButton && w.tooltip == 'Página siguiente'))
              .onPressed !=
          null,
      next);
}

List<Map<String, dynamic>> _portfolio() => List.generate(13, (index) {
      final row = _row('$index',
          state: index < 9
              ? 'Activo'
              : [
                  'Finalizado',
                  'Cancelado',
                  'Borrador',
                  'Pendiente de aprobación'
                ][index - 9]);
      if (index.isOdd) {
        row['servicios'] = {'nombre': 'Modalidad 10', 'codigo_folio': 'M10'};
      }
      return row;
    });

AppMetricCard _metric(WidgetTester tester, String label) => tester
    .widgetList<AppMetricCard>(find.byType(AppMetricCard))
    .singleWhere((w) => w.label == label);

Future<void> _mount(WidgetTester tester,
    {_Api? api,
    bool demo = false,
    UserRole role = UserRole.administrador,
    double width = 1366}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, 1200);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  final router = GoRouter(initialLocation: '/contratos', routes: [
    GoRoute(
        path: '/contratos',
        builder: (_, __) => const Scaffold(body: ContratosPage())),
    GoRoute(
        path: '/contratos/nuevo',
        builder: (_, __) => const Scaffold(body: Text('Alta de contrato'))),
    GoRoute(
        path: '/contratos/:id',
        builder: (_, state) =>
            Scaffold(body: Text('Detalle ${state.pathParameters['id']}'))),
  ]);
  addTearDown(router.dispose);
  await tester.pumpWidget(ProviderScope(overrides: [
    authControllerProvider.overrideWith((ref) => _Auth(role)),
    if (api != null) apiClientProvider.overrideWithValue(api.dio),
    contratosRepositoryProvider.overrideWith(
        (ref) => ContratosRepository(demoMode: demo, dio: api?.dio)),
  ], child: MaterialApp.router(theme: AppTheme.light, routerConfig: router)));
  await tester.pumpAndSettle();
}

class _Api {
  _Api() {
    dio.interceptors.add(InterceptorsWrapper(onRequest: (request, handler) {
      if (request.queryParameters['incluir_resumen'] == true) {
        summaryRequests.add(request);
        if (summaryError) {
          handler.reject(DioException(requestOptions: request));
          return;
        }
        final active = pages
            .expand((p) => p)
            .where((r) => (r['estados_contratos'] as Map)['nombre'] == 'Activo')
            .toList();
        final known = active
            .where((r) => (r['seguimiento_m40'] as Map)['fecha_fin'] != null)
            .length;
        handler.resolve(Response(requestOptions: request, data: {
          'data': <dynamic>[],
          'pagination': {'page': 1, 'totalPages': 1},
          'resumen': {
            'contratos_activos_evaluados': active.length,
            'por_finalizar': {
              'cantidad': active.isEmpty ? 0 : 1,
              'completo': known == active.length,
              'contratos_evaluables': known,
              'contratos_sin_fecha_verificable': active.length - known,
              'indefinidos_sin_termino': 0,
              'no_aplica': 0
            },
            'saldo_por_cobrar_programado': {
              'total_calculado': active.isEmpty ? '0.00' : '125.25',
              'moneda': 'MXN',
              'completo': known == active.length,
              'obligaciones_programadas': active.length,
              'obligaciones_evaluables': known,
              'obligaciones_con_saldo': known == 0 ? 0 : 1,
              'obligaciones_canceladas': 0,
              'obligaciones_no_evaluables': active.length - known,
              'contratos_sin_programacion': 0,
            },
            'valor_contratado': {
              'total_calculado': '9999.99',
              'moneda': 'MXN',
              'completo': true,
            },
          },
        }));
        return;
      }
      requests.add(request);
      final page = request.queryParameters['page'] as int;
      handler.resolve(Response(requestOptions: request, data: {
        'data': pages[page - 1],
        'pagination': {'page': page, 'totalPages': pages.length},
      }));
    }));
  }
  final dio = Dio();
  final requests = <RequestOptions>[];
  final summaryRequests = <RequestOptions>[];
  bool summaryError = false;
  List<List<Map<String, dynamic>>> pages = [];
}

Map<String, dynamic> _row(String id,
    {String state = 'Activo', int? days = 12}) {
  final cancun = DateTime.now().toUtc().subtract(const Duration(hours: 5));
  final end = DateTime.utc(cancun.year, cancun.month, cancun.day)
      .add(Duration(days: days ?? 0));
  return {
    'id': id,
    'cliente_id': 'client-$id',
    'servicio_id': 72,
    'asesor_id': 'advisor',
    'folio': 'FOLIO-$id',
    'fecha_contrato': '2025-01-01',
    'creado_en': '2026-01-01T15:00:00Z',
    'estado_contrato_id': 108,
    'estados_contratos': {'nombre': state},
    'clientes': {'nombre': 'Cliente $id'},
    'usuarios': {'nombre': 'Asesor real'},
    'servicios': {'nombre': 'Modalidad 40', 'codigo_folio': 'M40'},
    'seguimiento_m40': {
      'monto_mensual': '1500.25',
      if (days != null) 'fecha_fin': end.toIso8601String()
    },
  };
}

class _Auth extends AuthController {
  _Auth(UserRole role)
      : super(AuthRepository(Dio(), const TokenStorage(FlutterSecureStorage())),
            demoMode: true, demoRole: role) {
    state = AsyncData(AuthSessionModel(
        id: 'user',
        name: 'Usuario',
        email: 'usuario@example.test',
        role: role));
  }
}
