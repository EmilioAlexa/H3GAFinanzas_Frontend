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
import 'package:h3ga_finanzas/modules/auth/auth.dart';
import 'package:h3ga_finanzas/modules/dashboard/dashboard.dart';
import 'package:h3ga_finanzas/modules/dashboard/presentation/dashboard_response_mapper.dart';
import 'package:h3ga_finanzas/modules/pagos/views/pages/pagos_programados_page.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../../support/dashboard_api_fixture.dart';

void main() {
  setUpAll(() => initializeDateFormatting('es_MX'));

  for (final role in UserRole.values) {
    testWidgets('an upcoming collection opens its exact contract for $role',
        (tester) async {
      final router = await _mount(tester, initial: '/dashboard', role: role);
      await _tap(tester, find.text('Cliente API'));
      expect(router.routerDelegate.currentConfiguration.uri.path,
          '/contratos/$upcomingContractId');
      expect(tester.takeException(), isNull);
    }, tags: 'api-mode');
  }

  testWidgets(
      'demo overdue link keeps original fixtures and permits clearing the filter',
      (tester) async {
    await _mount(tester, initial: '/dashboard');
    await _tap(tester, find.text('4 pagos vencidos'));
    expect(find.text('Vencido'), findsOneWidget);
    expect(find.text('Todos los vencimientos'), findsOneWidget);
    expect(find.text('Sin pagos programados'), findsOneWidget);
    await _tap(tester, find.text('Vencido'));
    await _tap(tester, find.text('Todos los estados').last);
    expect(find.text('Mostrando 1–3 de 3 obligaciones'), findsOneWidget);
    expect(tester.takeException(), isNull);
  }, tags: 'demo-mode');

  for (final role in [
    UserRole.administrador,
    UserRole.administradorFinanciero
  ]) {
    testWidgets(
        'Dashboard overdue link opens all overdue obligations for $role',
        (tester) async {
      await _mount(tester, initial: '/dashboard', role: role);
      await _tap(tester, find.text('7 pagos vencidos'));
      expect(find.text('Mostrando 1–5 de 7 obligaciones'), findsOneWidget);
      expect(find.text('Todos los vencimientos'), findsOneWidget);
      expect(find.text('FOLIO-0'), findsOneWidget); // Three days overdue.
      expect(find.text('FOLIO-1'), findsOneWidget); // 45 days overdue.
      expect(find.text('FOLIO-2'), findsOneWidget); // 90 days overdue.
      expect(find.text('FOLIO-7'), findsNothing); // Future pending.
      expect(find.text('FOLIO-8'), findsNothing); // Covered.
      expect(find.text('FOLIO-9'), findsNothing); // Canceled.
      await _tap(tester, find.byTooltip('Página siguiente'));
      expect(find.text('Mostrando 6–7 de 7 obligaciones'), findsOneWidget);
      expect(
          tester
              .widget<IconButton>(find.byWidgetPredicate(
                  (w) => w is IconButton && w.tooltip == 'Página siguiente'))
              .onPressed,
          isNull);
      await _tap(tester, find.text('Todos los servicios').first);
      await _tap(tester, find.text('M10').last);
      expect(find.text('Mostrando 1–4 de 4 obligaciones'), findsOneWidget);
      await _tap(tester, find.text('Vencido').first);
      await _tap(tester, find.text('Todos los estados').last);
      expect(find.text('Mostrando 1–5 de 5 obligaciones'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }, tags: 'api-mode');
  }

  for (final platform in [TargetPlatform.windows, TargetPlatform.android]) {
    for (final width in [390.0, 768.0, 1024.0, 1366.0, 1920.0]) {
      testWidgets('initial overdue filter fits $width on $platform',
          (tester) async {
        debugDefaultTargetPlatformOverride = platform;
        try {
          await _mount(tester,
              width: width, initial: '/pagos-programados?estado=Vencido');
          expect(find.text('Mostrando 1–5 de 7 obligaciones'), findsOneWidget);
          expect(find.text('Todos los vencimientos'), findsOneWidget);
          expect(tester.takeException(), isNull);
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
      }, tags: 'api-mode');
    }
  }

  for (final role in UserRole.values) {
    testWidgets(
        'normal, invalid and updated schedule routes keep filters editable for $role',
        (tester) async {
      final router =
          await _mount(tester, role: role, initial: '/pagos-programados');
      final total = role == UserRole.asesor ? 5 : 10;
      final overdue = role == UserRole.asesor ? 3 : 7;
      expect(find.text('Mostrando 1–5 de $total obligaciones'), findsOneWidget);
      router.go('/pagos-programados?estado=INVALIDO');
      await tester.pumpAndSettle();
      expect(find.text('Mostrando 1–5 de $total obligaciones'), findsOneWidget);
      router.go('/pagos-programados?estado=Vencido');
      await tester.pumpAndSettle();
      expect(
          find.text(
              'Mostrando 1–${overdue.clamp(0, 5)} de $overdue obligaciones'),
          findsOneWidget);
      await _tap(tester, find.text('Vencido').first);
      await _tap(tester, find.text('Todos los estados').last);
      expect(find.text('Mostrando 1–5 de $total obligaciones'), findsOneWidget);
      await _tap(tester, find.text('Todos los vencimientos').first);
      await _tap(tester, find.text('Próximos a vencer (30 días)').last);
      expect(find.text('Mostrando 1–1 de 1 obligaciones'), findsOneWidget);
      router.go('/pagos-programados?estado=Cancelado');
      await tester.pumpAndSettle();
      expect(find.text('Todos los vencimientos'), findsOneWidget);
      router.go('/pagos-programados?estado=Vencido');
      await tester.pumpAndSettle();
      expect(
          find.text(
              'Mostrando 1–${overdue.clamp(0, 5)} de $overdue obligaciones'),
          findsOneWidget);
      expect(tester.takeException(), isNull);
    }, tags: 'api-mode');
  }
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<GoRouter> _mount(WidgetTester tester,
    {double width = 1366,
    required String initial,
    UserRole role = UserRole.administrador}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, 1500);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final data = _schedules();
  final authorized = role == UserRole.asesor
      ? [data[0], data[1], data[2], data[7], data[8]]
      : data;
  final requests = <String>[];
  final dio = Dio()
    ..interceptors.add(InterceptorsWrapper(onRequest: (r, h) {
      expect(r.method, 'GET');
      requests.add(r.path);
      final rows = switch (r.path) {
        '/finanzas/pagos-programados' => authorized,
        '/finanzas/contratos' => authorized.map((p) => p['contratos']).toList(),
        '/finanzas/catalogos/servicios' => [
            {'id': 1, 'codigo_folio': 'M10', 'nombre': 'M10'},
            {'id': 2, 'codigo_folio': 'APD', 'nombre': 'APD'},
          ],
        '/finanzas/pagos' => <Object>[],
        _ => throw StateError('Unexpected request: ${r.path}'),
      };
      final page = r.queryParameters['page'] as int? ?? 1;
      h.resolve(Response(requestOptions: r, data: {
        'data': rows.skip((page - 1) * 5).take(5).toList(),
        'pagination': {
          'total': rows.length,
          'page': page,
          'totalPages': (rows.length / 5).ceil()
        },
      }));
    }));
  final router = GoRouter(initialLocation: initial, routes: [
    GoRoute(
        path: '/dashboard',
        builder: (_, __) => const Scaffold(body: DashboardPage())),
    GoRoute(
        path: '/pagos-programados',
        builder: (_, state) => Scaffold(
            body: PagosProgramadosPage(
                initialStatus: state.uri.queryParameters['estado']))),
    GoRoute(path: '/contratos/:id', builder: (_, __) => const Scaffold()),
  ]);
  addTearDown(router.dispose);
  await tester.pumpWidget(ProviderScope(overrides: [
    authControllerProvider.overrideWith((_) => _Auth(role)),
    apiClientProvider.overrideWithValue(dio),
    dashboardRepositoryProvider.overrideWith((_) => _Dashboard()),
  ], child: MaterialApp.router(theme: AppTheme.light, routerConfig: router)));
  await tester.pumpAndSettle();
  if (initial.startsWith('/pagos-programados')) {
    expect(requests.where((p) => p == '/finanzas/pagos-programados'),
        hasLength(authorized.length > 5 ? 2 : 1));
  }
  return router;
}

List<Map<String, Object?>> _schedules() => [
      for (var i = 0; i < 10; i++)
        {
          'id': 'schedule-$i', 'contrato_id': 'contract-$i', 'numero_pago': 1,
          'monto_esperado': '100.25',
          'saldo_pendiente_confirmado': i == 8 || i == 9 ? '0.00' : '100.25',
          // The persisted status remains Pendiente, to exercise the operative status.
          'estados_programacion': {
            'nombre': i == 9 ? 'Cancelado' : 'Pendiente'
          },
          'estado_operativo': {
            'nombre': i < 7
                ? 'Vencido'
                : ['Pendiente', 'Cubierto', 'Cancelado'][i - 7]
          },
          'fecha_vencimiento': DateTime.now()
              .add(Duration(days: i < 7 ? -[3, 45, 90][i % 3] : 10))
              .toIso8601String()
              .substring(0, 10),
          'pagos': <Object>[],
          'contratos': {
            'id': 'contract-$i',
            'cliente_id': 'client-$i',
            'asesor_id':
                i < 3 || i == 7 || i == 8 ? 'advisor' : 'other-advisor',
            'folio': 'FOLIO-$i',
            'servicio_id': i.isEven ? 1 : 2,
            'fecha_contrato': '2026-01-01',
            'clientes': {'nombre': 'Cliente $i'},
            'servicios': {
              'id': i.isEven ? 1 : 2,
              'codigo_folio': i.isEven ? 'M10' : 'APD',
              'nombre': i.isEven ? 'M10' : 'APD'
            },
            'estados_contratos': {'nombre': 'Activo'},
          },
        },
    ];

class _Auth extends AuthController {
  _Auth(UserRole role)
      : super(AuthRepository(Dio(), const TokenStorage(FlutterSecureStorage())),
            demoMode: true, demoRole: role) {
    state = AsyncData(AuthSessionModel(
        id: 'advisor', name: 'Sesión', email: 'user@example.test', role: role));
  }
}

class _Dashboard extends DashboardRepository {
  _Dashboard() : super(demoMode: false);
  @override
  Future<DashboardModel?> load(UserRole role) async {
    if (AppEnv.demoMode) return DashboardDemoFixtures.forRole(role);
    final body = dashboardApiFixture(advisor: role == UserRole.asesor);
    (body['cobranza'] as Map)['vencidas'] = 7;
    return DashboardResponseMapper.fromResponse(body);
  }
}
