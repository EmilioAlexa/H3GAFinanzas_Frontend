import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:h3ga_finanzas/app/config/env.dart';
import 'package:h3ga_finanzas/app/theme/app_theme.dart';
import 'package:h3ga_finanzas/core/storage/token_storage.dart';
import 'package:h3ga_finanzas/core/widgets/app_searchable_select.dart';
import 'package:h3ga_finanzas/modules/auth/auth.dart';
import 'package:h3ga_finanzas/modules/contratos/contratos.dart';
import 'package:h3ga_finanzas/modules/contratos/controllers/contrato_options_controller.dart';
import 'package:intl/date_symbol_data_local.dart';

Future<void> main() async {
  await initializeDateFormatting('es_MX');
  testWidgets('contracts list adapts to compact, medium, and expanded widths',
      (tester) async {
    for (final size in [
      const Size(390, 844),
      const Size(768, 900),
      const Size(1280, 900),
    ]) {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authControllerProvider.overrideWith(
              (ref) => _ContratosAuthController(),
            ),
            contratosRepositoryProvider.overrideWith(
              (ref) => ContratosRepository(demoMode: true),
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.light,
            home: const Scaffold(body: ContratosPage()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Contratos'), findsOneWidget);
      expect(find.text('M40202500001'), findsWidgets);
      expect(tester.takeException(), isNull, reason: 'viewport $size');
    }
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  testWidgets('Por finalizar combines with conditions and resets pagination',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1500, 950);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final dio = Dio();
    dio.interceptors.add(InterceptorsWrapper(onRequest: (request, handler) {
      handler.resolve(Response(requestOptions: request, data: {
        'data': [
          for (var i = 0; i < 8; i++)
            {
              'id': 'c$i',
              'cliente_id': 'cliente',
              'asesor_id': 'asesor',
              'servicio_id': 1,
              'folio': 'FOLIO-$i',
              'fecha_contrato': '2026-01-01',
              'creado_en': '2026-01-01',
              'estado_contrato_id': 1,
              'estados_contratos': {'nombre': i == 7 ? 'Cancelado' : 'Activo'},
              'servicios': {
                'nombre': i == 6 ? 'Modalidad 40' : 'Modalidad 10',
                'codigo_folio': i == 6 ? 'M40' : 'M10'
              },
              'clientes': {'nombre': 'Cliente $i'},
              'por_finalizar': i > 0 && i < 7,
            }
        ],
        'pagination': {'totalPages': 1},
      }));
    }));
    await tester.pumpWidget(ProviderScope(
        overrides: [
          authControllerProvider
              .overrideWith((ref) => _ContratosAuthController()),
          contratosRepositoryProvider.overrideWithValue(
              ContratosRepository(demoMode: false, dio: dio)),
        ],
        child: MaterialApp(
            theme: AppTheme.light,
            home: const Scaffold(body: ContratosPage()))));
    await tester.pumpAndSettle();
    Future<void> tap(Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    expect(find.text('Mostrando 1–5 de 8 contratos'), findsOneWidget);
    await tap(find.byTooltip('Página siguiente'));
    expect(find.text('Mostrando 6–8 de 8 contratos'), findsOneWidget);
    await tap(find.text('Filtros'));
    await tap(find.text('Cualquier término'));
    await tap(find.text('Por finalizar (30 días)').last);
    expect(find.text('Mostrando 1–5 de 6 contratos'), findsOneWidget);
    expect(find.text('FOLIO-0'), findsNothing);
    await tap(find.text('Todos los servicios'));
    await tap(find.text('Modalidad 40').last);
    await tap(find.text('Todos los estados'));
    await tap(find.text('Activo').last);
    await tester.enterText(
        find.byKey(const Key('contratos-search')), 'Cliente 6');
    await tester.pumpAndSettle();
    expect(find.text('FOLIO-6'), findsOneWidget);
    expect(find.text('FOLIO-7'), findsNothing);
    expect(tester.takeException(), isNull);
  }, tags: 'api-mode');

  testWidgets('service catalog displays the four demo service categories',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 900);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          contratosRepositoryProvider.overrideWith(
            (ref) => ContratosRepository(demoMode: true),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: const Scaffold(body: ServiciosPage()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Servicios'), findsOneWidget);
    expect(find.text('Modalidad 10'), findsOneWidget);
    expect(find.text('Modalidad 40'), findsOneWidget);
    expect(find.text('M40 Retroactiva'), findsOneWidget);
    expect(find.text('APD'), findsWidgets);
    expect(tester.takeException(), isNull);
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  testWidgets(
      'contract detail displays contract data and sections without compact overflow',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authControllerProvider.overrideWith(
            (ref) => _ContratosAuthController(),
          ),
          contratosRepositoryProvider.overrideWith(
            (ref) => ContratosRepository(demoMode: true),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: const Scaffold(
            body: ContratoDetallePage(contratoId: 'demo-contract-1'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Información del contrato'), findsOneWidget);
    expect(find.text('Elena Robles Vargas'), findsOneWidget);
    expect(find.text('Cantidad de pagos'), findsOneWidget);
    expect(find.text('Resumen económico'), findsOneWidget);
    expect(find.text('Documentos y actividad'), findsOneWidget);
    expect(tester.takeException(), isNull);
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  testWidgets('new contract form preserves folio and modality-dependent inputs',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authControllerProvider.overrideWith(
            (ref) => _ContratosAuthController(),
          ),
          contratoOptionsProvider(UserRole.administrador)
              .overrideWith((ref) async => (
                    clients: [(id: 'client', name: 'Cliente de prueba')],
                    advisors: [(id: 'advisor', name: 'Asesor de prueba')],
                    services: ContratosDemoFixtures.services,
                    states: [(id: 1, name: 'Activo')],
                    saleTypes: <({int id, String name})>[],
                    advisorMessage: null,
                    documentsReady: false,
                    idempotencyReady: false,
                  )),
          contratosRepositoryProvider.overrideWith(
            (ref) => ContratosRepository(demoMode: true),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: const Scaffold(body: ContratoFormPage()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Crear contrato'), findsNWidgets(2));
    expect(find.text('Folio preliminar'), findsOneWidget);
    final folio = tester.widget<TextField>(find.byWidgetPredicate(
      (widget) =>
          widget is TextField &&
          widget.decoration?.labelText == 'Folio preliminar',
    ));
    expect(folio.readOnly, !AppEnv.demoMode);
    expect(
        find.byWidgetPredicate((widget) =>
            widget is AppSearchableSelect &&
            widget.decoration.labelText == 'Cliente'),
        findsOneWidget);
    expect(
        find.byWidgetPredicate((widget) =>
            widget is DropdownButtonFormField<int> &&
            widget.decoration.labelText == 'Tipo de servicio'),
        findsOneWidget);
    final monthlyAmountField = find.byWidgetPredicate(
      (widget) =>
          widget is TextField &&
          widget.decoration?.labelText == 'Monto mensual',
    );
    if (AppEnv.demoMode) {
      expect(
          tester.widget<TextField>(monthlyAmountField).enabled, isNot(false));
    } else {
      expect(monthlyAmountField, findsNothing);
    }
    expect(find.text('Monto total pactado (MXN)'), findsNothing);
    expect(tester.takeException(), isNull);
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}

class _ContratosAuthController extends AuthController {
  _ContratosAuthController()
      : super(
          AuthRepository(Dio(), const TokenStorage(FlutterSecureStorage())),
          demoMode: true,
          demoRole: UserRole.administrador,
        ) {
    state = const AsyncData(
      AuthSessionModel(
        id: 'test-admin',
        name: 'Admin de prueba',
        email: 'admin@example.test',
        role: UserRole.administrador,
      ),
    );
  }
}
