import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:h3ga_finanzas/app/config/env.dart';
import 'package:h3ga_finanzas/app/theme/app_theme.dart';
import 'package:h3ga_finanzas/core/storage/token_storage.dart';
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
            widget is DropdownButtonFormField<String> &&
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
