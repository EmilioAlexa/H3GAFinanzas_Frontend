import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:h3ga_finanzas/core/storage/token_storage.dart';
import 'package:h3ga_finanzas/modules/auth/auth.dart';
import 'package:h3ga_finanzas/modules/contratos/controllers/contrato_options_controller.dart';
import 'package:h3ga_finanzas/modules/contratos/models/servicio_model.dart';
import 'package:h3ga_finanzas/modules/contratos/repositories/contratos_repository.dart';
import 'package:h3ga_finanzas/modules/contratos/views/pages/contrato_form_page.dart';
import 'package:intl/date_symbol_data_local.dart';

class _Auth extends AuthController {
  _Auth()
      : super(AuthRepository(Dio(), const TokenStorage(FlutterSecureStorage())),
            demoMode: true, demoRole: UserRole.administrador) {
    state = const AsyncData(AuthSessionModel(
        id: 'admin-test',
        name: 'Admin',
        email: 'test@example.test',
        role: UserRole.administrador));
  }
}

Future<void> main() async {
  await initializeDateFormatting('es_MX');
  for (final status in ['creado', 'timeout', 'conflicto', 'recuperado']) {
    testWidgets('alta contractual $status conserva la navegación apropiada',
        (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(status == 'creado' ? 390 : 1366, 1000);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      const id = '628bce69-8d37-4c64-a86e-00fd82b42c91';
      final dio = Dio();
      addTearDown(dio.close);
      final posts = <Map<String, dynamic>>[];
      void Function()? finishList;
      dio.interceptors.add(InterceptorsWrapper(onRequest: (r, h) {
        if (r.method != 'POST') {
          void finish() => h.resolve(Response(requestOptions: r, data: {
                'data': <Object>[],
                'pagination': {'totalPages': 1},
              }));
          if (posts.isEmpty) {
            finish();
          } else {
            finishList = finish;
          }
          return;
        }
        posts.add(Map<String, dynamic>.from(r.data as Map));
        if (status == 'timeout' ||
            (status == 'recuperado' && posts.length == 1)) {
          h.reject(DioException(
              requestOptions: r, type: DioExceptionType.receiveTimeout));
        } else if (status == 'conflicto') {
          h.reject(DioException.badResponse(
              statusCode: 409,
              requestOptions: r,
              response: Response<Map<String, dynamic>>(
                  requestOptions: r,
                  statusCode: 409,
                  data: {
                    'codigo': 'CLIENTE_CON_CONTRATO_ACTIVO',
                    'message': 'Este cliente ya tiene un contrato activo.',
                  })));
        } else {
          h.resolve(Response<Map<String, dynamic>>(requestOptions: r, data: {
            'id': id,
            'cliente_id': 'cliente',
            'asesor_id': 'asesor',
            'servicio_id': 90,
            'folio': '2026000001',
            'fecha_contrato': '2026-12-14',
            'creado_en': '2026-12-14T16:00:00Z',
            'estado_contrato_id': 108,
            'estados_contratos': {'nombre': 'Activo'},
            'servicios': {'nombre': 'APD', 'codigo_folio': 'APD'},
          }));
        }
      }));
      final router = GoRouter(initialLocation: '/contratos/nuevo', routes: [
        GoRoute(
            path: '/contratos/nuevo',
            builder: (_, __) => const Scaffold(body: ContratoFormPage())),
        GoRoute(
            path: '/contratos/:id',
            builder: (_, state) =>
                Scaffold(body: Text('Detalle ${state.pathParameters['id']}'))),
      ]);
      addTearDown(router.dispose);
      await tester.pumpWidget(ProviderScope(overrides: [
        authControllerProvider.overrideWith((_) => _Auth()),
        contratosRepositoryProvider
            .overrideWithValue(ContratosRepository(demoMode: false, dio: dio)),
        contratoOptionsProvider(UserRole.administrador)
            .overrideWith((_) async => (
                  clients: [(id: 'cliente', name: 'Cliente sintético')],
                  advisors: [(id: 'asesor', name: 'Asesor sintético')],
                  services: [
                    ServicioModel.fromJson(
                        {'id': 90, 'nombre': 'APD', 'codigo_folio': 'APD'})
                  ],
                  states: <({int id, String name})>[],
                  saleTypes: [(id: 1, name: 'Cambaceo')],
                  advisorMessage: null,
                  documentsReady: false,
                  idempotencyReady: status == 'recuperado',
                )),
      ], child: MaterialApp.router(routerConfig: router)));
      await tester.pumpAndSettle();
      Finder input(String label) => find.byWidgetPredicate(
          (w) => w is InputDecorator && w.decoration.labelText == label);
      Future<void> select(String label, String value) async {
        await tester.ensureVisible(input(label));
        await tester.tap(input(label));
        await tester.pumpAndSettle();
        await tester.tap(find.text(value).last);
        await tester.pumpAndSettle();
      }

      await select('Cliente', 'Cliente sintético');
      await select('Asesor', 'Asesor sintético');
      await select('Tipo de servicio', 'APD');
      await select('Tipo de venta', 'Cambaceo');
      final create = find.widgetWithText(FilledButton, 'Crear contrato');
      await tester.ensureVisible(create);
      final action = tester.widget<FilledButton>(create).onPressed!;
      action();
      action();
      await tester.pumpAndSettle();
      expect(posts, hasLength(1));
      expect(posts.single['cliente_id'], 'cliente');
      expect(posts.single.containsKey('folio'), isFalse);
      final snackbar = find.descendant(
          of: find.byType(SnackBar), matching: find.byType(Text));
      final message =
          tester.widgetList<Text>(snackbar).map((w) => w.data).join();
      if (status == 'recuperado') {
        final recover = find.widgetWithText(FilledButton, 'Recuperar alta');
        expect(recover, findsOneWidget);
        expect(posts.single['solicitud_id'], matches(r'^[0-9a-f-]{36}$'));
        await tester.ensureVisible(recover);
        await tester.tap(recover);
        await tester.pumpAndSettle();
        expect(posts, hasLength(2));
        expect(posts.last, posts.first);
      }
      if (status == 'creado' || status == 'recuperado') {
        expect(find.text('Detalle $id'), findsOneWidget, reason: message);
        expect(finishList, isNotNull);
        finishList!();
        await tester.pumpAndSettle();
      } else {
        expect(router.routerDelegate.currentConfiguration.uri.path,
            '/contratos/nuevo');
        expect(
            find.textContaining(status == 'timeout'
                ? 'No se pudo confirmar el alta'
                : 'ya tiene un contrato activo'),
            findsOneWidget,
            reason: message);
        expect(tester.widget<FilledButton>(create).onPressed,
            status == 'timeout' ? isNull : isNotNull);
      }
      expect(tester.takeException(), isNull);
    }, tags: 'api-mode');
  }
  for (final scenario in [
    for (final code in ['APD', 'M10', 'M40', 'M40R'])
      for (final ready in [false, true]) (code: code, ready: ready)
  ]) {
    final code = scenario.code;
    final ready = scenario.ready;
    testWidgets(
        '$code schema=$ready uses the approved scheme and only APD exposes sale type',
        (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1280, 1400);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final dio = Dio();
      dio.interceptors.add(InterceptorsWrapper(
          onRequest: (r, h) => h.resolve(Response(requestOptions: r, data: {
                'data': <dynamic>[],
                'pagination': {'totalPages': 1}
              }))));
      await tester.pumpWidget(ProviderScope(overrides: [
        authControllerProvider.overrideWith((ref) => _Auth()),
        contratosRepositoryProvider
            .overrideWithValue(ContratosRepository(demoMode: false, dio: dio)),
        contratoOptionsProvider(UserRole.administrador)
            .overrideWith((ref) async => (
                  clients: [(id: 'client', name: 'Cliente')],
                  advisors: [(id: 'advisor', name: 'Asesor')],
                  services: [
                    ServicioModel.fromJson(
                        {'id': 90, 'nombre': code, 'codigo_folio': code})
                  ],
                  states: [(id: 1, name: 'Borrador')],
                  saleTypes: [
                    (id: 76, name: 'Cambaceo'),
                    (id: 77, name: 'Marketing')
                  ],
                  advisorMessage: null,
                  documentsReady: ready,
                  idempotencyReady: false,
                )),
      ], child: const MaterialApp(home: Scaffold(body: ContratoFormPage()))));
      await tester.pumpAndSettle();
      final service = find.byWidgetPredicate((w) =>
          w is DropdownButtonFormField<int> &&
          w.decoration.labelText == 'Tipo de servicio');
      await tester.tap(service);
      await tester.pumpAndSettle();
      await tester.tap(find.text(code).last);
      await tester.pumpAndSettle();
      final single = code == 'APD' || code == 'M40R';
      final scheme = tester.widget<TextField>(find.byWidgetPredicate((w) =>
          w is TextField && w.decoration?.labelText == 'Esquema de pago'));
      expect(scheme.controller!.text, single ? 'Pago \u00fanico' : 'Mensual');
      expect(
          find.byWidgetPredicate((w) =>
              w is TextField && w.decoration?.labelText == 'Monto mensual'),
          single ? findsNothing : findsOneWidget);
      expect(
          find.byWidgetPredicate((w) =>
              w is TextField &&
              w.decoration?.labelText == 'Salario diario de cotización'),
          ['M40', 'M40R'].contains(code) ? findsOneWidget : findsNothing);
      expect(find.text('Estado contractual'), findsNothing);
      final sale = find.byWidgetPredicate((w) =>
          w is DropdownButtonFormField<int> &&
          w.decoration.labelText == 'Tipo de venta');
      expect(sale, code == 'APD' ? findsOneWidget : findsNothing);
      expect(tester.takeException(), isNull);
    }, tags: 'api-mode');
  }
}
