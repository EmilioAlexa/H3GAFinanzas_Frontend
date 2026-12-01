import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:h3ga_finanzas/app/theme/app_theme.dart';
import 'package:h3ga_finanzas/modules/reportes/controllers/reportes_controller.dart';
import 'package:h3ga_finanzas/modules/reportes/repositories/reportes_repository.dart';
import 'package:h3ga_finanzas/modules/reportes/views/pages/reportes_page.dart';
import 'package:intl/date_symbol_data_local.dart';

void main() {
  setUpAll(() => initializeDateFormatting('es_MX'));

  for (final width in [390.0, 1366.0, 1920.0]) {
    testWidgets('donut interactions keep the card stable at $width',
        (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      tester.view.physicalSize = Size(width, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(ProviderScope(
          overrides: [
            reportesRepositoryProvider.overrideWith(
                (ref) => const ReportesRepository(demoMode: true)),
            reportesControllerProvider
                .overrideWith((ref) => ReportesController(demoMode: true)),
          ],
          child: MaterialApp(
              theme: AppTheme.light,
              home: const Scaffold(body: ReportesPage()))));
      await tester.pumpAndSettle();
      final panel = find.byKey(const ValueKey('reports-service-panel'));
      final pie = find.byType(PieChart);
      await tester.ensureVisible(pie);
      await tester.pumpAndSettle();
      final initialPanel = tester.getRect(panel);
      final initialPieSize = tester.getSize(pie);
      final initialData = tester.widget<PieChart>(pie).data;
      final total =
          initialData.sections.fold(0.0, (sum, section) => sum + section.value);
      const labels = ['M40', 'APD', 'M10', 'M40R'];
      const amounts = [
        r'$1,081,556.00 MXN',
        r'$882,322.00 MXN',
        r'$597,702.00 MXN',
        r'$284,620.00 MXN'
      ];
      const percentages = ['38%', '31%', '21%', '10%'];
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      var degrees = initialData.startDegreeOffset;
      for (var index = 0; index < labels.length; index++) {
        debugDefaultTargetPlatformOverride = TargetPlatform.windows;
        final sweep = initialData.sections[index].value / total * 360;
        final radians = (degrees + sweep / 2) * math.pi / 180;
        final point = tester.getCenter(pie) +
            Offset(math.cos(radians), math.sin(radians)) *
                (initialPieSize.width * .35);
        degrees += sweep;
        await mouse.moveTo(point);
        await tester.pumpAndSettle();
        checkSelection(
            tester, panel, pie, labels, index, initialPanel, initialPieSize);
        await mouse.down(point);
        await mouse.up();
        await tester.pumpAndSettle();
        checkSelection(
            tester, panel, pie, labels, index, initialPanel, initialPieSize);
        await mouse.moveTo(Offset.zero);
        await tester.pumpAndSettle();
        expect(tester.getRect(panel).height, initialPanel.height);
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        final touch = await tester.startGesture(point);
        await tester.pump(const Duration(milliseconds: 150));
        await tester.pumpAndSettle();
        checkSelection(
            tester, panel, pie, labels, index, initialPanel, initialPieSize);
        await touch.up();
        await tester.pumpAndSettle();
        expect(tester.getRect(panel).height, initialPanel.height);
        for (var row = 0; row < labels.length; row++) {
          expect(find.descendant(of: panel, matching: find.text(labels[row])),
              findsOneWidget);
          expect(find.descendant(of: panel, matching: find.text(amounts[row])),
              findsOneWidget);
          expect(
              find.descendant(of: panel, matching: find.text(percentages[row])),
              findsOneWidget);
        }
        expect(find.descendant(of: panel, matching: find.byType(Tooltip)),
            findsNothing);
        expect(find.descendant(of: panel, matching: find.textContaining('\n')),
            findsNothing);
        expect(
            find.descendant(
                of: panel, matching: find.text('Total del periodo')),
            findsOneWidget);
      }
      await mouse.removePointer();
      expect(tester.getRect(panel).height, initialPanel.height);
      expect(tester.takeException(), isNull);
      debugDefaultTargetPlatformOverride = null;
    });
  }

  for (final width in [1366.0, 1440.0, 1920.0, 2560.0, 768.0, 390.0]) {
    for (final compare in [false, true]) {
      testWidgets('cards align at $width with comparison $compare',
          (tester) async {
        tester.view.physicalSize = Size(width, 1100);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.pumpWidget(ProviderScope(
            overrides: [
              reportesRepositoryProvider.overrideWith(
                  (ref) => const ReportesRepository(demoMode: true)),
              reportesControllerProvider.overrideWith((ref) =>
                  ReportesController(demoMode: true)..setCompare(compare)),
            ],
            child: MaterialApp(
                theme: AppTheme.light,
                home: const Scaffold(body: ReportesPage()))));
        await tester.pumpAndSettle();
        final income =
            tester.getRect(find.byKey(const ValueKey('reports-income-panel')));
        final service =
            tester.getRect(find.byKey(const ValueKey('reports-service-panel')));
        final pie = tester.getSize(find.byType(PieChart));
        final line = tester.widget<LineChart>(find.byType(LineChart));
        expect(pie.width, pie.height);
        if (width >= 1366) {
          expect(income.top, closeTo(service.top, .01));
          expect(income.bottom, closeTo(service.bottom, .01));
          expect(income.height, closeTo(service.height, .01));
          expect(income.width / service.width, closeTo(1.5, .01));
          expect(pie.width, 220);
          expect(income.height, lessThan(700));
          if (!compare) {
            expect(tester.getSize(find.byType(LineChart)).height,
                greaterThan(240));
          }
        } else {
          expect(service.top, greaterThanOrEqualTo(income.bottom));
          expect(pie.width, 280);
        }
        expect(line.data.lineBarsData, hasLength(1));
        expect(line.data.lineBarsData.single.spots.first.y, 260000);
        final data = line.data;
        final bar = data.lineBarsData.single;
        final tooltip = data.lineTouchData.touchTooltipData
            .getTooltipItems([LineBarSpot(bar, 0, bar.spots.first)])
            .single!
            .text;
        expect(tooltip, contains(r'$260,000.00 MXN'));
        expect(
            tester
                .widget<PieChart>(find.byType(PieChart))
                .data
                .sections
                .map((section) => section.value),
            [1081556, 882322, 597702, 284620]);
        expect(tester.takeException(), isNull);
      });
    }
  }
}

void checkSelection(WidgetTester tester, Finder panel, Finder pie,
    List<String> labels, int selected, Rect initialPanel, Size initialPieSize) {
  final sections = tester.widget<PieChart>(pie).data.sections;
  expect(sections[selected].radius,
      greaterThan(sections[(selected + 1) % sections.length].radius));
  for (var index = 0; index < labels.length; index++) {
    final label =
        find.descendant(of: panel, matching: find.text(labels[index]));
    final row = find.ancestor(of: label, matching: find.byType(InkWell)).first;
    final decoration = (tester.widget<InkWell>(row).child! as Container)
        .decoration! as BoxDecoration;
    expect(decoration.color,
        index == selected ? AppTheme.secondarySoft : Colors.transparent);
  }
  expect(tester.getRect(panel).height, initialPanel.height);
  expect(tester.getSize(pie), initialPieSize);
  expect(tester.takeException(), isNull);
}
