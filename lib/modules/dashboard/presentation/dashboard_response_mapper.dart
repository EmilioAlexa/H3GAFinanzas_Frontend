import 'package:decimal/decimal.dart';
import 'package:intl/intl.dart';

import '../../../core/network/finanzas_api.dart';
import '../../../core/utils/money_formatter.dart';
import '../../../core/utils/scheduled_payment_label.dart';
import '../models/dashboard_model.dart';

/// Adapts the existing aggregate for the shared demo/real Dashboard widgets.
/// Amounts and percentages remain the values calculated by NestJS.
abstract final class DashboardResponseMapper {
  static DashboardModel fromResponse(Map<String, dynamic> body,
      {DateTime? now}) {
    final current = (now ?? DateTime.now()).toUtc();
    final indicators = apiMap(body['indicadores']);
    final income = apiMap(body['ingresos_por_servicio']);
    final pending = apiMap(indicators['pagos_pendientes_validacion']);
    final balance = apiMap(body['cobranza']);
    final collections = _collections(apiMap(body['proximos_cobros']));
    final advisor = body['alcance'] == 'asesor';
    final stock = _count(pending['stock']);
    final overdue = _count(balance['vencidas']);
    final ending = _count(indicators['contratos_finalizan_mes']);
    final change = _amount(indicators['variacion_periodo_porcentaje']);
    final periodStart =
        dashboardCivilDate(apiText(apiMap(body['periodo'])['inicio_local']));

    final tasks = <DashboardTask>[
      if (stock != null && stock > 0)
        (
          title: _payments(stock, 'por validar'),
          detail: '${_currency(pending['monto_stock'])} por revisar',
          kind: DashboardTaskKind.validation,
          route: advisor ? '/pagos' : '/validacion',
        ),
      if (overdue != null && overdue > 0)
        (
          title: _payments(overdue, 'vencidos', singular: 'vencido'),
          detail:
              'Saldo total de ${_currency(balance['saldo_vencido_conocido'])}',
          kind: DashboardTaskKind.overdue,
          route: '/pagos-programados?estado=Vencido',
        ),
      if (ending != null && ending > 0)
        (
          title: '$ending contratos por finalizar',
          detail: 'Finalizan este mes',
          kind: DashboardTaskKind.contract,
          route: '/contratos',
        ),
    ];

    return DashboardModel(
      isAdvisor: advisor,
      isRealData: true,
      metrics: advisor
          ? _advisorMetrics(indicators)
          : [
              (
                label: 'Ingresos del periodo',
                value: _currency(indicators['ingresos_periodo']),
                detail: change == null
                    ? indicators['variacion_motivo'] == 'sin_base_comparable'
                        ? 'Sin periodo comparable'
                        : 'Variación no disponible'
                    : '${change > Decimal.zero ? '+' : ''}$change% vs. periodo anterior',
                icon: DashboardMetricIcon.chart,
                tone: DashboardMetricTone.positive,
              ),
              (
                label: 'Por cobrar',
                value: _currency(indicators['por_cobrar_conocido']),
                detail: indicators['por_cobrar_completo'] != true
                    ? 'Saldo conocido parcial'
                    : _pendingDetail(balance),
                icon: DashboardMetricIcon.clock,
                tone: DashboardMetricTone.info,
              ),
              (
                label: 'Pendientes de validación',
                value: stock == null ? 'No disponible' : _payments(stock, ''),
                detail: '${_currency(pending['monto_stock'])} por revisar',
                icon: DashboardMetricIcon.check,
                tone: DashboardMetricTone.warning,
              ),
              (
                label: 'Contratos activos',
                value: _counter(indicators['contratos_activos']),
                detail: ending == null
                    ? 'Finalización no disponible'
                    : '$ending finalizan este mes',
                icon: DashboardMetricIcon.document,
                tone: DashboardMetricTone.soft,
              ),
              (
                label: 'Comisiones generadas',
                value: _currency(indicators['comisiones_generadas']),
                detail: 'Periodo actual',
                icon: DashboardMetricIcon.briefcase,
                tone: DashboardMetricTone.navy,
              ),
            ],
      totalValidated: _amount(indicators['ingresos_periodo']),
      periodChange: change,
      periodLabel: _periodLabel(periodStart, current),
      weeklyStart: periodStart,
      weeklyIncome: [
        for (final row in _rows(income['dias']))
          if (_amount(row['monto']) case final Decimal amount)
            (label: apiText(row['fecha']), amount: amount),
      ],
      serviceBreakdown: _services(income),
      attentionCount: stock == null || overdue == null ? null : stock + overdue,
      attentionItems: tasks,
      collections: collections,
      recentActivity: [
        for (final row in _rows(apiMap(body['actividad_reciente'])['items']))
          _activity(row, current),
      ],
      advisorPriorities: [
        if (advisor)
          for (final collection in collections)
            (
              title: collection.client,
              detail: '${collection.service} · Próximo cobro',
              kind: DashboardTaskKind.calendar,
              route: dashboardCollectionRoute(collection),
            ),
      ],
      advisorAgenda: [
        if (advisor) ...[
          ...tasks,
          if (_amount(indicators['comisiones_generadas']) != null)
            (
              title: 'Consultar mis comisiones',
              detail: 'Periodo actual',
              kind: DashboardTaskKind.commission,
              route: '/comisiones',
            ),
        ],
      ],
    );
  }

  static List<DashboardMetric> _advisorMetrics(
          Map<String, dynamic> indicators) =>
      [
        (
          label: 'Clientes asignados',
          value: 'No disponible',
          detail: 'Conteo no disponible',
          icon: DashboardMetricIcon.people,
          tone: DashboardMetricTone.positive,
        ),
        (
          label: 'Contratos activos',
          value: _counter(indicators['contratos_activos']),
          detail: 'Finalización no disponible',
          icon: DashboardMetricIcon.document,
          tone: DashboardMetricTone.info,
        ),
        (
          label: 'Cobros próximos',
          value: 'No disponible',
          detail: 'Total no disponible',
          icon: DashboardMetricIcon.clock,
          tone: DashboardMetricTone.warning,
        ),
        (
          label: 'Evidencias por corregir',
          value: 'No disponible',
          detail: 'Conteo no disponible',
          icon: DashboardMetricIcon.warning,
          tone: DashboardMetricTone.soft,
        ),
        (
          label: 'Mis comisiones',
          value: _currency(indicators['comisiones_generadas']),
          detail: 'Periodo actual',
          icon: DashboardMetricIcon.briefcase,
          tone: DashboardMetricTone.navy,
        ),
      ];

  static List<DashboardServiceBreakdown> _services(
      Map<String, dynamic> income) {
    const labels = {
      'M40': 'Modalidad 40',
      'APD': 'APD',
      'M10': 'Modalidad 10',
      'M40R': 'M40 Retroactiva',
    };
    final rows = _rows(income['servicios']);
    String? code(Map<String, dynamic> row) =>
        dashboardServiceCode(apiText(row['codigo_folio'] ?? row['codigo'])) ??
        dashboardServiceCode(apiText(row['nombre']));
    int rank(Map<String, dynamic> row) {
      final index = labels.keys.toList().indexOf(code(row) ?? '');
      return index < 0 ? labels.length : index;
    }

    rows.sort((a, b) {
      final order = rank(a).compareTo(rank(b));
      return order != 0
          ? order
          : apiText(a['nombre']).compareTo(apiText(b['nombre']));
    });
    return [
      for (final row in rows)
        if (_amount(row['monto']) case final Decimal amount)
          (
            label: labels[code(row)] ?? _readable(row['nombre'], 'Servicio'),
            amount: amount,
            percentage: _amount(row['porcentaje']) ??
                (_amount(income['total_validado']) == Decimal.zero &&
                        amount == Decimal.zero
                    ? Decimal.zero
                    : null),
          ),
    ];
  }

  static List<DashboardCollection> _collections(Map<String, dynamic> page) => [
        for (final row in _rows(page['items']))
          if (dashboardCivilDate(apiText(row['fecha_esperada']))
              case final DateTime date)
            if (_amount(row['importe_pendiente']) case final Decimal amount)
              (
                contractId: _contractId(row['contrato_id']),
                dueDate: date,
                client: _readable(
                    apiMap(row['cliente'])['nombre'], 'Cliente no disponible'),
                service: _readable(apiMap(row['servicio'])['nombre'],
                    'Servicio no disponible'),
                description: _collectionDescription(row),
                amount: amount,
              ),
      ];

  static String? _contractId(Object? value) => value is String &&
          RegExp(r'^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$',
                  caseSensitive: false)
              .hasMatch(value)
      ? value
      : null;

  static String _collectionDescription(Map<String, dynamic> row) {
    final number = _count(row['numero_pago']);
    return [
      if (number != null)
        scheduledPaymentLabel(
          number: number,
          total: _count(row['cantidad_pagos']),
          service: _readable(apiMap(row['servicio'])['nombre']),
          collectionType: _readable(apiMap(row['tipo_cobro'])['nombre']),
        ),
      if (_readable(row['folio']).isNotEmpty) _readable(row['folio']),
    ].join(' · ');
  }

  static DashboardActivity _activity(Map<String, dynamic> row, DateTime now) {
    // The current backend's estado_pago does not identify the new state.
    final (title, kind) = switch (row['tipo']) {
      'contrato_creado' => ('Contrato creado', DashboardActivityKind.neutral),
      'evidencia_cargada' => ('Evidencia recibida', DashboardActivityKind.info),
      'estado_pago' => (
          'Estado de pago actualizado',
          DashboardActivityKind.info
        ),
      _ => ('Movimiento registrado', DashboardActivityKind.neutral),
    };
    final folio = _readable(row['folio']);
    return (
      title: title,
      detail: folio.isEmpty ? 'Sin referencia disponible' : 'Contrato $folio',
      elapsed: _elapsed(row['ocurrido_en'], now),
      kind: kind,
    );
  }

  static String _elapsed(Object? raw, DateTime now) {
    final date = raw is String ? DateTime.tryParse(raw) : null;
    if (date == null) return 'Fecha no disponible';
    final age = now.difference(date.toUtc());
    if (!age.isNegative) {
      if (age.inMinutes < 1) return 'Hace un momento';
      if (age.inHours < 1) return 'Hace ${age.inMinutes} min';
      if (age.inDays < 1) return 'Hace ${age.inHours} h';
      if (age.inDays < 7) {
        return 'Hace ${age.inDays} ${age.inDays == 1 ? 'día' : 'días'}';
      }
    }
    return DateFormat('dd/MM/yyyy HH:mm', 'es_MX')
        .format(dashboardCancunTime(date));
  }

  static String _periodLabel(DateTime? start, DateTime now) {
    if (start == null) return 'Periodo no disponible';
    final local = dashboardCancunTime(now);
    final today = DateTime.utc(local.year, local.month, local.day);
    if (!today.isBefore(start) &&
        today.isBefore(start.add(const Duration(days: 7)))) {
      return 'Semana actual · viernes a jueves';
    }
    final end = start.add(const Duration(days: 6));
    return '${DateFormat('dd/MM/yyyy', 'es_MX').format(start)}–${DateFormat('dd/MM/yyyy', 'es_MX').format(end)} · viernes a jueves';
  }

  static String _pendingDetail(Map<String, dynamic> balance) {
    final count = _count(balance['pendientes']);
    return count == null
        ? 'Conteo de pagos no disponible'
        : _payments(count, 'pendientes', singular: 'pendiente');
  }

  static List<Map<String, dynamic>> _rows(Object? value) =>
      value is List ? value.map(apiMap).toList() : [];

  static Decimal? _amount(Object? value) =>
      value == null ? null : Decimal.tryParse(apiText(value));

  static int? _count(Object? value) => int.tryParse(apiText(value));

  static String _currency(Object? value) {
    final amount = _amount(value);
    return amount == null ? 'No disponible' : MoneyFormatter.format(amount);
  }

  static String _counter(Object? value) =>
      _count(value)?.toString() ?? 'No disponible';

  static String _payments(int count, String suffix, {String? singular}) =>
      '$count ${count == 1 ? 'pago' : 'pagos'}${suffix.isEmpty ? '' : ' ${count == 1 ? singular ?? suffix : suffix}'}';

  static String _readable(Object? value, [String fallback = '']) {
    if (value is! String ||
        value.trim().isEmpty ||
        RegExp(r'^[0-9a-f]{8}-[0-9a-f-]{27,}$', caseSensitive: false)
            .hasMatch(value.trim())) {
      return fallback;
    }
    return value.trim();
  }
}
