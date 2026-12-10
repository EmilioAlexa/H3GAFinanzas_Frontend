import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:h3ga_finanzas/app/config/env.dart';
import 'package:h3ga_finanzas/app/theme/app_theme.dart';
import 'package:h3ga_finanzas/core/storage/token_storage.dart';
import 'package:h3ga_finanzas/modules/auth/auth.dart';
import 'package:h3ga_finanzas/modules/contratos/repositories/contratos_repository.dart';
import 'package:h3ga_finanzas/modules/contratos/views/pages/contrato_detalle_page.dart';
import 'package:intl/date_symbol_data_local.dart';

void main() {
  setUpAll(() => initializeDateFormatting('es_MX'));
  test(
      'reuses paginated collections with an explicit contract filter and no mutations',
      () async {
    final api = _Api('APD')..paging = true;
    final repo = ContratosRepository(demoMode: false, dio: api.dio);
    final schedules = await repo.scheduledForContract('c');
    final payments = await repo.paymentsForContract('c');
    expect(schedules.length, 3);
    expect(payments.length, 3);
    expect(payments.last.pagoProgramadoId, isNull);
    expect(schedules.last.saldoPendienteConfirmado, isNull);
    expect(schedules.last.estado, 'Cancelado');
    expect(schedules[1].montoEsperado.toString(), '0');
    expect(
        api.requests.every((r) =>
            r.method == 'GET' && r.queryParameters['contrato_id'] == 'c'),
        true);
    expect(api.requests.length, 6);
  });
  test(
      'unknown operational state does not fall back to a historical stored state',
      () async {
    final dio = Dio();
    dio.interceptors.add(InterceptorsWrapper(
        onRequest: (r, h) => h.resolve(Response(requestOptions: r, data: {
              'data': [
                {
                  'id': 'unknown',
                  'contrato_id': 'c',
                  'numero_pago': 1,
                  'estado_operativo': null,
                  'estados_pago_programado': {'nombre': 'Cubierto'},
                  'monto_esperado': null,
                  'saldo_pendiente_confirmado': null,
                  'monto_abonado_validado': '0.00',
                  'pagos': <dynamic>[]
                }
              ],
              'pagination': {'totalPages': 1},
            }))));
    final rows = await ContratosRepository(demoMode: false, dio: dio)
        .scheduledForContract('c');
    expect(rows.single.estado, 'Sin estado operativo');
    expect(rows.single.saldoPendienteConfirmado, isNull);
  });
  for (final platform in [TargetPlatform.windows, TargetPlatform.android]) {
    for (final width in [390.0, 768.0, 1024.0, 1366.0, 1920.0]) {
      for (final code in ['APD', 'M10', 'M40', 'M40R']) {
        testWidgets('$code detail real obligations at $width $platform',
            (tester) async {
          debugDefaultTargetPlatformOverride = platform;
          try {
            final api = _Api(code);
            await _mount(tester, api, width: width);
            expect(find.text('Borrador'), findsWidgets);
            expect(find.text('Monto total pactado'), findsNothing);
            expect(find.text('Mensualidad 9'),
                findsNothing); // contractual count does not fabricate obligations
            expect(
                find.textContaining('Pendiente de integración'), findsNothing);
            expect(find.text('Cobros programados'),
                findsOneWidget); // mixed collection includes an extraordinary charge
            expect(find.text('Monto mensual'),
                {'M10', 'M40'}.contains(code) ? findsOneWidget : findsNothing);
            expect(find.text('Plazo'),
                {'M10', 'M40'}.contains(code) ? findsOneWidget : findsNothing);
            final history = find.text('Historial de cambios');
            await tester.ensureVisible(history);
            expect(tester.takeException(), isNull);
            expect(
                api.requests
                    .where((r) => r.path == '/finanzas/pagos-programados')
                    .length,
                1);
            expect(
                api.requests.where((r) => r.path == '/finanzas/pagos').length,
                1);
            expect(api.requests.where((r) => r.path.endsWith('/historial')),
                isEmpty);
            expect(api.requests.every((r) => r.method == 'GET'), true);
            expect(find.text('Registrar penalización'), findsNothing);
            expect(find.text('Penalizaciones'), findsNothing);
          } finally {
            debugDefaultTargetPlatformOverride = null;
          }
        }, skip: AppEnv.demoMode);
      }
    }
  }
  for (final role in UserRole.values.where((r) => {
        UserRole.administrador,
        UserRole.administradorFinanciero,
        UserRole.asesor
      }.contains(r))) {
    testWidgets('$role sees related payments, unlinked history and real audit',
        (tester) async {
      final api = _Api('APD');
      await _mount(tester, api, role: role);
      expect(find.text('Registrar penalización'), findsNothing);
      await tester.ensureVisible(find.text('Pagos realizados'));
      await tester.tap(find.text('Pagos realizados'));
      await tester.pumpAndSettle();
      expect(find.text('Validado'), findsOneWidget);
      expect(find.text('Pendiente de revisión financiera'), findsOneWidget);
      expect(find.text('Rechazado'), findsOneWidget);
      expect(find.text('Sin programación vinculada'), findsOneWidget);
      expect(
          find.textContaining('Fecha de pago: No registrada'), findsOneWidget);
      await tester.tap(find.text('Cerrar'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Historial de cambios'));
      await tester.pumpAndSettle();
      expect(find.text('Actualización de seguimiento'), findsOneWidget);
      expect(find.text('Cambio de estado'), findsOneWidget);
      expect(find.text('Activo → Finalizado'), findsOneWidget);
      expect(find.textContaining('Cancún'), findsWidgets);
      expect(tester.takeException(), isNull);
      expect(api.requests.every((r) => r.method == 'GET'), true);
    }, skip: AppEnv.demoMode);
  }
  testWidgets(
      'monthly calendar displays only actual periods and missing balance',
      (tester) async {
    final api = _Api('M10')..monthly = true;
    await _mount(tester, api, width: 1366);
    expect(find.text('Calendario de mensualidades'), findsOneWidget);
    expect(find.text('Diciembre 2026'), findsOneWidget);
    expect(find.text('Sin período registrado'), findsOneWidget);
    expect(find.text('Pago n.º 1'), findsOneWidget);
    expect(find.text('Pago n.º 2'), findsOneWidget);
    expect(find.text('Pago n.º 3'), findsNothing);
    expect(find.text('Sin confirmar'), findsOneWidget);
    expect(find.text('Cubierto'), findsOneWidget);
    expect(tester.takeException(), isNull);
  }, skip: AppEnv.demoMode);

  testWidgets('related payment action opens its existing detail route',
      (tester) async {
    await _mount(tester, _Api('APD'));
    await tester.ensureVisible(find.text('Ver pagos'));
    await tester.tap(find.text('Ver pagos'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Ver pago').first);
    await tester.tap(find.text('Ver pago').first);
    await tester.pumpAndSettle();
    expect(find.text('Destino pago'), findsOneWidget);
    expect(tester.takeException(), isNull);
  }, skip: AppEnv.demoMode);
  testWidgets('scheduled navigation uses the existing unfiltered route',
      (tester) async {
    await _mount(tester, _Api('M10'));
    await tester.ensureVisible(find.text('Ver programaciones'));
    await tester.tap(find.text('Ver programaciones'));
    await tester.pumpAndSettle();
    expect(find.text('Destino programaciones'), findsOneWidget);
    expect(tester.takeException(), isNull);
  }, skip: AppEnv.demoMode);
  testWidgets('empty reads stay empty and do not fabricate values',
      (tester) async {
    final api = _Api('APD')..empty = true;
    await _mount(tester, api);
    expect(find.text('Sin cobros programados'), findsOneWidget);
    await tester.ensureVisible(find.text('Historial de cambios'));
    await tester.tap(find.text('Historial de cambios'));
    await tester.pumpAndSettle();
    expect(find.text('Sin cambios contractuales registrados'), findsOneWidget);
    await tester.tap(find.text('Cerrar'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pagos realizados'));
    await tester.pumpAndSettle();
    expect(find.text('Sin pagos registrados'), findsOneWidget);
    expect(tester.takeException(), isNull);
  }, skip: AppEnv.demoMode);
  testWidgets('errors are distinct from empty and retries do not write',
      (tester) async {
    final api = _Api('M10')..fail = true;
    await _mount(tester, api);
    expect(find.text('Sin cobros programados'), findsNothing);
    expect(find.text('Reintentar'), findsWidgets);
    api.fail = false;
    await tester.ensureVisible(find.text('Reintentar').first);
    await tester.tap(find.text('Reintentar').first);
    await tester.pumpAndSettle();
    expect(find.text('Cobros programados'), findsOneWidget);
    expect(api.requests.every((r) => r.method == 'GET'), true);
    expect(tester.takeException(), isNull);
  }, skip: AppEnv.demoMode);
}

Future<void> _mount(WidgetTester tester, _Api api,
    {double width = 1366, UserRole role = UserRole.administrador}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, 1000);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final router = GoRouter(initialLocation: '/contratos/c', routes: [
    GoRoute(
        path: '/contratos/c',
        builder: (_, __) =>
            const Scaffold(body: ContratoDetallePage(contratoId: 'c'))),
    GoRoute(
        path: '/pagos-programados/nuevo',
        builder: (_, __) =>
            const Scaffold(body: Text('Destino programar pago'))),
    GoRoute(
        path: '/pagos-programados',
        builder: (_, __) =>
            const Scaffold(body: Text('Destino programaciones'))),
    GoRoute(
        path: '/pagos/p1',
        builder: (_, __) => const Scaffold(body: Text('Destino pago'))),
    GoRoute(
        path: '/contratos',
        builder: (_, __) => const Scaffold(body: Text('Destino contratos'))),
  ]);
  addTearDown(router.dispose);
  await tester.pumpWidget(ProviderScope(overrides: [
    authControllerProvider.overrideWith((ref) => _Auth(role)),
    contratosRepositoryProvider
        .overrideWithValue(ContratosRepository(demoMode: false, dio: api.dio)),
  ], child: MaterialApp.router(theme: AppTheme.light, routerConfig: router)));
  await tester.pumpAndSettle();
}

class _Api {
  _Api(this.code) {
    dio.interceptors.add(InterceptorsWrapper(onRequest: (r, h) {
      requests.add(r);
      dynamic data;
      if (r.path == '/finanzas/contratos/c') {
        data = {
          'id': 'c',
          'cliente_id': 'client',
          'asesor_id': 'advisor',
          'servicio_id': 1,
          'folio': 'CONTRATO PRUEBA',
          'fecha_contrato': '2026-12-01',
          'creado_en': '2026-12-01T12:00:00Z',
          'estado_contrato_id': 1,
          'estados_contratos': {'nombre': 'Borrador'},
          'cantidad_pagos': 99,
          'clientes': {'nombre': 'Cliente prueba'},
          'usuarios': {'nombre': 'Asesor prueba'},
          'servicios': {'nombre': code, 'codigo_folio': code},
          'capacidades': {'documentos': true},
          if (code == 'M10')
            'seguimiento_m10': {
              'monto_mensual': '100.00',
              'periodo_contrato': '12 meses'
            },
          if (code == 'M40')
            'seguimiento_m40': {
              'monto_mensual': '100.00',
              'cantidad_meses': 12,
              'salario_diario': '250.00'
            },
        };
      } else if (r.path.endsWith('/documentos')) {
        data = <dynamic>[];
      } else if (r.path.endsWith('/historial')) {
        data = {
          'data': empty
              ? <Map<String, dynamic>>[]
              : [
                  {
                    'id': 'h1',
                    'fecha': '2026-12-10T16:00:00Z',
                    'tipo': 'Actualización de seguimiento',
                    'responsable': 'Administración',
                    'cambios': [
                      {
                        'campo': 'Monto confirmado',
                        'anterior': null,
                        'nuevo': '0.00'
                      }
                    ],
                    'motivo': null
                  },
                  {
                    'id': 'h2',
                    'fecha': '2026-12-10T15:00:00Z',
                    'tipo': 'Cambio de estado',
                    'responsable': 'Administración',
                    'cambios': <Map<String, dynamic>>[],
                    'estado_anterior': 'Activo',
                    'estado_nuevo': 'Finalizado',
                    'motivo': null
                  },
                ]
        };
      } else if (r.path == '/finanzas/pagos-programados' ||
          r.path == '/finanzas/pagos') {
        expect(r.queryParameters['contrato_id'], 'c');
        if (fail) {
          h.reject(DioException(
              requestOptions: r,
              response: Response(
                  requestOptions: r,
                  statusCode: 503,
                  data: {'message': 'Consulta temporalmente no disponible'})));
          return;
        }
        final schedules = r.path.endsWith('pagos-programados');
        final all = schedules
            ? monthly
                ? [
                    {
                      ..._schedule(
                          's1', 1, 'Mensualidad', '100.00', 'Cubierto', '0.00'),
                      'periodo': '2026-12-01'
                    },
                    _schedule('s2', 2, 'Mensualidad', null,
                        'Sin estado operativo', null),
                  ]
                : [
                    _schedule(
                        's1', 1, 'Mensualidad', '100.00', 'Pendiente', '80.00'),
                    _schedule(
                        's2', 2, 'Penalización', '0.00', 'Cubierto', '0.00'),
                    _schedule('s3', 3, 'Principal', null, 'Cancelado', null),
                  ]
            : [
                for (var i = 1; i <= 3; i++)
                  {
                    'id': 'p$i',
                    'contrato_id': 'c',
                    'monto': '20.00',
                    'fecha_pago': i == 3 ? null : '2026-12-10T16:00:00Z',
                    'pago_programado_id': i == 3 ? null : 's1',
                    'pagos_programados': i == 3 ? null : {'numero_pago': 1},
                    'formas_pago': {'nombre': 'Transferencia'},
                    'estados_pago': {
                      'nombre': i == 1
                          ? 'Validado'
                          : i == 2
                              ? 'Pendiente de revisión financiera'
                              : 'Rechazado'
                    }
                  }
              ];
        final page = r.queryParameters['page'] as int;
        data = {
          'data': empty
              ? <Map<String, dynamic>>[]
              : paging
                  ? [all[page - 1]]
                  : all,
          'pagination': {
            'page': page,
            'total': empty ? 0 : all.length,
            'totalPages': empty
                ? 0
                : paging
                    ? all.length
                    : 1
          }
        };
      } else {
        throw StateError('Unexpected route ${r.path}');
      }
      h.resolve(Response(requestOptions: r, statusCode: 200, data: data));
    }));
  }
  final String code;
  final dio = Dio();
  final requests = <RequestOptions>[];
  bool paging = false, empty = false, fail = false, monthly = false;
  Map<String, dynamic> _schedule(String id, int number, String type,
          String? amount, String state, String? balance) =>
      {
        'id': id,
        'contrato_id': 'c',
        'numero_pago': number,
        'fecha_esperada': '2026-12-15',
        'fecha_vencimiento': '2026-12-16',
        'monto_esperado': amount,
        'tipos_cobro': {'nombre': type},
        'estado_operativo': {'nombre': state},
        'monto_abonado_validado': number == 1 ? '20.00' : '0.00',
        'saldo_pendiente_confirmado': balance,
        'pagos': <Map<String, dynamic>>[],
        if (type == 'Penalización') 'motivo_penalizacion': 'Motivo de prueba',
      };
}

class _Auth extends AuthController {
  _Auth(UserRole role)
      : super(AuthRepository(Dio(), const TokenStorage(FlutterSecureStorage())),
            demoMode: true, demoRole: role) {
    state = AsyncData(AuthSessionModel(
        id: role == UserRole.asesor ? 'advisor' : 'admin',
        name: 'Usuario prueba',
        email: 'test@example.test',
        role: role));
  }
}
