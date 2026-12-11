import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:h3ga_finanzas/app/theme/app_theme.dart';
import 'package:h3ga_finanzas/core/network/finanzas_api.dart';
import 'package:h3ga_finanzas/core/storage/token_storage.dart';
import 'package:h3ga_finanzas/core/widgets/app_metric_card.dart';
import 'package:h3ga_finanzas/modules/auth/auth.dart';
import 'package:h3ga_finanzas/modules/comisiones/controllers/comisiones_controller.dart';
import 'package:h3ga_finanzas/modules/comisiones/repositories/comisiones_repository.dart';
import 'package:h3ga_finanzas/modules/comisiones/views/pages/comision_configuracion_page.dart';
import 'package:h3ga_finanzas/modules/comisiones/views/pages/comision_detalle_page.dart';
import 'package:h3ga_finanzas/modules/comisiones/views/pages/comisiones_page.dart';

void main() {
  for (final width in [390.0, 768.0, 1024.0, 1366.0, 1920.0]) {
    testWidgets('filters use the entire authorized collection at $width',
        (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 1000);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final pages = <int>[];
      final client = Dio()
        ..interceptors.add(InterceptorsWrapper(onRequest: (r, h) {
          final page = r.queryParameters['page'] as int? ?? 1;
          final data = switch (r.path) {
            '/finanzas/comisiones' => [
                for (var i = (page - 1) * 4; i < (page * 4).clamp(0, 7); i++)
                  _commission(i)
              ],
            '/finanzas/catalogos/estados-comision' => [
                {'nombre': 'Dispersada'},
                {'nombre': 'Pendiente de dispersión'}
              ],
            _ => <Map<String, Object>>[],
          };
          if (r.path == '/finanzas/comisiones') pages.add(page);
          h.resolve(Response(requestOptions: r, data: {
            'data': data,
            'total': r.path == '/finanzas/comisiones' ? 7 : data.length,
          }));
        }));
      final api = FinanzasApi(client);
      await tester.pumpWidget(ProviderScope(
          overrides: [
            authControllerProvider
                .overrideWith((ref) => _AdminAuthController()),
            finanzasApiProvider.overrideWithValue(api),
            comisionesControllerProvider.overrideWith((ref, role) =>
                ComisionesController(ComisionesRepository(api: api), role,
                    demoMode: false)),
          ],
          child: MaterialApp(
              theme: AppTheme.light,
              home: const Scaffold(body: ComisionesPage()))));
      await tester.pumpAndSettle();

      Future<void> tap(Finder target) async {
        await tester.ensureVisible(target);
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      Future<void> query(String value) async {
        final target = find.byType(TextField).first;
        await tester.ensureVisible(target);
        await tester.enterText(target, value);
        await tester.pumpAndSettle();
      }

      final amount = tester
          .widgetList<AppMetricCard>(find.byType(AppMetricCard))
          .first
          .value;
      expect(pages, [1, 2]);
      expect(find.text('Mostrando 1–5 de 7 pagos'), findsOneWidget);
      expect(find.text('Fernando Prueba'), findsNothing);
      await tap(find.byTooltip('Página siguiente'));
      expect(find.text('Mostrando 6–7 de 7 pagos'), findsOneWidget);

      await query('  FERNANDO    PRUEBA  ');
      expect(find.text('Mostrando 1–1 de 1 pagos'), findsOneWidget);
      expect(find.text('Fernando Prueba'), findsOneWidget);
      await query('nando');
      expect(find.text('Fernando Prueba'), findsOneWidget);
      await query('ref-pago-existente');
      expect(find.text('Fernando Prueba'), findsOneWidget);
      await tap(find.text('Filtros'));
      await tap(find.text('Todos los servicios'));
      await tap(find.text('M40').last);
      await tap(find.text('Todos los estados'));
      await tap(find.text('Dispersada').last);
      expect(find.text('Mostrando 1–1 de 1 pagos'), findsOneWidget);
      await query('M402026');
      expect(find.text('Mostrando 1–1 de 1 pagos'), findsOneWidget);
      await query('Fernando');
      expect(find.text('Mostrando 1–1 de 1 pagos'), findsOneWidget);
      await query('');
      expect(find.text('Mostrando 1–1 de 1 pagos'), findsOneWidget);
      await query('inexistente');
      expect(find.text('No hay comisiones para mostrar'), findsOneWidget);
      expect(
          tester
              .widgetList<AppMetricCard>(find.byType(AppMetricCard))
              .first
              .value,
          amount);
      expect(pages, [1, 2]);
      expect(tester.takeException(), isNull);
    });
  }

  for (final width in [390.0, 1366.0]) {
    testWidgets('configuration returns to the payment that opened it at $width',
        (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 920);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final repo = ComisionesRepository();
      final payment =
          repo.findContract('demo-contract-1', UserRole.administrador)!;
      final router = GoRouter(
          overridePlatformDefaultLocation: true,
          initialLocation: '/comisiones/${payment.id}',
          routes: [
            GoRoute(
                path: '/comisiones',
                builder: (_, __) => const Scaffold(body: Text('Listado'))),
            GoRoute(
                path: '/comisiones/contratos/:id/configuracion',
                builder: (_, state) => Scaffold(
                    body: ComisionConfiguracionPage(
                        contractId: state.pathParameters['id']!,
                        paymentId: state.uri.queryParameters['pago']))),
            GoRoute(
                path: '/comisiones/:id',
                builder: (_, state) => Scaffold(
                    body: ComisionDetallePage(
                        paymentId: state.pathParameters['id']!))),
          ]);
      addTearDown(router.dispose);
      await tester.pumpWidget(ProviderScope(
          overrides: [
            authControllerProvider
                .overrideWith((ref) => _AdminAuthController()),
            comisionesControllerProvider.overrideWith((ref, role) =>
                ComisionesController(repo, role, demoMode: true)),
            contractualCommissionProvider
                .overrideWith((ref, id) async => payment),
          ],
          child:
              MaterialApp.router(theme: AppTheme.light, routerConfig: router)));
      await tester.pumpAndSettle();
      expect(router.routeInformationProvider.value.uri.path,
          '/comisiones/${payment.id}');
      expect(find.byType(ComisionDetallePage), findsOneWidget);
      final origin = find.text('Origen de los recursos');
      final reconciliation = find.text('Conciliación');
      expect(origin, findsOneWidget);
      expect(reconciliation, findsOneWidget);
      if (width >= 1366) {
        expect(
            tester.getCenter(origin).dy, tester.getCenter(reconciliation).dy);
      }
      final configure = find.text('Configurar contrato');
      await tester.ensureVisible(configure);
      await tester.tap(configure);
      await tester.pumpAndSettle();
      expect(router.routeInformationProvider.value.uri.queryParameters['pago'],
          payment.id);
      await tester.tap(find.text('Detalle de comisión'));
      await tester.pumpAndSettle();
      expect(router.routeInformationProvider.value.uri.path,
          '/comisiones/${payment.id}');
      router.go('/comisiones/contratos/${payment.contractId}/configuracion');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Comisiones').first);
      await tester.pumpAndSettle();
      expect(find.text('Listado'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('commission list has no layout overflow at all three widths',
      (tester) async {
    for (final size in [
      const Size(390, 844),
      const Size(768, 1024),
      const Size(1280, 900),
    ]) {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authControllerProvider
                .overrideWith((ref) => _AdminAuthController()),
            comisionesControllerProvider.overrideWith((ref, role) =>
                ComisionesController(ComisionesRepository(), role,
                    demoMode: true)),
          ],
          child: MaterialApp(
            theme: AppTheme.light,
            home: const Scaffold(body: ComisionesPage()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Comisiones por destino'), findsOneWidget);
      expect(tester.takeException(), isNull, reason: 'viewport $size');
    }
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}

class _AdminAuthController extends AuthController {
  _AdminAuthController()
      : super(
          AuthRepository(Dio(), const TokenStorage(FlutterSecureStorage())),
          demoMode: true,
          demoRole: UserRole.administrador,
        ) {
    state = const AsyncData(
      AuthSessionModel(
        id: 'a13-admin',
        name: 'Administración de prueba',
        email: 'admin@example.test',
        role: UserRole.administrador,
      ),
    );
  }
}

Map<String, Object> _commission(int i) => {
      'id': 'commission-$i',
      'pago_id': 'payment-$i',
      'concepto_id': 1,
      'monto_base': '1000.00',
      'monto_comision': '100.00',
      'valor_aplicado': '10',
      'conceptos_dispersion': {'nombre': 'Asesor'},
      'estados_comisiones': {
        'nombre': i == 6 ? 'Dispersada' : 'Pendiente de dispersión'
      },
      'pagos': {
        if (i == 6) 'referencia_pago': 'REF-PAGO-EXISTENTE',
        'contratos': {
          'id': 'contract-$i',
          'folio': i == 6 ? 'M4020260001' : 'FOLIO-APD-$i',
          'clientes': {
            'nombre': i == 6 ? 'Fernando' : 'Cliente $i',
            'apellido_paterno': 'Prueba'
          },
          'servicios': {
            'nombre': i == 6 ? 'Modalidad 40' : 'APD',
            'codigo_folio': i == 6 ? 'M40' : 'APD'
          },
        }
      },
    };
