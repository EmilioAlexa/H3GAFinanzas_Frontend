import 'package:flutter_test/flutter_test.dart';
import 'package:h3ga_finanzas/modules/contratos/models/contrato_model.dart';

void main() {
  Map<String, dynamic> row({
    required String service,
    int? paymentCount,
    Map<String, dynamic>? m10,
    Map<String, dynamic>? m40,
  }) =>
      {
        'id': 'contract',
        'cliente_id': 'client',
        'servicio_id': 1,
        'asesor_id': 'advisor',
        'folio': 'F-1',
        'fecha_contrato': '2026-12-01',
        'estado_contrato_id': 1,
        'creado_en': '2026-12-01T12:00:00Z',
        'cantidad_pagos': paymentCount,
        'servicios': {'nombre': service, 'codigo_folio': service},
        'clientes': {'nombre': 'Cliente'},
        'usuarios': {'nombre': 'Asesor'},
        'estados_contratos': {'nombre': 'Activo'},
        if (m10 != null) 'seguimiento_m10': m10,
        if (m40 != null) 'seguimiento_m40': m40,
      };

  test('uses persisted or contractual months and never guesses historical data',
      () {
    final m10 = ContratoModel.fromJson(row(
      service: 'M10',
      m10: {'periodo_contrato': '16 meses'},
    ));
    expect(m10.cantidadPagos, 16);
    expect(m10.mensualidadesLabel, '16');
    final legacyM10 = ContratoModel.fromJson(
      row(service: 'M10', paymentCount: 6),
    );
    expect(legacyM10.mensualidadesLabel, '6');

    final m40 = ContratoModel.fromJson(row(
      service: 'M40',
      m40: {'cantidad_meses': 25},
    ));
    expect(m40.cantidadPagos, 25);

    final indefinite = ContratoModel.fromJson(row(
      service: 'M10',
      m10: {'periodo_contrato': 'Indefinido'},
    ));
    expect(indefinite.cantidadPagos, isNull);
    expect(indefinite.mensualidadesLabel, 'Indefinido');

    final unknown = ContratoModel.fromJson(row(service: 'M40'));
    expect(unknown.mensualidadesLabel, 'No especificada');
  });

  test('APD and M40R are shown as one payment', () {
    for (final service in ['APD', 'M40R']) {
      final contract = ContratoModel.fromJson(row(service: service));
      expect(contract.cantidadPagos, 1);
      expect(contract.cantidadPagosLabel, '1 (Pago único)');
    }
  });
}
