import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:h3ga_finanzas/app/theme/app_theme.dart';
import 'package:h3ga_finanzas/core/storage/token_storage.dart';
import 'package:h3ga_finanzas/modules/auth/auth.dart';
import 'package:h3ga_finanzas/modules/pagos/pagos.dart';
import 'package:h3ga_finanzas/modules/validacion/validacion.dart';
import 'package:intl/date_symbol_data_local.dart';

Future<void> main() async {
  await initializeDateFormatting('es_MX');

  for (final width in [390.0, 768.0, 1024.0, 1366.0, 1920.0]) {
    testWidgets('validation decision actions stay usable at $width',
        (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 920);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final payment = PagosDemoFixtures.payments
          .firstWhere((p) => p.id == 'demo-payment-3')
          .withReview(
              estadoPagoId: 10,
              estado: 'Pendiente de autorización',
              historyEntry: '10/12/2026 · 14:56 h · Pendiente de autorización');
      await tester.pumpWidget(ProviderScope(
          overrides: [
            authControllerProvider.overrideWith(
                (ref) => _ValidationAuthController(UserRole.administrador)),
            pagoDetailProvider.overrideWith((ref, id) async => payment),
          ],
          child: const MaterialApp(
              home: Scaffold(
                  body: ValidacionDetallePage(paymentId: 'demo-payment-3')))));
      await tester.pumpAndSettle();
      final approve = find.text('Aprobar pago');
      final reject = find.text('Rechazar pago');
      expect(approve, findsOneWidget);
      expect(reject, findsOneWidget);
      if (width >= 1024) {
        final positiveButton = find
            .ancestor(of: approve, matching: find.byType(FilledButton))
            .first;
        final negativeButton = find
            .ancestor(of: reject, matching: find.byType(FilledButton))
            .first;
        expect(tester.getCenter(positiveButton).dy,
            tester.getCenter(negativeButton).dy);
      }
      await tester.ensureVisible(reject);
      await tester.tap(reject);
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('validation queue adapts on compact and expanded screens',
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
                .overrideWith((ref) => _ValidationAuthController()),
            pagosControllerProvider.overrideWith((ref, role) =>
                PagosController(PagosRepository(), role, demoMode: true)),
          ],
          child: MaterialApp(
            theme: AppTheme.light,
            home: const Scaffold(body: ValidacionPage()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Bandeja de validación'), findsOneWidget);
      expect(find.text('Carlos Mendoza Ruiz'), findsWidgets);
      expect(tester.takeException(), isNull, reason: 'viewport $size');
    }
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}

class _ValidationAuthController extends AuthController {
  _ValidationAuthController([UserRole role = UserRole.administradorFinanciero])
      : super(
          AuthRepository(Dio(), const TokenStorage(FlutterSecureStorage())),
          demoMode: true,
          demoRole: role,
        ) {
    state = AsyncData(
      AuthSessionModel(
        id: 'test-finance-admin',
        name: 'Admin financiero prueba',
        email: 'finance-admin@example.test',
        role: role,
      ),
    );
  }
}
