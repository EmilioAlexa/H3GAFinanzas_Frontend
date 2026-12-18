import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:h3ga_finanzas/app/router/app_router.dart';
import 'package:h3ga_finanzas/app/theme/app_theme.dart';
import 'package:h3ga_finanzas/modules/auth/auth.dart';
import 'package:intl/date_symbol_data_local.dart';

void main() {
  setUpAll(() => initializeDateFormatting('es_MX'));

  for (final width in [390.0, 768.0, 1024.0, 1366.0, 1920.0]) {
    testWidgets('administrative demo routes build without exceptions at $width',
        tags: 'demo-mode', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 900);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      final container = ProviderContainer(overrides: [
        demoRoleProvider.overrideWith((ref) => UserRole.administrador),
      ]);
      addTearDown(container.dispose);
      final login = container
          .read(authControllerProvider.notifier)
          .login('admin@example.test', 'demo');
      await tester.pump(const Duration(milliseconds: 450));
      await login;
      final router = container.read(appRouterProvider);
      await tester.pumpWidget(UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          routerConfig: router,
          theme: AppTheme.light,
        ),
      ));
      await tester.pumpAndSettle();

      for (final path in [
        '/dashboard',
        '/usuarios',
        '/clientes',
        '/servicios',
        '/servicios/apd',
        '/servicios/m10',
        '/servicios/m40',
        '/servicios/m40-retroactiva',
        '/contratos',
        '/contratos/nuevo',
        '/pagos-programados',
        '/pagos-programados/nuevo',
        '/pagos',
        '/pagos/nuevo',
        '/validacion',
        '/cortes',
        '/comisiones',
        '/comisiones/receptores',
        '/prenomina',
        '/prenomina/preparacion/demo-cut-021',
        '/reportes',
      ]) {
        router.go(path);
        await tester.pumpAndSettle();

        expect(router.routerDelegate.currentConfiguration.uri.path, path);
        final error = tester.takeException();
        final details = error is FlutterError
            ? error.diagnostics.map((node) => node.toStringDeep()).join('\n')
            : error;
        expect(error, isNull, reason: '$path at $width\n${details ?? ''}');
        expect(find.byType(ErrorWidget), findsNothing,
            reason: '$path at $width');
      }
    });
  }
}
