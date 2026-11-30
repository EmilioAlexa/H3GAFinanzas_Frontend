import 'package:dio/dio.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:h3ga_finanzas/core/network/finanzas_api.dart';
import 'package:h3ga_finanzas/modules/auth/auth.dart';
import 'package:h3ga_finanzas/modules/dashboard/repositories/dashboard_repository.dart';
import 'package:h3ga_finanzas/modules/dashboard/views/widgets/dashboard_weekly_chart.dart';
import 'package:intl/date_symbol_data_local.dart';

void main() {
  setUpAll(() => initializeDateFormatting('es_MX'));

  testWidgets(
      'week uses civil Friday through Thursday and server daily amounts',
      (tester) async {
    final requests = <RequestOptions>[];
    final dio = Dio()
      ..interceptors.add(InterceptorsWrapper(onRequest: (request, handler) {
        requests.add(request);
        handler.resolve(Response(requestOptions: request, data: {
          'periodo': {'inicio_local': '2025-01-31'},
          'indicadores': {'ingresos_periodo': '1250.05'},
          'ingresos_por_servicio': {
            'dias': [
              {'fecha': '2025-02-01', 'monto': '0.00'},
              {'fecha': '2025-01-31', 'monto': '1250.05'},
              {'fecha': '2025-02-02', 'monto': null},
              {'fecha': '2025-02-06', 'monto': '325.60'},
            ]
          },
        }));
      }));
    final model = (await tester.runAsync(() =>
        DashboardRepository(demoMode: false, api: FinanzasApi(dio))
            .load(UserRole.administrador)))!;
    expect(requests.single.path, '/finanzas/dashboard');
    final days = dashboardWeekDays(model, DateTime.utc(2025, 2, 2, 4, 59));
    expect(days.map((day) => day.short),
        ['Vie', 'Sáb', 'Dom', 'Lun', 'Mar', 'Mié', 'Jue']);
    expect(days.map((day) => day.date), [
      'Vie 31/01/2025',
      'Sáb 01/02/2025',
      'Dom 02/02/2025',
      'Lun 03/02/2025',
      'Mar 04/02/2025',
      'Mié 05/02/2025',
      'Jue 06/02/2025'
    ]);
    expect(days[0].description, r'$1,250.05 MXN');
    expect(days[1].description, r'$0.00 MXN');
    expect(days[1].today, isTrue);
    expect(days[2].description, 'Día futuro');
    expect(days.last.amount, isNull);
    final afterMidnight = dashboardWeekDays(model, DateTime.utc(2025, 2, 2, 5));
    expect(afterMidnight[2].description, 'Sin datos');

    await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: DashboardWeeklyChart(model: model))));
    final chart = tester.widget<BarChart>(find.byType(BarChart)).data;
    expect(chart.barGroups, hasLength(7));
    expect(chart.barGroups.first.barRods.single.toY, 1250.05);
    final tooltip = chart.barTouchData.touchTooltipData.getTooltipItem;
    expect(
        tooltip(chart.barGroups.first, 0, chart.barGroups.first.barRods.single,
                0)
            ?.text,
        'Vie 31/01/2025\n\$1,250.05 MXN');
    expect(tester.takeException(), isNull);
  });
}
