import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:h3ga_finanzas/app/theme/app_theme.dart';
import 'package:h3ga_finanzas/core/network/api_client.dart';
import 'package:h3ga_finanzas/core/storage/token_storage.dart';
import 'package:h3ga_finanzas/core/widgets/app_metric_card.dart';
import 'package:h3ga_finanzas/modules/auth/auth.dart';
import 'package:h3ga_finanzas/modules/contratos/views/pages/servicio_detalle_page.dart';
import 'package:h3ga_finanzas/modules/pagos/models/pago_programado_model.dart';
import 'package:h3ga_finanzas/modules/pagos/views/pages/pagos_programados_page.dart';
import 'package:h3ga_finanzas/modules/pagos/views/widgets/scheduled_payment_dialog.dart';
import 'package:intl/date_symbol_data_local.dart';

const codes = ['M10', 'M40', 'M40R', 'APD'];
final services = [
  for (final (i, code) in codes.indexed)
    {'id': i + 1, 'codigo_folio': code, 'nombre': code}
];
final contracts = [
  for (final (i, s) in services.indexed)
    for (final active in [true, false])
      {
        'id': 'c$i-$active',
        'cliente_id': 'cliente$i',
        'asesor_id': 'asesor',
        'servicio_id': s['id'],
        'folio': 'FOLIO-$i-$active',
        'fecha_contrato': '2026-12-01',
        'creado_en': '2026-12-01',
        'estado_contrato_id': 1,
        'clientes': {'nombre': 'Cliente $i'},
        'servicios': s,
        'estados_contratos': {'nombre': active ? 'Activo' : 'Finalizado'}
      }
];
final schedules = [
  for (final c in contracts)
    for (final state in ['Pendiente', 'Vencido', 'Cubierto', 'Cancelado'])
      {
        'id': "${c['id']}-$state",
        'contrato_id': c['id'],
        'contratos': c,
        'numero_pago': 1,
        'estado_operativo': {'nombre': state},
        'saldo_pendiente_confirmado': state == 'Pendiente' ? '20.25' : '0',
        'fecha_vencimiento': '2026-12-20',
        'pagos': <Object>[],
      }
];

class _Auth extends AuthController {
  _Auth()
      : super(AuthRepository(Dio(), const TokenStorage(FlutterSecureStorage())),
            demoMode: true, demoRole: UserRole.administrador) {
    state = const AsyncData(AuthSessionModel(
        id: 'u',
        name: 'Sesión',
        email: 'user@example.test',
        role: UserRole.administrador));
  }
}

Future<void> mount(WidgetTester tester, Widget page, double width) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, 900);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final dio = Dio()
    ..interceptors.add(InterceptorsWrapper(onRequest: (request, handler) {
      final path = request.path;
      if (path.startsWith('/finanzas/pagos-programados/')) {
        handler.resolve(Response(
          requestOptions: request,
          data: schedules
              .singleWhere((item) => item['id'] == path.split('/').last),
        ));
        return;
      }
      final rows = switch (path) {
        '/finanzas/contratos' => contracts,
        '/finanzas/catalogos/servicios' => services,
        '/finanzas/pagos-programados' => schedules,
        '/finanzas/pagos' => <Object>[],
        _ => null
      };
      final page = request.queryParameters['page'] as int? ?? 1;
      final body = rows == null
          ? services[int.parse(path.split('/').last) - 1]
          : {
              'data': rows.skip((page - 1) * 5).take(5).toList(),
              'pagination': {
                'total': rows.length,
                'page': page,
                'totalPages': (rows.length / 5).ceil()
              }
            };
      handler.resolve(Response(requestOptions: request, data: body));
    }));
  await tester.pumpWidget(ProviderScope(overrides: [
    authControllerProvider.overrideWith((_) => _Auth()),
    apiClientProvider.overrideWithValue(dio)
  ], child: MaterialApp(theme: AppTheme.light, home: Scaffold(body: page))));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() => initializeDateFormatting('es_MX'));

  testWidgets(
      'el aviso abre el detalle exacto aunque esté fuera de la primera página',
      (tester) async {
    await mount(tester,
        const PagosProgramadosPage(notificationId: 'c3-false-Vencido'), 390);
    expect(find.text('Cobro 1'), findsOneWidget);
    expect(find.text('FOLIO-3-false · Cliente 3'), findsOneWidget);
    expect(tester.takeException(), isNull);
  }, tags: 'api-mode');

  for (final width in [390.0, 768.0, 1366.0]) {
    testWidgets('combines schedule search, status, service and pages at $width',
        (tester) async {
      await mount(tester, const PagosProgramadosPage(), width);
      Future<void> tap(Finder f) async {
        await tester.ensureVisible(f);
        await tester.tap(f);
        await tester.pumpAndSettle();
      }

      expect(find.text('Mostrando 1–5 de 32 obligaciones'), findsOneWidget);
      await tap(find.byTooltip('Página siguiente'));
      expect(find.text('Mostrando 6–10 de 32 obligaciones'), findsOneWidget);
      await tester.ensureVisible(find.byType(TextField).first);
      await tester.enterText(find.byType(TextField).first, 'fOLio-3');
      await tester.pumpAndSettle();
      expect(find.text('Mostrando 1–5 de 8 obligaciones'), findsOneWidget);
      await tap(find.text('Filtros'));
      await tap(find.text('Todos los servicios').first);
      await tap(find.text('APD').last);
      await tap(find.text('Todos los estados').first);
      await tap(find.text('Cubierto').last);
      expect(find.text('Mostrando 1–2 de 2 obligaciones'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }, tags: 'api-mode');
  }
  for (final spec in [
    ('Pendiente', 0, UserRole.administrador, true),
    ('Vencido', 0, UserRole.administradorFinanciero, true),
    ('Cubierto', 0, UserRole.administrador, false),
    ('Cancelado', 0, UserRole.administrador, false),
    ('Vencido', 1, UserRole.administrador, false),
    ('Pendiente', 0, UserRole.asesor, false),
  ]) {
    testWidgets('cancellation eligibility $spec', (tester) async {
      final payment = PagoProgramadoModel.fromJson({
        ...schedules.first,
        'estado_operativo': {'nombre': spec.$1},
        'pagos': List.filled(spec.$2, const <String, Object>{})
      });
      await mount(
          tester,
          Consumer(
              builder: (context, ref, _) => TextButton(
                  onPressed: () =>
                      showScheduledPayment(context, ref, payment, spec.$3),
                  child: const Text('Abrir'))),
          390);
      await tester.tap(find.text('Abrir'));
      await tester.pumpAndSettle();
      expect(find.text(spec.$1), findsOneWidget);
      final cancel = find.widgetWithText(FilledButton, 'Cancelar obligación');
      expect(cancel, spec.$4 ? findsOneWidget : findsNothing);
      if (spec.$4) {
        await tester.ensureVisible(cancel);
        await tester.tap(cancel);
        await tester.pumpAndSettle();
        expect(find.text('Indica el motivo.'), findsOneWidget);
      }
      if (spec.$2 > 0) {
        expect(find.textContaining('tiene pagos vinculados'), findsOneWidget);
      }
      expect(tester.takeException(), isNull);
    }, tags: 'api-mode');
  }
  for (final (i, code) in codes.indexed) {
    testWidgets('service metrics for $code cover all authorized pages',
        (tester) async {
      await mount(
          tester,
          ServicioDetallePage(
              servicioClave: ['m10', 'm40', 'm40-retroactiva', 'apd'][i]),
          [390.0, 768.0, 1366.0, 390.0][i]);
      final metrics = tester
          .widgetList<AppMetricCard>(find.byType(AppMetricCard))
          .map((w) => w.value);
      expect(metrics, ['1', code == 'M40R' ? '2' : r'$40.50', '2']);
      expect(tester.takeException(), isNull);
    }, tags: 'api-mode');
  }
}
