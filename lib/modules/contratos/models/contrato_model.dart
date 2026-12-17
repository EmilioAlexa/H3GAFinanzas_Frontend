import '../../../core/platform/selected_file.dart';

import 'servicio_model.dart';

class ContratoModel {
  const ContratoModel({
    required this.id,
    required this.clienteId,
    required this.servicioId,
    required this.asesorId,
    required this.folio,
    required this.fechaContrato,
    required this.estadoContratoId,
    required this.creadoEn,
    required this.clienteNombre,
    required this.servicioNombre,
    required this.asesorNombre,
    required this.estadoNombre,
    this.cantidadPagos,
    this.observaciones,
    this.totalPagar,
    this.montoMensual,
    this.saldoPendiente,
    this.salarioDiario,
    this.periodoContrato,
    this.fechaTermino,
    this.montoTotalPactado,
    this.fechaTerminoEstimada,
    this.plazoIndefinido,
    this.inicioSeguimientoM40,
    this.tipoVentaNombre,
    this.esquemaPago,
    this.codigoServicio,
    this.clientePausado = false,
    this.porFinalizar = false,
    this.documentsReady = false,
    this.documentos = const [],
    this.assignedToCurrentAdvisor = false,
  });

  factory ContratoModel.fromJson(Map<String, dynamic> json) {
    String name(dynamic value) {
      final row = value as Map? ?? {};
      return [row['nombre'], row['apellido_paterno'], row['apellido_materno']]
          .whereType<String>()
          .where((s) => s.isNotEmpty)
          .join(' ');
    }

    final rawService = json['servicios'] as Map?;
    final serviceName = name(rawService);
    final serviceRoute = ServicioModel.routeKey(
      rawService?['codigo_folio'] as String? ?? serviceName,
      json['servicio_id'] as int,
    );
    final serviceCode = switch (serviceRoute) {
      'apd' => 'APD',
      'm10' => 'M10',
      'm40' => 'M40',
      'm40-retroactiva' => 'M40R',
      _ => rawService?['codigo_folio'] as String?,
    };
    final m10 = json['seguimiento_m10'] as Map?;
    final m40 = json['seguimiento_m40'] as Map?;
    final m10Period = m10?['periodo_contrato']?.toString();
    final m40Months = (m40?['cantidad_meses'] as num?)?.toInt();
    final period = m10Period ?? (m40Months == null ? null : '$m40Months meses');
    final indefinite = json['plazo_indefinido'] == true ||
        (serviceCode == 'M10' && m10Period?.toLowerCase() == 'indefinido');
    final rawCount = (json['cantidad_pagos'] as num?)?.toInt();
    final monthlyCount = _periodMonths(period);
    final paymentCount = switch (serviceCode) {
      'APD' || 'M40R' => 1,
      'M10' || 'M40' => indefinite ? null : rawCount ?? monthlyCount,
      _ => rawCount,
    };

    return ContratoModel(
      porFinalizar: json['por_finalizar'] == true,
      documentsReady: (json['capacidades'] as Map?)?['documentos'] == true,
      id: json['id'] as String,
      clienteId: json['cliente_id'] as String,
      servicioId: json['servicio_id'] as int,
      asesorId: json['asesor_id'] as String,
      folio: json['folio'] as String,
      fechaContrato: DateTime.parse(json['fecha_contrato'] as String),
      estadoContratoId: json['estado_contrato_id'] as int,
      creadoEn: DateTime.parse(json['creado_en'] as String),
      cantidadPagos: paymentCount,
      observaciones: json['observaciones'] as String?,
      montoMensual: ((json['seguimiento_m10'] as Map?)?['monto_mensual'] ??
              (json['seguimiento_m40'] as Map?)?['monto_mensual'])
          ?.toString(),
      codigoServicio: serviceCode,
      salarioDiario: ((json['seguimiento_m40'] as Map?)?['salario_diario'] ??
              (json['seguimiento_m40_retroactiva'] as Map?)?['salario_diario'])
          ?.toString(),
      periodoContrato: period,
      fechaTermino: (json['seguimiento_m40'] as Map?)?['fecha_fin'] == null
          ? null
          : DateTime.parse(
              (json['seguimiento_m40'] as Map)['fecha_fin'] as String),
      montoTotalPactado: json['monto_total_pactado']?.toString(),
      fechaTerminoEstimada: json['fecha_termino_estimada'] == null
          ? null
          : DateTime.tryParse(json['fecha_termino_estimada'].toString()),
      plazoIndefinido: json['plazo_indefinido'] is bool
          ? json['plazo_indefinido'] as bool
          : (serviceCode == 'M10' && m10Period?.toLowerCase() == 'indefinido'
              ? true
              : null),
      inicioSeguimientoM40:
          (json['seguimiento_m40'] as Map?)?['fecha_inicio'] == null
              ? null
              : DateTime.tryParse(
                  (json['seguimiento_m40'] as Map)['fecha_inicio'].toString()),
      tipoVentaNombre: ((json['seguimiento_apd'] as Map?)?['tipos_venta']
          as Map?)?['nombre'] as String?,
      esquemaPago: switch (ServicioModel.routeKey(
          (json['servicios'] as Map?)?['codigo_folio'] as String? ??
              name(json['servicios']),
          json['servicio_id'] as int)) {
        'apd' || 'm40-retroactiva' => 'Pago \u00fanico',
        'm10' || 'm40' => 'Mensual',
        _ => null,
      },
      clienteNombre: name(json['clientes']),
      clientePausado: (json['clientes'] as Map?)?['pausado'] == true,
      servicioNombre: serviceName,
      asesorNombre: name(json['usuarios']),
      estadoNombre: name(json['estados_contratos']),
    );
  }

  static int? _periodMonths(String? period) {
    final match =
        RegExp(r'^\s*([1-9]\d*)\s+mes(?:es)?\s*$', caseSensitive: false)
            .firstMatch(period ?? '');
    final months = int.tryParse(match?.group(1) ?? '');
    return months != null && months <= 32767 ? months : null;
  }

  final String id;
  final String clienteId;
  final int servicioId;
  final String asesorId;
  final String folio;
  final DateTime fechaContrato;
  final int estadoContratoId;
  final int? cantidadPagos;
  final String? observaciones;
  final String? totalPagar;
  final String? montoMensual;
  final String? saldoPendiente;
  final String? salarioDiario;
  final String? periodoContrato;
  final DateTime? fechaTermino;
  final String? montoTotalPactado;
  final DateTime? fechaTerminoEstimada;
  final bool? plazoIndefinido;
  final DateTime? inicioSeguimientoM40;
  final String? tipoVentaNombre;
  final String? esquemaPago;
  final String? codigoServicio;
  final bool porFinalizar;
  final bool documentsReady;
  final List<SelectedFile> documentos;
  final DateTime creadoEn;
  final String clienteNombre;
  final bool clientePausado;
  final String servicioNombre;
  final String asesorNombre;
  final String estadoNombre;

  /// Only fixture metadata used to filter the demo session for an advisor.
  final bool assignedToCurrentAdvisor;

  String get mensualidadesLabel {
    if (codigoServicio == 'APD' || codigoServicio == 'M40R') return 'No aplica';
    if (plazoIndefinido == true ||
        periodoContrato?.toLowerCase() == 'indefinido') {
      return 'Indefinido';
    }
    return cantidadPagos?.toString() ?? 'No especificada';
  }

  String get cantidadPagosLabel {
    if (codigoServicio == 'APD' || codigoServicio == 'M40R') {
      return '1 (Pago único)';
    }
    if (plazoIndefinido == true ||
        periodoContrato?.toLowerCase() == 'indefinido') {
      return 'Indefinido';
    }
    return cantidadPagos?.toString() ?? 'No especificada';
  }

  Map<String, Object?> toCreatePayload({required bool isAdvisor}) => {
        'cliente_id': clienteId,
        'servicio_id': servicioId,
        if (!isAdvisor) 'asesor_id': asesorId,
        'fecha_contrato': _dateOnly(fechaContrato),
        if (montoTotalPactado != null) 'monto_total_pactado': montoTotalPactado,
        if (fechaTerminoEstimada != null)
          'fecha_termino_estimada': _dateOnly(fechaTerminoEstimada!),
        if (plazoIndefinido != null) 'plazo_indefinido': plazoIndefinido,
        if (cantidadPagos != null) 'cantidad_pagos': cantidadPagos,
        if (observaciones != null) 'observaciones': observaciones,
      };

  Map<String, Object?> toUpdatePayload() => {
        'observaciones': observaciones,
      };

  static String _dateOnly(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';
}
