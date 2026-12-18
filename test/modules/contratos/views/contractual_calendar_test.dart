import 'package:flutter_test/flutter_test.dart';
import 'package:h3ga_finanzas/modules/contratos/models/contrato_model.dart';
import 'package:h3ga_finanzas/modules/contratos/views/presentation/contractual_calendar.dart';

void main() {
  for (final (start, period, end) in [
    ('2027-01-15', '12 meses', '2028-01-14'),
    ('2027-01-31', '1 mes', '2027-02-27'),
    ('2028-01-31', '1 mes', '2028-02-28'),
    ('2028-02-29', '12 meses', '2029-02-27'),
    ('2026-08-31', '6 meses', '2027-02-27'),
    ('2026-11-30', '3 meses', '2027-02-27'),
  ]) {
    test('civil minimum $start + $period = $end', () {
      expect(contractualMinimumEnd(DateTime.parse(start), period),
          DateTime.parse('${end}T00:00:00Z'));
    });
  }
  test('indefinite and missing periods never become zero months', () {
    for (final value in ['Indefinido', '', '0 meses', '12 pagos']) {
      expect(contractualMinimumEnd(DateTime(2027, 1, 15), value), isNull);
    }
  });
  test('real model preserves new persisted fields and omits them from PATCH',
      () {
    final model = ContratoModel.fromJson({
      'id': 'contract',
      'cliente_id': 'client',
      'servicio_id': 1,
      'asesor_id': 'advisor',
      'folio': 'FOLIO',
      'estado_contrato_id': 106,
      'fecha_contrato': '2027-01-15',
      'creado_en': '2027-01-15T15:00:00Z',
      'monto_total_pactado': '12000.25',
      'plazo_indefinido': false,
      'fecha_termino_estimada': '2028-01-14T00:00:00.000Z',
    });
    expect(model.montoTotalPactado, '12000.25');
    expect(model.fechaTerminoEstimada!.day, 14);
    expect(model.plazoIndefinido, false);
    expect(model.toCreatePayload(isAdvisor: true)['fecha_termino_estimada'],
        '2028-01-14');
    expect(model.toUpdatePayload().keys, ['observaciones']);
  });
}
