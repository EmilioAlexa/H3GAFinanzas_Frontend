import 'package:dio/dio.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:h3ga_finanzas/app/theme/app_theme.dart';
import 'package:h3ga_finanzas/core/storage/token_storage.dart';
import 'package:h3ga_finanzas/core/widgets/app_metric_card.dart';
import 'package:h3ga_finanzas/modules/auth/auth.dart';
import 'package:h3ga_finanzas/modules/dashboard/dashboard.dart';
import 'package:h3ga_finanzas/modules/dashboard/presentation/dashboard_response_mapper.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../../support/dashboard_api_fixture.dart';

void main() {
  setUpAll(() => initializeDateFormatting('es_MX'));

  for (final platform in [TargetPlatform.windows, TargetPlatform.android]) {
    for (final width in [390.0, 768.0, 1366.0, 1440.0, 1920.0]) {
      testWidgets('real Dashboard layout at $width on $platform',
          (tester) async {
        debugDefaultTargetPlatformOverride = platform;
        try {
          tester.view.devicePixelRatio = 1;
          tester.view.physicalSize = Size(width, 1500);
          addTearDown(tester.view.resetDevicePixelRatio);
          addTearDown(tester.view.resetPhysicalSize);
          final repository = _ResponseRepository(dashboardApiFixture());
          await _mount(tester, repository);
          final cards = tester
              .widgetList<AppMetricCard>(find.byType(AppMetricCard))
              .toList();
          final demo = DashboardDemoFixtures.forRole(UserRole.administrador);
          expect(cards.map((card) => card.label),
              demo.metrics.map((metric) => metric.label));
          expect(cards[0].value, r'$1,000.05');
          expect(cards[2].icon, Icons.task_alt_outlined);
          expect(cards[3].tone, AppMetricTone.secondary);
          expect(cards[4].tone, AppMetricTone.accent);
          expect(find.byType(BarChart), findsOneWidget);
          expect(find.text('Cliente API'), findsOneWidget);
          expect(
              find.text('Modalidad 40 · Mensualidad · 7 de 12 · M40202600001'),
              findsOneWidget);
          expect(find.text('04 DIC'), findsOneWidget);
          expect(find.text(r'$10,000.55'), findsOneWidget);
          expect(find.text('Estado de pago actualizado'), findsOneWidget);
          expect(find.text('Hace 12 min'), findsOneWidget);
          expect(find.textContaining('2026-12-03T'), findsNothing);
          expect(find.textContaining('Elena Robles'), findsNothing);

          for (final (label, color) in [
            ('Modalidad 40', AppTheme.primary),
            ('APD', AppTheme.secondary),
            ('Modalidad 10', AppTheme.infoBase),
            ('M40 Retroactiva', AppTheme.gold),
          ]) {
            final row = find
                .ancestor(of: find.text(label), matching: find.byType(Row))
                .first;
            final dots = tester.widgetList<Container>(
                find.descendant(of: row, matching: find.byType(Container)));
            expect(
                dots.any((dot) =>
                    (dot.decoration as BoxDecoration?)?.color == color),
                isTrue);
          }
          final income = tester.getRect(_panel('Ingresos por servicio'));
          final attention = tester.getRect(_panel('Requieren atención'));
          if (width >= 1024) {
            expect(income.top, closeTo(attention.top, .01));
            expect(income.bottom, closeTo(attention.bottom, .01));
            expect(income.width / attention.width, closeTo(1.5, .001));
          } else {
            expect(attention.top, greaterThan(income.bottom));
          }
          await tester.pump();
          expect(repository.loads, 1);
          expect(tester.takeException(), isNull);
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
      });
    }
  }

  testWidgets('real empty state keeps shared panels without demo values',
      (tester) async {
    final body = dashboardApiFixture();
    (body['proximos_cobros'] as Map<String, dynamic>)['items'] =
        <Map<String, dynamic>>[];
    (body['actividad_reciente'] as Map<String, dynamic>)['items'] =
        <Map<String, dynamic>>[];
    final indicators = body['indicadores'] as Map<String, dynamic>;
    (indicators['pagos_pendientes_validacion']
        as Map<String, dynamic>)['stock'] = 0;
    (body['cobranza'] as Map<String, dynamic>)['vencidas'] = 0;
    await _mount(tester, _ResponseRepository(body));
    expect(find.text('No hay cobros programados para los siguientes 7 días.'),
        findsOneWidget);
    expect(find.text('No hay actividad reciente disponible.'), findsOneWidget);
    expect(find.text('No hay pagos por validar ni cobros vencidos reportados.'),
        findsOneWidget);
    expect(find.text('0 pendientes'), findsOneWidget);
    expect(find.text('Consultar cortes'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final role in [UserRole.administradorFinanciero, UserRole.asesor]) {
    testWidgets('real role presentation for $role', (tester) async {
      final advisor = role == UserRole.asesor;
      await _mount(
          tester, _ResponseRepository(dashboardApiFixture(advisor: advisor)),
          role: role);
      if (advisor) {
        expect(find.text('Mis clientes prioritarios'), findsOneWidget);
        expect(find.text('Mi agenda'), findsOneWidget);
        expect(find.text('Clientes asignados'), findsOneWidget);
        expect(find.text('Mis comisiones'), findsOneWidget);
        expect(find.text('6 pendientes'), findsNothing);
        expect(find.text('Ingresos por servicio'), findsNothing);
        expect(find.text('Actividad reciente'), findsNothing);
        expect(find.text('Consultar cortes'), findsNothing);
        expect(find.text('Exportar'), findsNothing);
      } else {
        expect(find.text('Ingresos por servicio'), findsOneWidget);
        expect(find.text('Exportar'), findsOneWidget);
      }
      expect(tester.takeException(), isNull);
    });
  }

  for (final (label, path) in [
    ('Ver reporte', '/reportes'),
    ('Ver pagos', '/pagos'),
    ('Consultar cortes', '/cortes'),
    ('Registrar pago', '/pagos/nuevo'),
    ('8 pagos por validar', '/validacion'),
  ]) {
    testWidgets('Dashboard link $label retains $path navigation',
        (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1440, 1500);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final router = GoRouter(initialLocation: '/dashboard', routes: [
        GoRoute(
            path: '/dashboard',
            builder: (_, __) => const Scaffold(body: DashboardPage())),
        GoRoute(
            path: path,
            builder: (_, __) => Scaffold(body: Text('Destino $path'))),
      ]);
      addTearDown(router.dispose);
      await _mount(tester, _ResponseRepository(dashboardApiFixture()),
          router: router);
      final link = find.text(label).first;
      await tester.ensureVisible(link);
      await tester.tap(link);
      await tester.pumpAndSettle();
      expect(find.text('Destino $path'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Export keeps its dialog and cancellation performs no operation',
      (tester) async {
    final repository = _ResponseRepository(dashboardApiFixture());
    await _mount(tester, repository);
    await tester.tap(find.widgetWithText(OutlinedButton, 'Exportar'));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsOneWidget);
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
    expect(repository.loads, 1);
    expect(tester.takeException(), isNull);
  });
}

Finder _panel(String title) =>
    find.ancestor(of: find.text(title), matching: find.byType(Container)).first;

Future<void> _mount(WidgetTester tester, _ResponseRepository repository,
    {UserRole role = UserRole.administrador, GoRouter? router}) async {
  await tester.pumpWidget(ProviderScope(
    overrides: [
      authControllerProvider
          .overrideWith((ref) => _DashboardAuthController(role)),
      dashboardRepositoryProvider.overrideWith((ref) => repository),
    ],
    child: router == null
        ? MaterialApp(
            theme: AppTheme.light, home: const Scaffold(body: DashboardPage()))
        : MaterialApp.router(theme: AppTheme.light, routerConfig: router),
  ));
  await tester.pumpAndSettle();
}

class _ResponseRepository extends DashboardRepository {
  _ResponseRepository(this.body) : super(demoMode: false);
  final Map<String, dynamic> body;
  int loads = 0;

  @override
  Future<DashboardModel?> load(UserRole role) async {
    loads++;
    return DashboardResponseMapper.fromResponse(body,
        now: DateTime.utc(2026, 12, 3, 18));
  }
}

class _DashboardAuthController extends AuthController {
  _DashboardAuthController(UserRole role)
      : super(AuthRepository(Dio(), const TokenStorage(FlutterSecureStorage())),
            demoMode: true, demoRole: role) {
    state = AsyncData(AuthSessionModel(
        id: 'test-admin',
        name: 'Usuario API',
        email: 'test@example.test',
        role: role));
  }
}
