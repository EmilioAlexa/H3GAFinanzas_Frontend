import 'package:decimal/decimal.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:h3ga_finanzas/app/theme/app_theme.dart';
import 'package:h3ga_finanzas/core/storage/token_storage.dart';
import 'package:h3ga_finanzas/modules/auth/auth.dart';
import 'package:h3ga_finanzas/modules/cortes/controllers/cortes_controller.dart';
import 'package:h3ga_finanzas/modules/cortes/models/cut_commission_line_model.dart';
import 'package:h3ga_finanzas/modules/cortes/models/cut_history_model.dart';
import 'package:h3ga_finanzas/modules/cortes/models/cut_model.dart';
import 'package:h3ga_finanzas/modules/cortes/models/cut_movement_model.dart';
import 'package:h3ga_finanzas/modules/cortes/views/pages/corte_detalle_page.dart';
import 'package:h3ga_finanzas/modules/cortes/views/pages/corte_preparacion_page.dart';
import 'package:intl/date_symbol_data_local.dart';

void main() {
  testWidgets('demo retains its sample distributions and summary',
      (tester) async {
    await initializeDateFormatting('es_MX');
    _viewport(tester, 1366);
    await tester.pumpWidget(_app(() => _cut()));
    await tester.pumpAndSettle();
    expect(find.textContaining('Ejemplos de snapshots'), findsOneWidget);
    expect(find.textContaining('486,300'), findsOneWidget);
    expect(tester.takeException(), isNull);
  }, tags: 'demo-mode');

  for (final width in [390.0, 768.0, 1024.0, 1366.0, 1920.0]) {
    testWidgets(
        'closed cut displays stored resources, groups and history at $width',
        (tester) async {
      _viewport(tester, width);
      await tester.pumpWidget(_app(() => _cut(hasPayments: true)));
      await tester.pumpAndSettle();
      expect(find.text('Del 13/11/2026 al 19/11/2026'), findsOneWidget);
      expect(find.text('Dispersión de recursos del corte'), findsOneWidget);
      expect(find.textContaining('Ejemplos de snapshots'), findsNothing);
      expect(find.text('Empresa'), findsOneWidget);
      expect(find.textContaining('Transferencia registrada'), findsOneWidget);
      expect(
          find.textContaining('Sin registro de transferencia'), findsOneWidget);
      expect(find.text('Persona de prueba'), findsOneWidget);
      expect(find.text('1 pago · 100.00%'), findsNWidgets(2));
      expect(find.text('Cierre del corte'), findsOneWidget);
      expect(find.textContaining('14/11/2026 · 04:59 h'), findsWidgets);
      expect(find.text('Cerrar corte'), findsNothing);
      expect(tester.takeException(), isNull);
    }, tags: 'api-mode');
  }

  testWidgets('cancelled empty cut has its void panels and no sample amounts',
      (tester) async {
    _viewport(tester, 390);
    await tester.pumpWidget(_app(() => _cut()));
    await tester.pumpAndSettle();
    expect(find.text('Cancelado'), findsOneWidget);
    expect(find.text('Sin pagos incluidos en este corte.'), findsNWidgets(2));
    expect(find.text('Sin comisiones asociadas a los movimientos incluidos.'),
        findsOneWidget);
    expect(
        find.text('Sin eventos registrados para este corte.'), findsOneWidget);
    expect(find.textContaining('486,300'), findsNothing);
    expect(find.text('Cancelar corte'), findsNothing);
    expect(tester.takeException(), isNull);
  }, tags: 'api-mode');

  testWidgets('network error retries the same cut', (tester) async {
    var calls = 0;
    await tester.pumpWidget(_app(() {
      if (++calls == 1) throw StateError('Sin conexión');
      return _cut();
    }));
    await tester.pumpAndSettle();
    expect(find.text('No se pudo cargar el corte'), findsOneWidget);
    await tester.tap(find.text('Reintentar'));
    await tester.pumpAndSettle();
    expect(calls, 2);
    expect(find.text('Cancelado'), findsOneWidget);
  }, tags: 'api-mode');

  testWidgets('pending commission warning disables cut generation', (tester) async {
    await initializeDateFormatting('es_MX');
    _viewport(tester, 390);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        authControllerProvider.overrideWith((_) => _Auth()),
        corteDetailProvider.overrideWith((ref, id) async => _cut(
              state: 'En preparación',
              canGenerate: false,
              generationBlockMessage:
                  'No se puede generar el corte todavía. Revisa las dispersiones pendientes.',
            )),
      ],
      child: MaterialApp(
        theme: AppTheme.light,
        home: const Scaffold(body: CortePreparacionPage(cutId: 'cut')),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.textContaining('Revisa las dispersiones pendientes'), findsOneWidget);
    final confirm = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Confirmar preparación'),
    );
    expect(confirm.onPressed, isNull);
    expect(tester.takeException(), isNull);
  }, tags: 'api-mode');
}

void _viewport(WidgetTester tester, double width) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, 950);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Widget _app(CutModel Function() load) => ProviderScope(
        overrides: [
          authControllerProvider.overrideWith((_) => _Auth()),
          corteDetailProvider.overrideWith((ref, id) async => load()),
        ],
        child: MaterialApp(
            theme: AppTheme.light,
            home: const Scaffold(body: CorteDetallePage(cutId: 'cut'))));

CutModel _cut({
  bool hasPayments = false,
  String? state,
  bool canGenerate = true,
  String? generationBlockMessage,
}) {
  final amount = hasPayments ? Decimal.fromInt(100) : Decimal.zero;
  return CutModel(
      id: 'cut',
      folio: 'CF-TEST',
      periodStart: DateTime.parse('2026-11-13T05:00:00Z'),
      periodEndExclusive: DateTime.parse('2026-11-20T05:00:00Z'),
      createdAt: DateTime.utc(2026, 11, 13),
      responsible: 'Actor de prueba',
      status: state ?? (hasPayments ? 'Cerrado' : 'Cancelado'),
      totalAmount: amount,
      commissionAmount: amount,
      includedCount: hasPayments ? 1 : 0,
      commissionCount: hasPayments ? 2 : 0,
      excludedCount: 0,
      includedAmount: amount,
      excludedAmount: Decimal.zero,
      movements: [
        if (hasPayments)
          CutMovementModel(
              id: 'payment',
              paymentFolio: 'RECIBO',
              clientName: 'Cliente de prueba',
              serviceName: 'APD',
              serviceId: 2,
              advisorName: 'Persona de prueba',
              advisorId: 'advisor',
              paymentMethod: 'Efectivo',
              paymentDate: DateTime.utc(2026, 11, 13),
              amount: amount,
              included: true,
              distribution: [
                CutCommissionLineModel(
                    destination: 'Asesor',
                    amount: Decimal.fromInt(20),
                    percentage: Decimal.fromInt(20),
                    status: 'Dispersada',
                    confirmedAt: DateTime.parse('2026-11-14T09:59:00Z')),
                CutCommissionLineModel(
                    destination: 'Empresa',
                    amount: Decimal.fromInt(80),
                    percentage: Decimal.fromInt(80),
                    status: 'Pendiente de dispersión'),
              ]),
      ],
      history: [
        if (hasPayments)
          CutHistoryModel(
              previousStatus: 'Abierto',
              status: 'Cerrado',
              actor: 'Actor de prueba',
              at: DateTime.parse('2026-11-14T09:59:00Z'),
              comment: 'Cierre de prueba'),
      ],
      canGenerate: canGenerate,
      generationBlockMessage: generationBlockMessage);
}

class _Auth extends AuthController {
  _Auth()
      : super(AuthRepository(Dio(), const TokenStorage(FlutterSecureStorage())),
            demoMode: true, demoRole: UserRole.administrador) {
    state = const AsyncData(AuthSessionModel(
        id: 'a',
        name: 'Administración',
        email: 'test@example.test',
        role: UserRole.administrador));
  }
}
