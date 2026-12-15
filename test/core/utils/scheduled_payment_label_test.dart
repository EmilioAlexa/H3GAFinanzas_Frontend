import 'package:flutter_test/flutter_test.dart';
import 'package:h3ga_finanzas/core/utils/scheduled_payment_label.dart';

void main() {
  test('only confirmed unique charges use the unique payment label', () {
    expect(scheduledPaymentLabel(number: 1, service: 'APD'), 'Pago 1');
    expect(scheduledPaymentLabel(number: 2, total: 3, service: 'M40R'),
        'Pago 2 de 3');
    expect(scheduledPaymentLabel(number: 1, total: 1, service: 'APD'),
        'Pago único');
    expect(scheduledPaymentLabel(number: 1, collectionType: 'Pago único'),
        'Pago único');
    expect(
        scheduledPaymentLabel(
            number: 1,
            total: 1,
            service: 'APD',
            collectionType: 'Penalización'),
        'Pago 1 de 1');
  });

  test('monthly and non-monthly charges use the available numbering', () {
    expect(scheduledPaymentLabel(number: 1, total: 12, service: 'Modalidad 10'),
        'Mensualidad 1 de 12');
    expect(scheduledPaymentLabel(number: 4, service: 'M40'), 'Mensualidad 4');
    expect(
        scheduledPaymentLabel(number: 2, total: 1, service: 'APD'), 'Pago 2');
    expect(
        scheduledPaymentLabel(
            number: 1, service: 'M10', collectionType: 'Inscripción'),
        'Pago 1');
    expect(scheduledPaymentLabel(number: null), 'Sin pago programado');
  });
}
