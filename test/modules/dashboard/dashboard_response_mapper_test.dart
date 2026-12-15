import 'dart:async';

import 'package:decimal/decimal.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:h3ga_finanzas/core/network/finanzas_api.dart';
import 'package:h3ga_finanzas/modules/auth/auth.dart';
import 'package:h3ga_finanzas/modules/dashboard/dashboard.dart';
import 'package:h3ga_finanzas/modules/dashboard/presentation/dashboard_response_mapper.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'support/dashboard_api_fixture.dart';

void main() {
  setUpAll(() => initializeDateFormatting('es_MX'));
  final now = DateTime.utc(2026, 12, 3, 18);

  DashboardModel map(Map<String, dynamic> body) =>
      DashboardResponseMapper.fromResponse(body, now: now);

  test(
      'real metrics retain demo labels, icons and tones using distinct API fields',
      () {
    final real = map(dashboardApiFixture());
    final demo = DashboardDemoFixtures.forRole(UserRole.administrador);
    expect(real.metrics.map((m) => (m.label, m.icon, m.tone)),
        demo.metrics.map((m) => (m.label, m.icon, m.tone)));
    expect(real.metrics.map((m) => m.value),
        [r'$1,000.05', r'$88,050.00', '8 pagos', '32', r'$164,820.37']);
    expect(real.metrics.map((m) => m.detail), [
      '+25% vs. periodo anterior',
      '42 pagos pendientes',
      r'$127,450.25 por revisar',
      'Finalización no disponible',
      'Periodo actual'
    ]);
    expect(real.totalValidated, Decimal.parse('1000.05'));
    expect(real.metrics.last.value, isNot(contains('9,999,999')));
    expect(real.attentionItems.map((t) => t.title),
        ['8 pagos por validar', '4 pagos vencidos']);
    expect(real.attentionItems.first.route, '/validacion');
    expect(real.attentionItems.last.route, '/pagos-programados?estado=Vencido');
    expect(
        demo.attentionItems
            .firstWhere((item) => item.title.contains('pagos vencidos'))
            .route,
        '/pagos-programados?estado=Vencido');
    expect(real.attentionItems.last.detail, r'Saldo total de $58,900.20');
    expect(real.attentionCount, 12);
    expect(real.periodLabel, 'Semana actual · viernes a jueves');
  });

  test(
      'service presentation ignores numeric IDs and preserves API amounts and percentages',
      () {
    final result = map(dashboardApiFixture()).serviceBreakdown;
    expect(result.map((s) => s.label),
        ['Modalidad 40', 'APD', 'Modalidad 10', 'M40 Retroactiva']);
    expect(
        result.map((s) => s.amount.toString()), ['500.05', '250', '200', '50']);
    expect(result.map((s) => s.percentage.toString()), ['50', '25', '20', '5']);
    expect(result.fold(Decimal.zero, (sum, item) => sum + item.amount),
        Decimal.parse('1000.05'));
    final body = dashboardApiFixture();
    (body['ingresos_por_servicio'] as Map<String, dynamic>)['servicios'] = [
      {
        'nombre': 'Nombre externo',
        'codigo_folio': 'M40',
        'monto': '12.30',
        'porcentaje': '1.23'
      },
      {
        'nombre': 'Servicio adicional real',
        'monto': '3.40',
        'porcentaje': null
      },
    ];
    final subset = map(body).serviceBreakdown;
    expect(subset.map((s) => s.label),
        ['Modalidad 40', 'Servicio adicional real']);
    expect(subset.last.percentage, isNull);
    expect(subset.length, 2); // Never fabricate absent catalogue services.
  });

  test(
      'API zero services render zero percentages only when the total is known zero',
      () {
    final body = dashboardApiFixture();
    body['ingresos_por_servicio'] = {
      'total_validado': '0.00',
      'servicios': [
        {'nombre': 'Modalidad 10', 'monto': '0.00', 'porcentaje': null}
      ]
    };
    final result = map(body).serviceBreakdown;
    expect(result.single.label, 'Modalidad 10');
    expect(result.single.amount, Decimal.zero);
    expect(result.single.percentage, Decimal.zero);
  });

  test(
      'upcoming entries use civil date, actual balance and available instalment details',
      () {
    final real = map(dashboardApiFixture());
    final item = real.collections.single;
    expect(item.dueDate, DateTime.utc(2026, 12, 4));
    expect(item.client, 'Cliente API');
    expect(item.service, 'Modalidad 40');
    expect(item.description, 'Mensualidad 7 de 12 · M40202600001');
    expect(item.contractId, upcomingContractId);
    expect(item.amount, Decimal.parse('10000.55'));
    expect(real.metrics[1].detail,
        '42 pagos pendientes'); // Not the paginated list length.
  });

  test('activity is readable without inventing a state, person or amount', () {
    final real = map(dashboardApiFixture());
    expect(real.recentActivity.map((a) => a.title), [
      'Estado de pago actualizado',
      'Evidencia recibida',
      'Contrato creado'
    ]);
    expect(real.recentActivity.map((a) => a.elapsed),
        ['Hace 12 min', 'Hace 34 min', '23/11/2026 16:42']);
    expect(real.recentActivity.last.kind, DashboardActivityKind.neutral);
    expect(real.recentActivity.first.detail, 'Contrato M40202600001');
    final body = dashboardApiFixture();
    (body['actividad_reciente'] as Map<String, dynamic>)['items'] = [
      {
        'tipo': 'unknown_table',
        'folio': 'd1352972-caae-4453-ab3e-7f217ea81110',
        'ocurrido_en': 'invalid'
      },
      {
        'tipo': {'json': true},
        'folio': {'json': true},
        'ocurrido_en': null
      },
    ];
    for (final item in map(body).recentActivity) {
      expect(item.title, 'Movimiento registrado');
      expect(item.detail, 'Sin referencia disponible');
      expect(item.elapsed, 'Fecha no disponible');
    }
  });

  test(
      'missing and partial data are not converted into fictional financial zeros',
      () {
    final body = dashboardApiFixture();
    final indicators = body['indicadores'] as Map<String, dynamic>;
    indicators['por_cobrar_completo'] = false;
    indicators['comisiones_generadas'] = null;
    indicators['variacion_periodo_porcentaje'] = null;
    indicators['variacion_motivo'] = 'sin_base_comparable';
    (body['proximos_cobros'] as Map<String, dynamic>)['items'] =
        <Map<String, dynamic>>[];
    final real = map(body);
    expect(real.metrics.first.detail, 'Sin periodo comparable');
    expect(real.periodChange, isNull);
    expect(real.metrics[1].detail, 'Saldo conocido parcial');
    expect(real.metrics.last.value, 'No disponible');
    expect(real.collections, isEmpty);
    expect(map({}).totalValidated, isNull);
    expect(map({}).metrics.first.value, 'No disponible');
  });

  test(
      'week and calendar labels respect Cancun midnight across UTC day boundaries',
      () {
    final body = dashboardApiFixture();
    expect(
        DashboardResponseMapper.fromResponse(body,
                now: DateTime.utc(2026, 12, 4, 4, 59))
            .periodLabel,
        'Semana actual · viernes a jueves');
    expect(
        DashboardResponseMapper.fromResponse(body,
                now: DateTime.utc(2026, 12, 4, 5))
            .periodLabel,
        '27/11/2026–03/12/2026 · viernes a jueves');
    expect(dashboardCancunTime(DateTime.utc(2026, 12, 4, 4)).day, 3);
  });

  test(
      'advisor uses personal presentation and never infers corrections from rejected payments',
      () {
    final real = map(dashboardApiFixture(advisor: true));
    final demo = DashboardDemoFixtures.forRole(UserRole.asesor);
    expect(real.isAdvisor, isTrue);
    expect(real.metrics.map((m) => (m.label, m.icon, m.tone)),
        demo.metrics.map((m) => (m.label, m.icon, m.tone)));
    expect(real.metrics[0].value, 'No disponible');
    expect(real.metrics[2].value, 'No disponible');
    expect(real.metrics[3].value, 'No disponible');
    expect(real.metrics.last.value, r'$164,820.37');
    expect(
        real.advisorAgenda.map((t) => t.route), isNot(contains('/validacion')));
    expect(real.advisorPriorities.single.title, 'Cliente API');
  });

  test(
      'overlapping controller refreshes reuse one real GET and errors never fall back to demo',
      () async {
    var requests = 0;
    var fail = false;
    final gate = Completer<void>();
    final dio = Dio()
      ..interceptors
          .add(InterceptorsWrapper(onRequest: (request, handler) async {
        requests++;
        await gate.future;
        if (fail) {
          handler.reject(DioException(requestOptions: request));
        } else {
          handler.resolve(
              Response(requestOptions: request, data: dashboardApiFixture()));
        }
      }));
    final controller = DashboardController(
        DashboardRepository(demoMode: false, api: FinanzasApi(dio)),
        UserRole.administrador);
    addTearDown(controller.dispose);
    final first = controller.load();
    final second = controller.load();
    gate.complete();
    await Future.wait([first, second]);
    expect(requests, 1);
    expect(controller.state.requireValue!.metrics.first.value, r'$1,000.05');
    fail = true;
    await controller.load();
    expect(requests, 2);
    expect(controller.state.hasError, isTrue);
    expect(controller.state.valueOrNull, isNull);
  });
}
