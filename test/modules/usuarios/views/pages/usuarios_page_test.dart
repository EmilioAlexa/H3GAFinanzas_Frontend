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
  for (final width in [768.0, 1024.0, 1366.0, 1920.0]) {
    testWidgets('user table keeps all five columns visible at $width px',
        (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 1000);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final repository = UsuariosRepository();
      await tester.pumpWidget(ProviderScope(
        overrides: [
          usuariosDemoModeProvider.overrideWith((ref) => true),
          usuariosRepositoryProvider.overrideWith((ref) => repository),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: const Scaffold(body: UsuariosPage()),
        ),
      ));
      await tester.pumpAndSettle();

      for (final heading in [
        'USUARIO',
        'CORREO',
        'ROL',
        'ESTADO',
        'ACCIONES'
      ]) {
        final finder = find.text(heading);
        expect(finder, findsOneWidget, reason: 'missing $heading at $width px');
        final rect = tester.getRect(finder);
        expect(rect.width, greaterThan(0));
        expect(rect.height, greaterThan(0));
        expect(rect.left, greaterThanOrEqualTo(0));
        expect(rect.right, lessThanOrEqualTo(width));
      }
      final users = repository.listDemo();
      expect(find.text(users.first.nombreCompleto), findsOneWidget);
      expect(find.text(users.first.correo), findsOneWidget);
      expect(find.text(users.first.rolNombre), findsOneWidget);
      expect(find.text('Activo'), findsWidgets);
      expect(find.text('Último acceso'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('role filters use visible role names and combine with search',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1366, 1100);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final repository = UsuariosRepository();
    final users = repository.listDemo();
    await tester.pumpWidget(ProviderScope(
      overrides: [
        usuariosDemoModeProvider.overrideWith((ref) => true),
        usuariosRepositoryProvider.overrideWith((ref) => repository),
      ],
      child: MaterialApp(
        theme: AppTheme.light,
        home: const Scaffold(body: UsuariosPage()),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(OutlinedButton, 'Filtros'));
    await tester.pumpAndSettle();

    final roleFilter = find.byType(DropdownButtonFormField<String>).last;
    final statusFilter = find.byType(DropdownButtonFormField<String>).first;
    for (final status in ['Activos', 'Suspendidos']) {
      await tester.tap(statusFilter);
      await tester.pumpAndSettle();
      await tester.tap(find.text(status).last);
      await tester.pumpAndSettle();
      final expected = users
          .where((user) => status == 'Activos' ? user.activo : !user.activo);
      final hidden = users
          .where((user) => status == 'Activos' ? !user.activo : user.activo);
      for (final user in expected) {
        expect(find.text(user.correo), findsOneWidget);
      }
      for (final user in hidden) {
        expect(find.text(user.correo), findsNothing);
      }
    }
    await tester.tap(statusFilter);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Todos los estados').last);
    await tester.pumpAndSettle();

    for (final role in [
      'Administrador',
      'Administrador Financiero',
      'Asesor',
      'Todos los roles',
    ]) {
      await tester.tap(roleFilter);
      await tester.pumpAndSettle();
      await tester.tap(find.text(role).last);
      await tester.pumpAndSettle();
      if (role == 'Todos los roles') {
        for (final user in users) {
          expect(find.text(user.correo), findsOneWidget);
        }
      } else {
        final matching = users.where((user) => user.rolNombre == role);
        final other = users.where((user) => user.rolNombre != role);
        for (final user in matching) {
          expect(find.text(user.correo), findsOneWidget);
        }
        for (final user in other) {
          expect(find.text(user.correo), findsNothing);
        }
      }
    }

    final search = find.widgetWithText(
      TextField,
      'Buscar por nombre, correo o rol...',
    );
    await tester.enterText(search, 'daniela.cruz');
    await tester.pumpAndSettle();
    expect(find.text('daniela.cruz@h3ga.local'), findsOneWidget);
    expect(
        find.text(users
            .firstWhere((user) => user.correo == 'daniela.cruz@h3ga.local')
            .nombreCompleto),
        findsOneWidget);
    await tester.enterText(search, 'sin-coincidencias@example.test');
    await tester.pumpAndSettle();
    expect(find.text('No hay usuarios para mostrar'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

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
      final repository = UsuariosRepository();
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            usuariosDemoModeProvider.overrideWith((ref) => true),
            usuariosRepositoryProvider.overrideWith(
              (ref) => repository,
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
      expect(find.byTooltip('Acciones para Mónica Ruiz'), findsOneWidget);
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

  testWidgets('deletion dialog is compact, cancellable and single action',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 900);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final repository = UsuariosRepository();
    await tester.pumpWidget(ProviderScope(
      overrides: [
        usuariosDemoModeProvider.overrideWith((ref) => true),
        usuariosRepositoryProvider.overrideWith((ref) => repository),
      ],
      child: MaterialApp(
        theme: AppTheme.light,
        home: const Scaffold(body: UsuariosPage()),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Último acceso'), findsNothing);
    final actions = find.byTooltip('Acciones para Mónica Ruiz');
    await tester.ensureVisible(actions);
    await tester.tap(actions);
    await tester.pumpAndSettle();
    await tester
        .tap(find.widgetWithText(PopupMenuItem<String>, 'Eliminar usuario'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Esta acción es irreversible.'), findsOneWidget);
    final dialogSurface = find
        .descendant(
          of: find.byType(Dialog).last,
          matching: find.byType(Material),
        )
        .last;
    expect(tester.getSize(dialogSurface).width, lessThanOrEqualTo(520));
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    expect(
        repository.listDemo().any((user) => user.id == 'demo-user-5'), isTrue);

    tester.view.physicalSize = const Size(390, 844);
    await tester.pumpAndSettle();
    final mobileActions = find.byTooltip('Acciones para Mónica Ruiz');
    await tester.ensureVisible(mobileActions);
    await tester.tap(mobileActions);
    await tester.pumpAndSettle();
    await tester
        .tap(find.widgetWithText(PopupMenuItem<String>, 'Eliminar usuario'));
    await tester.pumpAndSettle();
    final mobileSurface = find
        .descendant(
          of: find.byType(Dialog).last,
          matching: find.byType(Material),
        )
        .last;
    expect(tester.getSize(mobileSurface).width, lessThanOrEqualTo(342));
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();

    tester.view.physicalSize = const Size(1280, 900);
    await tester.pumpAndSettle();
    await tester.tap(actions);
    await tester.pumpAndSettle();
    await tester
        .tap(find.widgetWithText(PopupMenuItem<String>, 'Eliminar usuario'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Eliminar usuario'));
    await tester.pumpAndSettle();
    expect(
        repository.listDemo().any((user) => user.id == 'demo-user-5'), isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('administrator can reactivate a suspended user in the UI',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 900);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final repository = UsuariosRepository();
    await tester.pumpWidget(ProviderScope(
      overrides: [
        usuariosDemoModeProvider.overrideWith((ref) => true),
        usuariosRepositoryProvider.overrideWith((ref) => repository),
      ],
      child: MaterialApp(
        theme: AppTheme.light,
        home: const Scaffold(body: UsuariosPage()),
      ),
    ));
    await tester.pumpAndSettle();
    final actions = find.byTooltip('Acciones para Mónica Ruiz');
    await tester.ensureVisible(actions);
    await tester.tap(actions);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Activar usuario'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Activar usuario'));
    await tester.pumpAndSettle();
    expect(
        repository
            .listDemo()
            .singleWhere((user) => user.id == 'demo-user-5')
            .activo,
        isTrue);
    expect(tester.takeException(), isNull);
  });
}
