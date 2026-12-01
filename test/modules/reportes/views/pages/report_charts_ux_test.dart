import 'package:decimal/decimal.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:h3ga_finanzas/app/theme/app_theme.dart';
import 'package:h3ga_finanzas/modules/reportes/models/report_data_model.dart';
import 'package:h3ga_finanzas/modules/reportes/models/report_filters_model.dart';
import 'package:h3ga_finanzas/modules/reportes/models/report_point_model.dart';
import 'package:h3ga_finanzas/modules/reportes/models/report_row_model.dart';
import 'package:h3ga_finanzas/modules/reportes/models/report_type_model.dart';
import 'package:h3ga_finanzas/modules/reportes/views/widgets/report_charts.dart';
import 'package:intl/date_symbol_data_local.dart';

final _filters = ReportFiltersModel(
    from: DateTime(2026, 11, 6), to: DateTime(2026, 11, 12), compare: true);
final _rows = [
  ReportRowModel(
      title: 'APD',
      amount: Decimal.parse('40.01'),
      percentage: Decimal.parse('40.01')),
  ReportRowModel(
      title: 'Modalidad 10',
      amount: Decimal.parse('30.02'),
      percentage: Decimal.parse('30.02')),
  ReportRowModel(
      title: 'Modalidad 40',
      amount: Decimal.parse('20.03'),
      percentage: Decimal.parse('20.03')),
  ReportRowModel(
      title: 'M40 Retroactiva',
      amount: Decimal.parse('9.94'),
      percentage: Decimal.parse('9.94')),
];

void main() {
  setUpAll(() => initializeDateFormatting('es_MX'));
  for (final width in [320.0, 390.0, 768.0, 1280.0]) {
    testWidgets(
        'service donut at $width retains exact amounts and supports touch and hover',
        (tester) async {
      tester.view.physicalSize = Size(width, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await _mount(
          tester,
          ReportDistributionChart(
              rows: _rows,
              filters: _filters,
              expectedTotal: Decimal.fromInt(100),
              isServiceBreakdown: true));
      final pie = tester.widget<PieChart>(find.byType(PieChart));
      expect(pie.data.sections.map((section) => section.value),
          [40.01, 30.02, 20.03, 9.94]);
      expect(pie.data.sections.map((section) => section.color).toSet(),
          hasLength(4));
      expect(find.text(r'$100.00'), findsOneWidget);
      expect(find.text('Total del periodo'), findsOneWidget);
      expect(find.text('40.01%'), findsOneWidget);
      final legendRow = find
          .ancestor(of: find.text('APD'), matching: find.byType(InkWell))
          .first;
      final rightEdge = tester.getRect(legendRow).right - 6;
      expect(tester.getRect(find.text(r'$40.01 MXN')).right,
          closeTo(rightEdge, .01));
      expect(
          tester.getRect(find.text('40.01%')).right, closeTo(rightEdge, .01));
      expect(tester.widget<Text>(find.text(r'$40.01 MXN')).textAlign,
          TextAlign.end);
      expect(tester.widget<Text>(find.text('40.01%')).textAlign, TextAlign.end);
      await tester.tap(find.text('APD'));
      await tester.pumpAndSettle();
      expect(
          find.text(
              'APD\n\$40.01 MXN\n40.01% del total\n06/11/2026 – 12/11/2026'),
          findsNothing);
      expect(find.text(r'$40.01 MXN'), findsOneWidget);
      expect(find.text('40.01%'), findsOneWidget);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      await mouse.moveTo(tester.getCenter(find.text('M10')));
      await tester.pump(const Duration(seconds: 1));
      expect(find.textContaining('M10\n\$30.02 MXN'), findsNothing);
      expect(find.text(r'$30.02 MXN'), findsOneWidget);
      await mouse.removePointer();
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
      'long financial values stay complete and right aligned on a narrow card',
      (tester) async {
    tester.view.physicalSize = const Size(320, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final amount = Decimal.parse('123456789012345678.91');
    await _mount(
        tester,
        ReportDistributionChart(rows: [
          ReportRowModel(
              title: 'APD', amount: amount, percentage: Decimal.fromInt(100)),
        ], filters: _filters, expectedTotal: amount, isServiceBreakdown: true));
    final value = find.text(r'$123,456,789,012,345,678.91 MXN');
    expect(value, findsOneWidget);
    final text = tester.widget<Text>(value);
    expect(text.maxLines, isNull);
    expect(text.overflow, isNot(TextOverflow.ellipsis));
    expect(text.textAlign, TextAlign.end);
    final row = find
        .ancestor(of: find.text('APD'), matching: find.byType(InkWell))
        .first;
    final right = tester.getRect(row).right - 6;
    expect(tester.getRect(value).right, closeTo(right, .01));
    expect(tester.getRect(find.text('100%')).right, closeTo(right, .01));
    expect(tester.takeException(), isNull);
  });

  testWidgets('empty, zero and inconsistent donut values have explicit states',
      (tester) async {
    await _mount(
        tester,
        ReportDistributionChart(
            rows: const [],
            filters: _filters,
            expectedTotal: Decimal.zero,
            isServiceBreakdown: true));
    expect(find.text('Sin importes para el periodo.'), findsOneWidget);
    await _mount(
        tester,
        ReportDistributionChart(
            rows: [ReportRowModel(title: 'APD', amount: Decimal.zero)],
            filters: _filters,
            expectedTotal: Decimal.zero,
            isServiceBreakdown: true));
    expect(find.text('Sin ingresos para distribuir en el periodo.'),
        findsOneWidget);
    await _mount(
        tester,
        ReportDistributionChart(
            rows: _rows,
            filters: _filters,
            expectedTotal: Decimal.fromInt(90),
            isServiceBreakdown: true));
    expect(
        find.text('El desglose recibido no coincide con el total del periodo.'),
        findsOneWidget);
    expect(find.text(r'$90.00'), findsOneWidget);
    expect(
        tester
            .widget<PieChart>(find.byType(PieChart))
            .data
            .sections
            .first
            .value,
        40.01);
  });

  for (final granularity in ['Semanal', 'Mensual', 'Anual']) {
    testWidgets(
        '$granularity comparison uses both real series with common scale and named tooltips',
        (tester) async {
      final labels = switch (granularity) {
        'Mensual' => ['2026-11', '2026-10'],
        'Anual' => ['2026', '2025'],
        _ => ['2026-11-06', '2026-10-30'],
      };
      final report = ReportDataModel(
          type: ReportType.ingresos,
          total: Decimal.fromInt(100),
          rows: const [],
          variation: Decimal.fromInt(-50),
          comparisonTotal: Decimal.fromInt(200),
          points: [
            ReportPointModel(label: labels.first, amount: Decimal.fromInt(100))
          ],
          comparisonPoints: [
            ReportPointModel(label: labels.last, amount: Decimal.fromInt(200))
          ]);
      await _mount(
          tester,
          ReportIncomeChart(
              report: report,
              filters: _filters.copyWith(granularity: granularity),
              points: report.points));
      final data = tester.widget<LineChart>(find.byType(LineChart)).data;
      expect(data.lineBarsData, hasLength(2));
      expect(data.lineBarsData.last.dashArray, [6, 4]);
      expect(data.maxY, greaterThan(200));
      expect(data.lineBarsData.first.spots.single.y, 100);
      expect(data.lineBarsData.last.spots.single.y, 200);
      final tips = data.lineTouchData.touchTooltipData.getTooltipItems([
        LineBarSpot(
            data.lineBarsData.first, 0, data.lineBarsData.first.spots.single),
        LineBarSpot(
            data.lineBarsData.last, 1, data.lineBarsData.last.spots.single),
      ]);
      expect(tips.first!.text, startsWith('Periodo actual\n'));
      expect(tips.last!.text, startsWith('Periodo anterior\n'));
      expect(tips.last!.text, contains(r'$200.00 MXN'));
      expect(find.text('Diferencia  -\$100.00 MXN'), findsOneWidget);
      expect(find.text('-50.0%'), findsOneWidget);
      expect(find.text('Periodo anterior'), findsNWidgets(2));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
      'total-only comparison shows increase without inventing a line, missing base stays unknown',
      (tester) async {
    final points = [
      ReportPointModel(label: '2026', amount: Decimal.fromInt(150))
    ];
    final report = ReportDataModel(
        type: ReportType.ingresos,
        total: Decimal.fromInt(150),
        rows: const [],
        points: points,
        comparisonTotal: Decimal.fromInt(100),
        variation: Decimal.fromInt(50));
    await _mount(tester,
        ReportIncomeChart(report: report, filters: _filters, points: points));
    expect(tester.widget<LineChart>(find.byType(LineChart)).data.lineBarsData,
        hasLength(1));
    expect(find.text('Diferencia  +\$50.00 MXN'), findsOneWidget);
    expect(find.text('+50.0%'), findsOneWidget);
    final missing = ReportDataModel(
        type: ReportType.ingresos, total: Decimal.fromInt(150), rows: const []);
    await _mount(tester,
        ReportIncomeChart(report: missing, filters: _filters, points: points));
    expect(find.text('Sin datos suficientes para comparar'), findsOneWidget);
    expect(find.text('0.0%'), findsNothing);
  });

  testWidgets(
      'destination resources group beneficiaries and derive shares from the global total',
      (tester) async {
    await _mount(
        tester,
        ReportDistributionChart(
            filters: _filters,
            expectedTotal: Decimal.fromInt(200),
            rows: [
              ReportRowModel(
                  title: 'Empresa',
                  amount: Decimal.fromInt(100),
                  percentage: Decimal.fromInt(50)),
              ReportRowModel(
                  title: 'IMSS',
                  amount: Decimal.fromInt(60),
                  percentage: Decimal.fromInt(30)),
              ReportRowModel(
                  title: 'Asesor',
                  amount: Decimal.fromInt(25),
                  subtitle: 'Persona uno'),
              ReportRowModel(
                  title: 'Asesor',
                  amount: Decimal.fromInt(15),
                  subtitle: 'Persona dos'),
            ]));
    expect(
        find.text('Remanente que corresponde a la empresa.'), findsOneWidget);
    expect(find.textContaining('modalidades compatibles'), findsOneWidget);
    expect(find.text(r'$100.00 MXN  ·  50%'), findsOneWidget);
    expect(find.text(r'$40.00 MXN  ·  20%'), findsOneWidget);
    expect(find.text('Asesor'), findsOneWidget);
    expect(find.textContaining('Persona uno'), findsNothing);
    expect(find.textContaining('Persona dos'), findsNothing);
    expect(find.byType(BarChart), findsNWidgets(3));
    final amounts = tester
        .widgetList<BarChart>(find.byType(BarChart))
        .map((chart) => chart.data.barGroups.single.barRods.single.toY);
    expect(amounts, [100, 60, 40]);
    await tester.tap(find.text('Asesor'));
    await tester.pumpAndSettle();
    expect(
        find.text(
            'Asesor\n\$40.00 MXN\n20% del total\n06/11/2026 – 12/11/2026'),
        findsOneWidget);
    expect(find.textContaining('contratos'), findsNothing);
    expect(find.textContaining('ventas'), findsNothing);
    expect(tester.takeException(), isNull);
  });
  testWidgets(
      'destination totals and selected details refresh with the applied period',
      (tester) async {
    final oldRows = [
      ReportRowModel(
          title: 'Asesor',
          amount: Decimal.fromInt(100),
          subtitle: 'Nombre privado')
    ];
    await _mount(
        tester,
        ReportDistributionChart(
            rows: oldRows,
            filters: _filters,
            expectedTotal: Decimal.fromInt(100)));
    await tester.tap(find.text('Asesor'));
    await tester.pumpAndSettle();
    expect(find.textContaining('06/11/2026 – 12/11/2026'), findsOneWidget);
    final next = _filters.copyWith(
        from: DateTime(2026, 11, 13), to: DateTime(2026, 11, 19));
    await _mount(
        tester,
        ReportDistributionChart(
            filters: next,
            expectedTotal: Decimal.fromInt(40),
            rows: [
              ReportRowModel(title: 'Asesor', amount: Decimal.fromInt(10)),
              ReportRowModel(title: 'Asesor', amount: Decimal.fromInt(10)),
              ReportRowModel(title: 'Empresa', amount: Decimal.fromInt(20)),
            ]));
    expect(find.textContaining('06/11/2026 – 12/11/2026'), findsNothing);
    expect(find.text(r'$20.00 MXN  ·  50%'), findsNWidgets(2));
    await tester.tap(find.text('Asesor'));
    await tester.pumpAndSettle();
    expect(
        find.text(
            'Asesor\n\$20.00 MXN\n50% del total\n13/11/2026 – 19/11/2026'),
        findsOneWidget);
    expect(find.textContaining('Nombre privado'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}

Future<void> _mount(WidgetTester tester, Widget child) async {
  await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light,
      home: Scaffold(
          body: SingleChildScrollView(
              padding: const EdgeInsets.all(16), child: child))));
  await tester.pumpAndSettle();
}
