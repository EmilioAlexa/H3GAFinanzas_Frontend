import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:h3ga_finanzas/app/theme/app_theme.dart';
import 'package:h3ga_finanzas/core/widgets/app_dialog.dart';
import 'package:h3ga_finanzas/modules/usuarios/controllers/usuarios_controller.dart';
import 'package:h3ga_finanzas/modules/usuarios/repositories/usuarios_repository.dart';
import 'package:h3ga_finanzas/modules/usuarios/views/pages/usuarios_page.dart';

void main() {
  for (final platform in [TargetPlatform.windows, TargetPlatform.android]) {
    for (final width in [390.0, 768.0, 1440.0]) {
      testWidgets('filter height and toggle at $width on $platform',
          (tester) async {
        debugDefaultTargetPlatformOverride = platform;
        try {
          tester.view.devicePixelRatio = 1;
          tester.view.physicalSize = Size(width, 1200);
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          await tester.pumpWidget(ProviderScope(
              overrides: [
                usuariosDemoModeProvider.overrideWith((ref) => true),
                usuariosRepositoryProvider
                    .overrideWith((ref) => UsuariosRepository()),
              ],
              child: MaterialApp(
                  theme: AppTheme.light,
                  home: const Scaffold(body: UsuariosPage()))));
          await tester.pumpAndSettle();
          final button = find.widgetWithText(OutlinedButton, 'Filtros');
          expect(find.byType(DropdownButtonFormField<String>), findsNothing);
          await tester.ensureVisible(button);
          await tester.tap(button);
          await tester.pumpAndSettle();
          final search = find.descendant(
              of: find.widgetWithText(
                  TextField, 'Buscar por nombre, correo o rol...'),
              matching: find.byType(InputDecorator));
          final dropdowns = find.byType(DropdownButtonFormField<String>);
          expect(dropdowns, findsNWidgets(2));
          final status = find.descendant(
              of: dropdowns.first, matching: find.byType(InputDecorator));
          final role = find.descendant(
              of: dropdowns.last, matching: find.byType(InputDecorator));
          final paintedButton =
              find.descendant(of: button, matching: find.byType(Material));
          final buttonRect = tester.getRect(paintedButton);
          expect(
              buttonRect.height, platform == TargetPlatform.windows ? 40 : 48);
          for (final control in [search, status, role]) {
            final rect = tester.getRect(control);
            expect(rect.height, buttonRect.height);
            if (width == 1440) {
              expect(rect.top, closeTo(buttonRect.top, .01));
              expect(rect.bottom, closeTo(buttonRect.bottom, .01));
            }
          }
          expect(buttonRect.width, 96);
          await tester.tap(button);
          await tester.pumpAndSettle();
          expect(dropdowns, findsNothing);
          expect(tester.takeException(), isNull);
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
      });
    }
  }

  testWidgets('user administration adapts to compact and expanded layouts',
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
            usuariosDemoModeProvider.overrideWith((ref) => true),
            usuariosRepositoryProvider.overrideWith(
              (ref) => UsuariosRepository(),
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.light,
            home: const Scaffold(body: UsuariosPage()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Usuarios y accesos'), findsOneWidget);
      expect(find.text('Lucía Méndez Soto'), findsOneWidget);
      expect(find.text('Suspendido'), findsWidgets);
      expect(tester.takeException(), isNull, reason: 'viewport $size');
      await tester.tap(find.widgetWithText(FilledButton, 'Registrar usuario'));
      await tester.pumpAndSettle();
      expect(find.byType(AppDialog), findsOneWidget);
      final panel = tester.getRect(find.byType(Dialog));
      expect(panel.center.dx, closeTo(size.width / 2, 1));
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('Cancelar').last);
      await tester.pumpAndSettle();
    }
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}
