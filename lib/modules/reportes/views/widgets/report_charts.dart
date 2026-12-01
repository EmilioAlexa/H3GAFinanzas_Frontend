import 'dart:math' as math;

import 'package:decimal/decimal.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../../app/theme/app_theme.dart';
import '../../../../core/utils/money_formatter.dart';
import '../../models/report_data_model.dart';
import '../../models/report_filters_model.dart';
import '../../models/report_point_model.dart';
import '../../models/report_row_model.dart';
import 'destination_distribution.dart';

const _colors = [
  AppTheme.primary,
  AppTheme.secondaryDark,
  AppTheme.infoBase,
  AppTheme.gold
];
const _animation = Duration(milliseconds: 260);

String _mxn(Decimal amount) => '${MoneyFormatter.format(amount)} MXN';

class ReportIncomeChart extends StatelessWidget {
  const ReportIncomeChart(
      {required this.report,
      required this.filters,
      required this.points,
      super.key});

  final ReportDataModel report;
  final ReportFiltersModel filters;
  final List<ReportPointModel> points;

  @override
  Widget build(BuildContext context) {
    final labels = points
        .map((point) => _periodLabel(point.label, filters.granularity))
        .toList();
    final previousPoints = filters.compare &&
            points.isNotEmpty &&
            report.comparisonPoints.length == points.length
        ? report.comparisonPoints
        : const <ReportPointModel>[];
    final previousLabels = previousPoints
        .map((point) => _periodLabel(point.label, filters.granularity))
        .toList();
    final bounds =
        _bounds([...points, ...previousPoints].map((point) => point.amount));
    final interval = (bounds.max - bounds.min) / 4;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (filters.compare && points.isNotEmpty)
        Padding(
            padding: const EdgeInsets.only(bottom: AppTheme.space3),
            child: Wrap(
                spacing: AppTheme.space4,
                runSpacing: AppTheme.space2,
                children: [
                  _seriesKey('Periodo actual', AppTheme.secondaryDark, false),
                  if (previousPoints.isNotEmpty)
                    _seriesKey('Periodo anterior', AppTheme.infoBase, true),
                ])),
      if (points.isEmpty)
        const _ChartMessage('Sin ingresos disponibles para el periodo.')
      else
        Semantics(
          label:
              'Ingresos validados en MXN. ${points.indexed.map((entry) => '${labels[entry.$1].detail}: ${_mxn(entry.$2.amount)}').join('. ')}',
          child: SizedBox(
            height: 240,
            child: LayoutBuilder(builder: (context, constraints) {
              final labelCount =
                  math.max(2, (constraints.maxWidth / 76).floor());
              final step = math.max(1, (points.length / labelCount).ceil());
              return LineChart(
                LineChartData(
                  minX: points.length == 1 ? -1 : 0,
                  maxX: points.length == 1 ? 1 : (points.length - 1).toDouble(),
                  minY: bounds.min,
                  maxY: bounds.max,
                  gridData: FlGridData(
                      drawVerticalLine: false,
                      horizontalInterval: interval,
                      getDrawingHorizontalLine: (_) =>
                          const FlLine(color: AppTheme.line)),
                  borderData: FlBorderData(show: false),
                  titlesData: FlTitlesData(
                    topTitles: const AxisTitles(),
                    rightTitles: const AxisTitles(),
                    leftTitles: AxisTitles(
                        sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 52,
                      interval: interval,
                      minIncluded: false,
                      maxIncluded: false,
                      getTitlesWidget: (value, meta) => SideTitleWidget(
                          meta: meta,
                          child: Text(
                              NumberFormat.compactCurrency(
                                      locale: 'es_MX', symbol: r'$')
                                  .format(value),
                              style: const TextStyle(
                                  color: AppTheme.muted, fontSize: 10))),
                    )),
                    bottomTitles: AxisTitles(
                        sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 30,
                      interval: 1,
                      getTitlesWidget: (value, meta) {
                        final index = value.toInt();
                        if (value != index ||
                            index < 0 ||
                            index >= points.length ||
                            index % step != 0) {
                          return const SizedBox.shrink();
                        }
                        return SideTitleWidget(
                            meta: meta,
                            space: 6,
                            fitInside: SideTitleFitInsideData.fromTitleMeta(
                                meta,
                                distanceFromEdge: 0),
                            child: ConstrainedBox(
                                constraints: const BoxConstraints(maxWidth: 70),
                                child: Text(labels[index].axis,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                        color: AppTheme.muted, fontSize: 10))));
                      },
                    )),
                  ),
                  lineBarsData: [
                    LineChartBarData(
                      spots: [
                        for (final (index, point) in points.indexed)
                          FlSpot(index.toDouble(), point.amount.toDouble())
                      ],
                      color: AppTheme.secondaryDark,
                      barWidth: 3,
                      isStrokeCapRound: true,
                      dotData: FlDotData(
                          show: points.length <= 18,
                          getDotPainter: (_, __, ___, ____) =>
                              FlDotCirclePainter(
                                  radius: 3,
                                  color: AppTheme.secondaryDark,
                                  strokeColor: Colors.white,
                                  strokeWidth: 1)),
                      belowBarData: BarAreaData(
                          show: true,
                          cutOffY: 0,
                          applyCutOffY: true,
                          gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                AppTheme.secondary.withValues(alpha: .26),
                                AppTheme.secondary.withValues(alpha: .04)
                              ])),
                    ),
                    if (previousPoints.isNotEmpty)
                      LineChartBarData(
                        spots: [
                          for (final (index, point) in previousPoints.indexed)
                            FlSpot(index.toDouble(), point.amount.toDouble())
                        ],
                        color: AppTheme.infoBase,
                        barWidth: 3,
                        dashArray: [6, 4],
                        dotData: FlDotData(show: previousPoints.length == 1),
                      ),
                  ],
                  lineTouchData: LineTouchData(
                    mouseCursorResolver: (_, result) =>
                        result?.lineBarSpots?.isNotEmpty == true
                            ? SystemMouseCursors.click
                            : MouseCursor.defer,
                    touchTooltipData: LineTouchTooltipData(
                      fitInsideHorizontally: true,
                      fitInsideVertically: true,
                      tooltipBorderRadius: BorderRadius.circular(8),
                      maxContentWidth: 200,
                      getTooltipColor: (_) => AppTheme.primary,
                      getTooltipItems: (spots) => [
                        for (final spot in spots)
                          LineTooltipItem(
                              '${filters.compare ? spot.barIndex == 0 ? 'Periodo actual\n' : 'Periodo anterior\n' : ''}'
                              '${spot.barIndex == 0 ? labels[spot.spotIndex].detail : previousLabels[spot.spotIndex].detail}\n'
                              '${_mxn((spot.barIndex == 0 ? points : previousPoints)[spot.spotIndex].amount)}',
                              const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w600))
                      ],
                    ),
                  ),
                ),
                duration: _animation,
                curve: Curves.easeOutCubic,
              );
            }),
          ),
        ),
      if (filters.compare) _comparison(),
    ]);
  }

  Widget _comparison() {
    final previous = report.comparisonTotal;
    final variation = report.variation;
    final difference = previous == null ? null : report.total - previous;
    final range =
        '${MoneyFormatter.formatDate(filters.from)} – ${MoneyFormatter.formatDate(filters.to)}';
    return Container(
      margin: const EdgeInsets.only(top: AppTheme.space3),
      padding: const EdgeInsets.all(AppTheme.space3),
      decoration: BoxDecoration(
          color: AppTheme.secondarySoft,
          borderRadius: BorderRadius.circular(AppTheme.radiusSmall)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        LayoutBuilder(builder: (context, constraints) {
          final width = constraints.maxWidth < 440
              ? constraints.maxWidth
              : (constraints.maxWidth - 16) / 2;
          return Wrap(spacing: 16, runSpacing: 12, children: [
            SizedBox(
                width: width,
                child: _comparisonValue(
                    context, 'Periodo actual', _mxn(report.total), range)),
            SizedBox(
                width: width,
                child: _comparisonValue(
                    context,
                    'Periodo anterior',
                    previous == null ? 'No disponible' : _mxn(previous),
                    'Periodo equivalente anterior')),
          ]);
        }),
        const SizedBox(height: AppTheme.space3),
        if (difference != null)
          Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Icon(
                    difference < Decimal.zero
                        ? Icons.trending_down
                        : difference > Decimal.zero
                            ? Icons.trending_up
                            : Icons.trending_flat,
                    size: 20,
                    color: difference < Decimal.zero
                        ? AppTheme.danger
                        : AppTheme.secondaryDark),
                Text(
                    'Diferencia  ${difference > Decimal.zero ? '+' : ''}${_mxn(difference)}',
                    style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: difference < Decimal.zero
                            ? AppTheme.danger
                            : AppTheme.secondaryDark)),
                if (variation != null)
                  Text(
                      '${variation > Decimal.zero ? '+' : ''}${variation.toStringAsFixed(1)}%',
                      style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: variation < Decimal.zero
                              ? AppTheme.danger
                              : AppTheme.secondaryDark)),
              ]),
        if (previous == null || variation == null)
          const Padding(
              padding: EdgeInsets.only(top: 6),
              child: Text('Sin datos suficientes para comparar',
                  style: TextStyle(color: AppTheme.muted))),
        if (previous != null && report.comparisonPoints.isEmpty)
          const Padding(
              padding: EdgeInsets.only(top: 6),
              child: Text(
                  'Comparación por totales. Evolución del periodo anterior no disponible.',
                  style: TextStyle(color: AppTheme.muted, fontSize: 12))),
      ]),
    );
  }
}

class ReportDistributionChart extends StatefulWidget {
  const ReportDistributionChart(
      {required this.rows,
      required this.filters,
      this.expectedTotal,
      this.isServiceBreakdown = false,
      super.key});

  final List<ReportRowModel> rows;
  final ReportFiltersModel filters;
  final Decimal? expectedTotal;
  final bool isServiceBreakdown;

  @override
  State<ReportDistributionChart> createState() =>
      _ReportDistributionChartState();
}

class _ReportDistributionChartState extends State<ReportDistributionChart> {
  int? _selected;

  @override
  void didUpdateWidget(covariant ReportDistributionChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.rows, widget.rows) ||
        oldWidget.filters != widget.filters) {
      _selected = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final availableRows = widget.rows.where((row) => row.hasAmount).toList();
    if (availableRows.isEmpty) {
      return const _ChartMessage('Sin importes para el periodo.');
    }
    if (widget.isServiceBreakdown) return _donut(context, availableRows);
    final total = widget.expectedTotal ??
        availableRows.fold<Decimal>(
            Decimal.zero, (sum, row) => sum + row.amount);
    final rows = groupReportDestinations(availableRows, total);
    final bounds = _bounds([
      for (final row in rows) row.amount,
      total,
    ], pad: false);
    final reconciles =
        rows.fold(Decimal.zero, (sum, row) => sum + row.amount) == total;
    final range =
        '${MoneyFormatter.formatDate(widget.filters.from)} – ${MoneyFormatter.formatDate(widget.filters.to)}';
    String label(ReportRowModel row) =>
        row.title.isEmpty ? 'Destino no informado' : row.title;
    String detail(ReportRowModel row) => [
          label(row),
          _mxn(row.amount),
          if (row.percentage != null) '${row.percentage}% del total',
          range,
        ].join('\n');

    Widget item(int index) {
      final row = rows[index];
      final color = _colors[index % _colors.length];
      final selected = _selected == index;
      return Tooltip(
        message: detail(row),
        decoration: BoxDecoration(
            color: AppTheme.primary, borderRadius: BorderRadius.circular(8)),
        textStyle: const TextStyle(color: Colors.white),
        child: InkWell(
          borderRadius: BorderRadius.circular(6),
          onTap: () => setState(() => _selected = selected ? null : index),
          child: AnimatedContainer(
            duration: _animation,
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(AppTheme.space3),
            decoration: BoxDecoration(
                color: selected ? AppTheme.secondarySoft : AppTheme.surface,
                border: Border.all(
                    color: selected ? AppTheme.secondaryDark : AppTheme.line),
                borderRadius: BorderRadius.circular(AppTheme.radiusSmall)),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      spacing: 8,
                      runSpacing: 2,
                      children: [
                        Text(label(row),
                            style:
                                const TextStyle(fontWeight: FontWeight.w600)),
                        Text(
                            '${_mxn(row.amount)}${row.percentage == null ? '' : '  ·  ${row.percentage}%'}',
                            style: Theme.of(context).textTheme.bodySmall),
                      ]),
                  const SizedBox(height: 6),
                  const Text('Total agrupado del período',
                      style: TextStyle(color: AppTheme.muted, fontSize: 12)),
                  Text(_destinationDescription(row.title),
                      style: Theme.of(context).textTheme.bodySmall),
                  if (row.percentage == null)
                    const Text('Participación porcentual no disponible',
                        style: TextStyle(color: AppTheme.muted, fontSize: 12)),
                  const SizedBox(height: 8),
                  SizedBox(
                    height: 14,
                    child: IgnorePointer(
                        child: BarChart(
                      BarChartData(
                        rotationQuarterTurns: 1,
                        minY: bounds.min,
                        maxY: bounds.max,
                        titlesData: const FlTitlesData(show: false),
                        gridData: const FlGridData(show: false),
                        borderData: FlBorderData(show: false),
                        barTouchData: const BarTouchData(enabled: false),
                        barGroups: [
                          BarChartGroupData(x: 0, barRods: [
                            BarChartRodData(
                              toY: row.amount.toDouble(),
                              width: 10,
                              color: selected ? AppTheme.primary : color,
                              borderRadius: BorderRadius.zero,
                              backDrawRodData: BackgroundBarChartRodData(
                                  show: true,
                                  fromY: bounds.min,
                                  toY: bounds.max,
                                  color: AppTheme.line),
                            )
                          ])
                        ],
                      ),
                      duration: _animation,
                      curve: Curves.easeOutCubic,
                    )),
                  ),
                ]),
          ),
        ),
      );
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (rows.length <= 5)
        Column(children: [for (var i = 0; i < rows.length; i++) item(i)])
      else
        SizedBox(
            height: 280,
            child: ListView.builder(
                primary: false,
                itemCount: rows.length,
                itemBuilder: (_, index) => item(index))),
      if (_selected case final index?)
        Padding(
            padding: const EdgeInsets.only(top: AppTheme.space2),
            child: Text(detail(rows[index]),
                style: Theme.of(context).textTheme.bodySmall)),
      if (!reconciles)
        const Padding(
            padding: EdgeInsets.only(top: AppTheme.space2),
            child: Text(
                'El desglose recibido no coincide con el total del periodo.',
                style: TextStyle(color: AppTheme.muted))),
      if (availableRows.length != widget.rows.length)
        const Padding(
            padding: EdgeInsets.only(top: AppTheme.space2),
            child: Text(
                'Hay importes no disponibles en la respuesta del período.',
                style: TextStyle(color: AppTheme.muted))),
    ]);
  }

  Widget _donut(BuildContext context, List<ReportRowModel> rows) {
    if (rows.any((row) => row.amount < Decimal.zero)) {
      return const _ChartMessage(
          'El desglose contiene ajustes negativos y no puede representarse proporcionalmente en una dona.');
    }
    final sum = rows.fold(Decimal.zero, (value, row) => value + row.amount);
    final total = widget.expectedTotal;
    if (sum == Decimal.zero) {
      return const _ChartMessage('Sin ingresos para distribuir en el periodo.');
    }
    final selected = _selected == null ? null : rows[_selected!];
    final range =
        '${MoneyFormatter.formatDate(widget.filters.from)} – ${MoneyFormatter.formatDate(widget.filters.to)}';
    String detail(ReportRowModel row) =>
        '${_serviceLabel(row.title)}\n${_mxn(row.amount)}'
        '${row.percentage == null ? '' : '\n${row.percentage}% del total'}\n$range';
    Color color(ReportRowModel row) => switch (_serviceLabel(row.title)) {
          'APD' => AppTheme.primary,
          'M10' => AppTheme.secondary,
          'M40' => AppTheme.infoBase,
          'M40R' => AppTheme.gold,
          _ => AppTheme.muted,
        };
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      LayoutBuilder(builder: (context, constraints) {
        final size = math.min(constraints.maxWidth, 280.0);
        final hole = size * .29;
        return Center(
            child: SizedBox(
                width: size,
                height: size,
                child: Stack(alignment: Alignment.center, children: [
                  PieChart(
                      PieChartData(
                        centerSpaceRadius: hole,
                        sectionsSpace: 3,
                        startDegreeOffset: -90,
                        sections: [
                          for (final (index, row) in rows.indexed)
                            PieChartSectionData(
                                value: row.amount.toDouble(),
                                color: color(row),
                                showTitle: false,
                                radius:
                                    size * (_selected == index ? .16 : .135),
                                borderSide: _selected == index
                                    ? const BorderSide(
                                        color: AppTheme.primary, width: 2)
                                    : BorderSide.none)
                        ],
                        pieTouchData: PieTouchData(
                          mouseCursorResolver: (_, response) =>
                              response?.touchedSection == null
                                  ? MouseCursor.defer
                                  : SystemMouseCursors.click,
                          touchCallback: (event, response) {
                            final index =
                                response?.touchedSection?.touchedSectionIndex;
                            final next = event.isInterestedForInteractions &&
                                    index != null &&
                                    index >= 0 &&
                                    index < rows.length
                                ? index
                                : null;
                            if (_selected != next) {
                              setState(() => _selected = next);
                            }
                          },
                        ),
                      ),
                      duration: _animation,
                      curve: Curves.easeOutCubic),
                  IgnorePointer(
                      child: SizedBox(
                          width: hole * 1.8,
                          child:
                              Column(mainAxisSize: MainAxisSize.min, children: [
                            Text('Total del periodo',
                                style: Theme.of(context).textTheme.bodySmall,
                                textAlign: TextAlign.center),
                            const SizedBox(height: 6),
                            if (total == null)
                              const Text('No disponible')
                            else
                              FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(MoneyFormatter.format(total),
                                      style: const TextStyle(
                                          fontSize: 22,
                                          fontWeight: FontWeight.w700,
                                          color: AppTheme.primary))),
                            const Text('MXN',
                                style: TextStyle(
                                    color: AppTheme.muted, fontSize: 11)),
                          ]))),
                ])));
      }),
      const SizedBox(height: AppTheme.space2),
      for (final (index, row) in rows.indexed)
        Tooltip(
            message: detail(row),
            child: InkWell(
              onTap: () =>
                  setState(() => _selected = _selected == index ? null : index),
              borderRadius: BorderRadius.circular(6),
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 6),
                decoration: BoxDecoration(
                    color: _selected == index
                        ? AppTheme.secondarySoft
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(6)),
                child: Row(children: [
                  Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(
                          color: color(row), shape: BoxShape.circle)),
                  const SizedBox(width: 8),
                  Expanded(
                      child: Text(_serviceLabel(row.title),
                          style: const TextStyle(fontWeight: FontWeight.w600))),
                  Flexible(
                      flex: 2,
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(_mxn(row.amount), textAlign: TextAlign.end),
                            Text(
                                row.percentage == null
                                    ? 'Porcentaje no disponible'
                                    : '${row.percentage}%',
                                style: const TextStyle(
                                    color: AppTheme.muted, fontSize: 12)),
                          ])),
                ]),
              ),
            )),
      if (selected != null)
        Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(detail(selected),
                style: Theme.of(context).textTheme.bodySmall)),
      if (total != null && sum != total)
        const Text('El desglose recibido no coincide con el total del periodo.',
            style: TextStyle(color: AppTheme.muted)),
    ]);
  }
}

class _ChartMessage extends StatelessWidget {
  const _ChartMessage(this.message);
  final String message;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: AppTheme.space4),
        child: Text(message, style: const TextStyle(color: AppTheme.muted)),
      );
}

({double min, double max}) _bounds(Iterable<Decimal> amounts,
    {bool pad = true}) {
  var min = 0.0;
  var max = 0.0;
  for (final amount in amounts) {
    final y = amount.toDouble();
    min = math.min(min, y);
    max = math.max(max, y);
  }
  final scale = pad ? 1.14 : 1.0;
  return (min: min * scale, max: min == 0 && max == 0 ? 1 : max * scale);
}

({String axis, String detail}) _periodLabel(String raw, String granularity) {
  final dates = RegExp(r'\d{4}-\d{2}-\d{2}')
      .allMatches(raw)
      .map((match) => DateTime.tryParse('${match.group(0)}T00:00:00Z'))
      .whereType<DateTime>()
      .toList();
  if (granularity == 'Semanal' && dates.isNotEmpty) {
    final start = dates.first;
    final end = dates.length > 1
        ? dates[1]
        : start.weekday == DateTime.friday
            ? start.add(const Duration(days: 6))
            : null;
    final short = DateFormat('d MMM', 'es_MX').format(start);
    return (
      axis: short,
      detail: end == null
          ? MoneyFormatter.formatDate(start)
          : '${MoneyFormatter.formatDate(start)} – ${MoneyFormatter.formatDate(end)}'
    );
  }
  if (granularity == 'Mensual') {
    final month = RegExp(r'^(\d{4})-(\d{2})(?:$|-)').firstMatch(raw);
    if (month != null) {
      final number = int.parse(month.group(2)!);
      if (number >= 1 && number <= 12) {
        final date = DateTime.utc(int.parse(month.group(1)!), number);
        return (
          axis: DateFormat('MMM yy', 'es_MX').format(date),
          detail: DateFormat('MMMM yyyy', 'es_MX').format(date)
        );
      }
    }
  }
  if (granularity == 'Anual' && dates.isNotEmpty) {
    final year = '${dates.first.year}';
    return (axis: year, detail: year);
  }
  return (axis: raw, detail: raw);
}

String _serviceLabel(String title) => switch (title.toLowerCase().trim()) {
      'modalidad 10' || 'm10' => 'M10',
      'modalidad 40' || 'm40' => 'M40',
      'm40 retroactiva' || 'modalidad 40 retroactiva' || 'm40r' => 'M40R',
      'apd' => 'APD',
      _ => title,
    };

Widget _seriesKey(String label, Color color, bool dashed) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(mainAxisSize: MainAxisSize.min, children: [
          for (var i = 0; i < (dashed ? 3 : 1); i++)
            Container(
                width: dashed ? 7 : 25,
                height: 3,
                margin: EdgeInsets.only(right: dashed ? 3 : 0),
                color: color),
        ]),
        const SizedBox(width: 6),
        Text(label, style: const TextStyle(fontSize: 12)),
      ],
    );

Widget _comparisonValue(
        BuildContext context, String title, String amount, String period) =>
    Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(height: 4),
        Text(amount,
            style: Theme.of(context)
                .textTheme
                .titleMedium
                ?.copyWith(fontWeight: FontWeight.w700)),
        Text(period,
            style: const TextStyle(color: AppTheme.muted, fontSize: 12)),
      ],
    );

String _destinationDescription(String name) =>
    switch (name.toLowerCase().trim()) {
      'asesor' => 'Comisión correspondiente al asesor.',
      'director' => 'Comisión correspondiente a dirección.',
      'gerente' => 'Comisión correspondiente a gerencia.',
      'empresa' => 'Remanente que corresponde a la empresa.',
      'imss' =>
        'Recursos destinados al concepto IMSS en modalidades compatibles.',
      _ => 'Recursos asignados a este destino según el reporte.',
    };
