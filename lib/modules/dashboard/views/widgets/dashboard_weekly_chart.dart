import 'dart:math' as math;

import 'package:decimal/decimal.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../../../../app/theme/app_theme.dart';
import '../../../../core/utils/money_formatter.dart';
import '../../models/dashboard_model.dart';

class DashboardWeeklyChart extends StatelessWidget {
  const DashboardWeeklyChart({required this.model, super.key});

  final DashboardModel model;

  @override
  Widget build(BuildContext context) {
    final days = dashboardWeekDays(model, DateTime.now());
    if (days.isEmpty) {
      return const Center(child: Text('Sin datos diarios para este periodo.'));
    }
    final values = days.map((day) => day.amount?.toDouble() ?? 0);
    final high = values.fold(0.0, math.max);
    final low = values.fold(0.0, math.min);
    final maxY = high > 0 ? high * 1.18 : -low * .12 + 1;
    final minY = low < 0 ? low * 1.18 : -maxY * .04;
    final interval = (maxY - minY) / 4;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          label:
              'Ingresos validados por día, MXN. ${days.map((day) => '${day.date}: ${day.description}').join('. ')}',
          child: SizedBox(
            height: 180,
            child: LayoutBuilder(builder: (context, constraints) {
              final width =
                  (constraints.maxWidth / (days.length * 2.8)).clamp(4.0, 26.0);
              return BarChart(
                BarChartData(
                  maxY: maxY,
                  minY: minY,
                  alignment: BarChartAlignment.spaceAround,
                  gridData: FlGridData(
                    drawVerticalLine: false,
                    horizontalInterval: interval,
                    getDrawingHorizontalLine: (_) =>
                        const FlLine(color: AppTheme.line),
                  ),
                  borderData: FlBorderData(show: false),
                  titlesData: FlTitlesData(
                    topTitles: const AxisTitles(),
                    leftTitles: const AxisTitles(),
                    rightTitles: const AxisTitles(),
                    bottomTitles: AxisTitles(
                        sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 36,
                      getTitlesWidget: (value, meta) {
                        final day = days[value.toInt()];
                        return SideTitleWidget(
                            meta: meta,
                            space: 5,
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(day.short,
                                    style: TextStyle(
                                        fontSize: 10,
                                        color: day.amount == null
                                            ? AppTheme.muted
                                            : AppTheme.primary,
                                        fontWeight: day.today
                                            ? FontWeight.w700
                                            : FontWeight.w500)),
                                if (day.amount == Decimal.zero)
                                  const Text('0',
                                      style: TextStyle(
                                          fontSize: 9, color: AppTheme.muted)),
                              ],
                            ));
                      },
                    )),
                  ),
                  barGroups: [
                    for (final (index, day) in days.indexed)
                      BarChartGroupData(x: index, barRods: [
                        BarChartRodData(
                          toY: day.amount?.toDouble() ?? 0,
                          color: day.today
                              ? AppTheme.primary
                              : AppTheme.secondaryDark,
                          width: width,
                          borderRadius: BorderRadius.zero,
                        ),
                      ]),
                  ],
                  barTouchData: BarTouchData(
                    touchExtraThreshold:
                        const EdgeInsets.symmetric(vertical: 8, horizontal: 3),
                    mouseCursorResolver: (_, response) => response?.spot == null
                        ? MouseCursor.defer
                        : SystemMouseCursors.click,
                    touchTooltipData: BarTouchTooltipData(
                      getTooltipColor: (_) => AppTheme.primary,
                      tooltipBorderRadius: BorderRadius.circular(8),
                      fitInsideHorizontally: true,
                      fitInsideVertically: true,
                      maxContentWidth: 175,
                      getTooltipItem: (group, index, rod, rodIndex) {
                        final day = days[index];
                        return BarTooltipItem('${day.date}\n${day.description}',
                            const TextStyle(color: Colors.white));
                      },
                    ),
                  ),
                ),
                duration: const Duration(milliseconds: 240),
                curve: Curves.easeOutCubic,
              );
            }),
          ),
        ),
        if (days.every((day) => day.amount == null))
          const Text('Sin datos diarios para este periodo.'),
      ],
    );
  }
}

typedef DashboardWeekDay = ({
  String short,
  String date,
  Decimal? amount,
  bool today,
  String description
});

List<DashboardWeekDay> dashboardWeekDays(DashboardModel model, DateTime now) {
  const names = ['Vie', 'Sáb', 'Dom', 'Lun', 'Mar', 'Mié', 'Jue'];
  final start = model.weeklyStart;
  if (start == null) {
    // The demo fixture supplies weekday labels only.
    if (model.weeklyIncome.length != 7 ||
        model.weeklyIncome.any((point) => point.label.length != 1)) {
      return const [];
    }
    return [
      for (final (index, point) in model.weeklyIncome.indexed)
        (
          short: names[index],
          date: names[index],
          amount: point.amount,
          today: false,
          description: '${MoneyFormatter.format(point.amount)} MXN'
        ),
    ];
  }
  if (start.weekday != DateTime.friday) return const [];

  // America/Cancun uses UTC−05:00 year-round. Keep the server's civil dates as-is.
  final cancun = now.toUtc().subtract(const Duration(hours: 5));
  final today = DateTime.utc(cancun.year, cancun.month, cancun.day);
  final amounts = {
    for (final point in model.weeklyIncome)
      dashboardCivilDate(point.label): point.amount,
  };
  return List.generate(7, (index) {
    final date = start.add(Duration(days: index));
    final future = date.isAfter(today);
    final amount = future ? null : amounts[date];
    return (
      short: names[index],
      date: '${names[index]} ${MoneyFormatter.formatDate(date)}',
      amount: amount,
      today: date == today,
      description: amount != null
          ? '${MoneyFormatter.format(amount)} MXN'
          : future
              ? 'Día futuro'
              : 'Sin datos',
    );
  });
}
