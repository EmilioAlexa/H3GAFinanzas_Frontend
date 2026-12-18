import 'package:decimal/decimal.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:h3ga_finanzas/core/network/finanzas_api.dart';
import 'package:h3ga_finanzas/modules/auth/models/user_role_model.dart';
import 'package:h3ga_finanzas/modules/comisiones/repositories/comisiones_repository.dart';
import 'package:h3ga_finanzas/modules/comisiones/utils/configuration_history.dart';

void main() {
  test(
      'loads a validated payment pending configuration without inventing commission lines',
      () async {
    final dio = Dio()
      ..interceptors.add(InterceptorsWrapper(onRequest: (request, handler) {
        final pending =
            request.path == '/finanzas/comisiones/pagos-sin-distribucion';
        handler.resolve(Response(requestOptions: request, data: {
          'data': [
            if (pending)
              {
                'id': 'pending-payment',
                'monto': '35.50',
                'contratos': {
                  'id': 'contract',
                  'folio': 'FOLIO-M10',
                  'servicios': {'codigo_folio': 'M10'}
                },
              },
          ],
          'total': pending ? 1 : 0,
        }));
      }));
    final repo = ComisionesRepository(api: FinanzasApi(dio));
    await repo.loadReal(UserRole.administradorFinanciero);
    final payment =
        repo.findPayment('pending-payment', UserRole.administradorFinanciero)!;
    expect(payment.snapshot, isEmpty);
    expect(payment.paymentAmount, Decimal.parse('35.50'));
    expect(payment.contractId, 'contract');
    await repo.loadReal(UserRole.asesor);
    expect(repo.findPayment('pending-payment', UserRole.asesor), isNull);
  });

  test('maps payment source relations and leaves absent values absent',
      () async {
    final requests = <String>[];
    final dio = Dio()
      ..interceptors.add(InterceptorsWrapper(onRequest: (request, handler) {
        requests.add(request.path);
        handler.resolve(Response(requestOptions: request, data: {
          'data': [
            for (final scheduled in [true, false])
              {
                'id': 'commission-$scheduled',
                'pago_id': 'payment-$scheduled',
                'concepto_id': 1,
                'monto_base': '100.00',
                'monto_comision': '25.00',
                'valor_aplicado': '25',
                'conceptos_dispersion': {'nombre': 'Asesor'},
                'pagos': {
                  if (scheduled) ...{
                    'pagos_programados': {'numero_pago': 2},
                    'historial_estados_pago': [
                      {'fecha_cambio': '2026-12-10T19:56:45Z'}
                    ],
                    'formas_pago': {'nombre': 'Transferencia bancaria'},
                  },
                  'contratos': {
                    'id': 'contract',
                    'folio': 'FOLIO-TEST',
                    'clientes': {
                      'nombre': 'Cliente',
                      'apellido_paterno': 'Ejemplo'
                    },
                    'usuarios': {
                      'nombre': 'Asesor',
                      'apellido_paterno': 'Ejemplo'
                    },
                    'servicios': {'nombre': 'Modalidad 40'},
                  }
                },
              },
          ],
          'total': 2,
        }));
      }));
    final repo = ComisionesRepository(api: FinanzasApi(dio));
    await repo.loadReal(UserRole.asesor);
    final assigned = repo.findPayment('payment-true', UserRole.asesor)!;
    final unassigned = repo.findPayment('payment-false', UserRole.asesor)!;
    expect(requests, ['/finanzas/comisiones']);
    expect(assigned.clientName, 'Cliente Ejemplo');
    expect(assigned.advisorName, 'Asesor Ejemplo');
    expect(assigned.serviceName, 'Modalidad 40');
    expect(assigned.contractFolio, 'FOLIO-TEST');
    expect(assigned.scheduledPaymentNumber, 2);
    expect(assigned.validatedAt, '2026-12-10T19:56:45Z');
    expect(assigned.paymentMethod, 'Transferencia bancaria');
    expect(unassigned.scheduledPaymentNumber, isNull);
    expect(unassigned.validatedAt, isNull);
    expect(unassigned.paymentFolio, isEmpty);
  });

  test('describes the structured configuration differences in user language',
      () {
    final label = describeConfigurationEvent({
      'accion': 'actualizar',
      'fecha_cambio': '2026-12-10T19:56:45Z',
      'usuarios': {'nombre': 'Administración'},
      'configuracion_anterior': [
        {
          'concepto_id': 1,
          'concepto': 'Asesor',
          'porcentaje': '20.00',
          'receptor_dispersion_id': 'old-id'
        }
      ],
      'configuracion_nueva': [
        {'concepto_id': 1, 'valor': '25.00', 'receptor_dispersion_id': 'new-id'}
      ],
    }, concepts: const {}, receivers: const {
      'new-id': 'Nombre vinculado'
    });
    expect(label, contains('Anterior 20 % · Nuevo 25 %'));
    expect(label, contains('10/12/2026 · 14:56 h · Administración'));
    expect(label, contains('Nuevo Nombre vinculado'));
    expect(label, isNot(contains('old-id')));
  });

  test('advisor list is restricted to assigned payments', () {
    final repository = ComisionesRepository();
    final payments = repository.loadPayments(UserRole.asesor, demoMode: true)!;

    expect(payments, isNotEmpty);
    expect(payments.every((item) => item.assignedToCurrentAdvisor), isTrue);
    expect(repository.findPayment('demo-commission-payment-3', UserRole.asesor),
        isNull);
  });

  test('configuration changes leave existing commission snapshots untouched',
      () {
    final repository = ComisionesRepository();
    final before =
        repository.findContract('demo-contract-1', UserRole.administrador)!;
    final lines = [...before.configuration];
    lines[0] = lines[0].copyWith(percentage: Decimal.parse('14.5'));

    final after = repository.saveConfigurationDemo(
      contractId: before.contractId,
      lines: lines,
      role: UserRole.administrador,
      actor: 'Admin demo',
    );

    expect(after.configuration.first.percentage, Decimal.parse('14.5'));
    expect(after.snapshot.first.percentage, before.snapshot.first.percentage);
    expect(after.configurationHistory,
        hasLength(before.configurationHistory.length + 1));
  });

  test('rejects over-allocation, invalid steps, and IMSS for APD', () {
    final repository = ComisionesRepository();
    final m40 =
        repository.findContract('demo-contract-1', UserRole.administrador)!;
    final overallocated = [...m40.configuration];
    overallocated[0] =
        overallocated[0].copyWith(percentage: Decimal.parse('60'));
    expect(
      () => repository.saveConfigurationDemo(
        contractId: m40.contractId,
        lines: overallocated,
        role: UserRole.administrador,
        actor: 'Admin demo',
      ),
      throwsStateError,
    );
    final invalidStep = [...m40.configuration];
    invalidStep[0] = invalidStep[0].copyWith(percentage: Decimal.parse('15.3'));
    expect(
      () => repository.saveConfigurationDemo(
        contractId: m40.contractId,
        lines: invalidStep,
        role: UserRole.administrador,
        actor: 'Admin demo',
      ),
      throwsStateError,
    );

    final apd =
        repository.findContract('demo-contract-3', UserRole.administrador)!;
    expect(
      () => repository.saveConfigurationDemo(
        contractId: apd.contractId,
        lines: [
          ...apd.configuration,
          m40.configuration.firstWhere((line) => line.conceptId == 4),
        ],
        role: UserRole.administrador,
        actor: 'Admin demo',
      ),
      throwsStateError,
    );
  });

  test('only administrators can disperse a pending commission', () {
    final repository = ComisionesRepository();
    expect(
      () => repository.disperseDemo(
        paymentId: 'demo-commission-payment-3',
        commissionId: 'demo-com-3-advisor',
        role: UserRole.asesor,
        comment: '',
        actor: 'Asesor demo',
      ),
      throwsStateError,
    );
    final commission = repository.disperseDemo(
      paymentId: 'demo-commission-payment-3',
      commissionId: 'demo-com-3-advisor',
      role: UserRole.administradorFinanciero,
      comment: 'Confirmado',
      actor: 'Finanzas demo',
    );
    expect(commission.status, 'Dispersada');
    expect(commission.history.last, contains('Confirmado'));
  });
}
