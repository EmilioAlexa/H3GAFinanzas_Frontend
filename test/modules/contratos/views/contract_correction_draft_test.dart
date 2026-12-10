import 'package:flutter_test/flutter_test.dart';
import 'package:h3ga_finanzas/modules/contratos/views/widgets/contract_correction_fields.dart';

void main() {
  Map<String, dynamic> options() => {
        'version': 'a' * 64,
        'valores': {
          'fecha_contrato': '2028-01-31',
          'fecha_termino_estimada': '2028-02-28',
          'plazo_indefinido': false,
          'periodo_contrato': '1 mes',
          'monto_mensual': '100.00',
          'salario_diario': null,
          'tipo_venta_id': null,
        }
      };
  late ContractCorrectionDraft draft;
  setUp(() => draft = ContractCorrectionDraft()..initialize(options()));
  tearDown(() => draft.dispose());
  test('unchanged values do not generate a correction', () {
    expect(draft.changes, isEmpty);
    draft.monthly.text = '00100.0';
    expect(draft.changes, isEmpty);
  });
  test('only changed amount and audit identity are sent', () {
    draft.monthly.text = '250.50';
    draft.reason.text = 'Corrección';
    expect(draft.payload().keys.toSet(),
        {'solicitud_id', 'version', 'motivo', 'monto_mensual'});
    expect(draft.payload()['monto_mensual'], '250.50');
  });
  test('retries preserve request identity until inputs change', () {
    draft.monthly.text = '250';
    draft.reason.text = 'Corrección';
    final first = draft.payload()['solicitud_id'];
    expect(draft.payload()['solicitud_id'], first);
    draft.reason.text = 'Otro motivo';
    expect(draft.payload()['solicitud_id'], isNot(first));
  });
  test('period changes reuse calendar minimum including leap day', () {
    draft.setPeriod('12 meses');
    expect(draft.end, '2029-01-30');
    expect(draft.indefinite, false);
  });
  test('indefinite end is derived on server without explicit null', () {
    draft.setPeriod('Indefinido');
    draft.reason.text = 'Corrección';
    expect(draft.end, isNull);
    expect(draft.payload().containsKey('fecha_termino_estimada'), false);
    expect(draft.payload()['plazo_indefinido'], true);
  });
  test('preserves manual extensions and moves dates below a new minimum', () {
    draft.manualEnd = true;
    draft.end = '2028-05-01';
    draft.start = '2028-02-01';
    draft.temporalChange();
    expect(draft.end, '2028-05-01');
    draft.start = '2029-02-01';
    draft.temporalChange();
    expect(draft.end, '2029-02-28');
  });
  test('fresh data does not overwrite unsaved inputs', () {
    draft.monthly.text = '200.00';
    draft.initialize({...options(), 'version': 'b' * 64});
    expect(draft.monthly.text, '200.00');
  });
  test('rejected input returns to persisted values', () {
    draft.monthly.text = '200.00';
    draft.reject();
    expect(draft.monthly.text, '100.00');
    expect(draft.dirty, false);
  });
  test('success updates baseline without resending the same correction', () {
    draft.monthly.text = '200.00';
    final data = options();
    (data['valores'] as Map)['monto_mensual'] = '200.00';
    draft.initialize({...data, 'version': 'b' * 64}, force: true);
    expect(draft.dirty, false);
    expect(draft.reason.text, isEmpty);
  });
}
