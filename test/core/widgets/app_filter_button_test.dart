import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:h3ga_finanzas/app/theme/app_theme.dart';
import 'package:h3ga_finanzas/core/storage/token_storage.dart';
import 'package:h3ga_finanzas/core/widgets/app_filter_button.dart';
import 'package:h3ga_finanzas/modules/auth/auth.dart';
import 'package:h3ga_finanzas/modules/clientes/clientes.dart';
import 'package:h3ga_finanzas/modules/contratos/contratos.dart';
import 'package:h3ga_finanzas/modules/pagos/pagos.dart';
import 'package:h3ga_finanzas/modules/usuarios/controllers/usuarios_controller.dart';
import 'package:h3ga_finanzas/modules/usuarios/repositories/usuarios_repository.dart';
import 'package:h3ga_finanzas/modules/usuarios/views/pages/usuarios_page.dart';
import 'package:intl/date_symbol_data_local.dart';

void main() {
  setUpAll(() => initializeDateFormatting('es_MX'));

  for (final platform in [TargetPlatform.windows, TargetPlatform.android]) {
    for (final width in [390.0, 1440.0]) {
      for (final page in const [
        ClientesPage(),
        ContratosPage(),
        PagosPage(),
        UsuariosPage()
      ]) {
        testWidgets(
            '${page.runtimeType} shares the filter style at $width on $platform',
            (tester) async {
          debugDefaultTargetPlatformOverride = platform;
          try {
            tester.view.devicePixelRatio = 1;
            tester.view.physicalSize = Size(width, 1300);
            addTearDown(tester.view.resetPhysicalSize);
            addTearDown(tester.view.resetDevicePixelRatio);
            await tester.pumpWidget(ProviderScope(
                overrides: [
                  authControllerProvider
                      .overrideWith((ref) => _TestAuthController()),
                  clientesRepositoryProvider.overrideWith(
                      (ref) => ClientesRepository(demoMode: true)),
                  contratosRepositoryProvider.overrideWith(
                      (ref) => ContratosRepository(demoMode: true)),
                  pagosControllerProvider.overrideWith((ref, role) =>
                      PagosController(PagosRepository(), role, demoMode: true)),
                  usuariosDemoModeProvider.overrideWith((ref) => true),
                  usuariosRepositoryProvider
                      .overrideWith((ref) => UsuariosRepository()),
                ],
                child: MaterialApp(
                    theme: AppTheme.light, home: Scaffold(body: page))));
            await tester.pumpAndSettle();
            expect(find.byType(AppFilterButton), findsOneWidget);
            final button = find.widgetWithText(OutlinedButton, 'Filtros');
            await tester.ensureVisible(button);
            expect(find.byType(DropdownButtonFormField<String>), findsNothing);
            await tester.tap(button);
            await tester.pumpAndSettle();
            expect(find.byType(DropdownButtonFormField<String>), findsWidgets);
            final material =
                find.descendant(of: button, matching: find.byType(Material));
            final rect = tester.getRect(material);
            expect(rect.width, 96);
            expect(rect.height, platform == TargetPlatform.windows ? 40 : 48);
            final search = find.byType(TextField).first;
            final decorator = find.descendant(
                of: search, matching: find.byType(InputDecorator));
            expect(rect.height, tester.getSize(decorator).height);
            expect(rect.center.dy,
                closeTo(tester.getRect(decorator).center.dy, .01));
            expect(find.byIcon(Icons.filter_list_rounded), findsOneWidget);
            await tester.tap(button);
            await tester.pumpAndSettle();
            expect(find.byType(DropdownButtonFormField<String>), findsNothing);
            expect(tester.takeException(), isNull);
          } finally {
            debugDefaultTargetPlatformOverride = null;
          }
        });
      }
    }
  }

  testWidgets('explicit height stays available and the callback is preserved',
      (tester) async {
    var presses = 0;
    await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
            body: AppFilterButton(
                height: 56, expanded: false, onPressed: () => presses++))));
    final button = find.widgetWithText(OutlinedButton, 'Filtros');
    expect(
        tester
            .getSize(
                find.descendant(of: button, matching: find.byType(Material)))
            .height,
        56);
    await tester.tap(button);
    expect(presses, 1);
    expect(tester.takeException(), isNull);
  });
}

class _TestAuthController extends AuthController {
  _TestAuthController()
      : super(
          AuthRepository(Dio(), const TokenStorage(FlutterSecureStorage())),
          demoMode: true,
          demoRole: UserRole.administrador,
        ) {
    state = const AsyncData(AuthSessionModel(
      id: 'test-admin',
      name: 'Admin de prueba',
      email: 'admin@example.test',
      role: UserRole.administrador,
    ));
  }
}
