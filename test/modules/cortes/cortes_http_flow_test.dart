import 'dart:async';

import 'package:decimal/decimal.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:h3ga_finanzas/core/network/finanzas_api.dart';
import 'package:h3ga_finanzas/modules/cortes/controllers/cortes_controller.dart';
import 'package:h3ga_finanzas/modules/cortes/repositories/cortes_repository.dart';

Map<String, dynamic> cut([String state = 'Abierto']) => {
      'id': 'real-cut',
      'folio': 'CF-real',
      'fecha_inicio': '2026-11-13',
      'fecha_fin': '2026-11-20',
      'creado_en': '2026-11-13T12:00:00Z',
      'estados_corte': {'nombre': state},
      'detalle_corte': <dynamic>[],
      'resumen': {
        'total_ingresos': '125.00',
        'total_comisiones': '25.00',
        'cantidad_pagos': 0
      },
    };

void main() {
  test(
      'stored amount, snapshots, transfer and previous status come from this cut',
      () {
    final data = cut('Cerrado');
    data['detalle_corte'] = [
      {
        'monto': '125.00',
        'pagos': {
          'id': 'payment',
          'monto': '999.00',
          'fecha_pago': null,
          'contratos': {
            'asesor_id': 'advisor',
            'usuarios': {'nombre': 'Persona', 'apellido_paterno': 'Prueba'},
            'servicios': {'id': 10, 'nombre': 'APD'}
          },
          'comisiones': [
            {
              'valor_aplicado': '25',
              'tipo_calculo': 'monto_fijo',
              'monto_comision': '25',
              'conceptos_dispersion': {'nombre': 'Asesor'},
              'estados_comisiones': {'nombre': 'Dispersada'},
              'dispersiones_comision': {
                'confirmado_en': '2026-11-14T09:59:00Z'
              },
            },
          ],
        },
      }
    ];
    final result = CortesRepository().mapCut(data, history: [
      {
        'estado_anterior': {'nombre': 'Abierto'},
        'estado_nuevo': {'nombre': 'Cerrado'},
        'usuarios': {'nombre': 'Actor', 'apellido_paterno': 'Prueba'},
        'fecha_cambio': '2026-11-14T09:59:00Z'
      },
    ]);
    final movement = result.movements.single;
    expect(movement.amount, Decimal.parse('125.00'));
    expect(movement.paymentDate, isNull);
    expect(movement.advisorName, 'Persona Prueba');
    expect(movement.distribution.single.showsPercentage, isFalse);
    expect(movement.distribution.single.confirmedAt, isNotNull);
    expect(result.history.single.previousStatus, 'Abierto');
    expect(result.history.single.actor, 'Actor Prueba');
    expect(result.hasPreview, isFalse);
  });

  test(
      'preparation uses its included and excluded groups and commission preview',
      () {
    final payment = {
      'id': 'valid',
      'monto': '80',
      'fecha_pago': '2026-11-13T16:00:00Z'
    };
    final result =
        CortesRepository().mapCut(cut('En preparación'), preparation: {
      'incluidos': {
        'cantidad': 1,
        'total_ingresos': '80',
        'pagos': [payment]
      },
      'excluidos': {
        'cantidad': 1,
        'total_referencial': '15',
        'pagos': [
          {
            'pago': {...payment, 'id': 'rejected', 'monto': '15'},
            'motivo': 'Rechazado'
          },
        ]
      },
      'comisiones_relacionadas': {'cantidad': 1, 'total_comisiones': '20'},
    });
    expect(result.hasPreview, isTrue);
    expect(result.totalAmount, Decimal.fromInt(80));
    expect(result.commissionAmount, Decimal.fromInt(20));
    expect(result.commissionCount, 1);
    expect(result.movements.where((m) => !m.included).single.exclusionReason,
        'Rechazado');
  });

  test(
      'detail and preparation share the UUID provider without reloading the list',
      () async {
    final requests = <String>[];
    final dio = Dio()
      ..interceptors.add(InterceptorsWrapper(onRequest: (r, h) {
        requests.add(r.path);
        h.resolve(Response(
            requestOptions: r,
            data: r.path.endsWith('/historial') ? <dynamic>[] : cut()));
      }));
    final container = ProviderContainer(overrides: [
      cortesRepositoryProvider
          .overrideWith((ref) => CortesRepository(api: FinanzasApi(dio))),
    ]);
    addTearDown(container.dispose);
    final first = container.listen(corteDetailProvider('real-cut'), (_, __) {});
    final detail = await container.read(corteDetailProvider('real-cut').future);
    first.close();
    final second =
        container.listen(corteDetailProvider('real-cut'), (_, __) {});
    final preparation =
        await container.read(corteDetailProvider('real-cut').future);
    second.close();
    expect(detail.id, preparation.id);
    expect(requests,
        ['/finanzas/cortes/real-cut', '/finanzas/cortes/real-cut/historial']);
  }, tags: 'api-mode');

  test(
      'one initial list GET, overlapping refreshes coalesced; mutations reuse POST result',
      () async {
    final requests = <RequestOptions>[];
    final gate = Completer<void>();
    final dio = Dio()
      ..interceptors.add(InterceptorsWrapper(onRequest: (r, h) async {
        requests.add(r);
        if (r.method == 'GET') await gate.future;
        h.resolve(Response(
            requestOptions: r,
            data: r.method == 'GET'
                ? {
                    'data': [cut()],
                    'total': 1
                  }
                : cut(r.path.endsWith('cerrar') ? 'Cerrado' : 'Abierto')));
      }));
    final controller = CortesController(CortesRepository(api: FinanzasApi(dio)),
        demoMode: false);
    addTearDown(controller.dispose);
    final a = controller.load();
    final b = controller.load();
    gate.complete();
    await Future.wait([a, b]);
    expect(requests, hasLength(1));
    final created = await controller.createDemo(
        periodStart: DateTime(2026, 11, 13), actor: 'Admin');
    expect(created.id, 'real-cut');
    await controller.transitionDemo(
        id: created.id, action: 'generar', actor: 'Admin', comment: 'Generar');
    final closed = await controller.transitionDemo(
        id: created.id,
        action: 'cerrar',
        actor: 'Financiero',
        comment: 'Cerrar');
    expect(closed.id, 'real-cut');
    expect(closed.status, 'Cerrado');
    expect(requests.where((r) => r.method == 'GET'), hasLength(1));
    expect(requests.where((r) => r.method == 'POST'), hasLength(3));
    expect(controller.state.requireValue!.single.id, 'real-cut');
  });

  test('429 remains an error; manual retry before Retry-After sends no HTTP',
      () async {
    var count = 0;
    final dio = Dio()
      ..interceptors.add(InterceptorsWrapper(onRequest: (r, h) {
        count++;
        h.reject(DioException(
            requestOptions: r,
            response: Response(
                requestOptions: r,
                statusCode: 429,
                headers: Headers.fromMap({
                  'retry-after': ['120']
                }))));
      }));
    final controller = CortesController(CortesRepository(api: FinanzasApi(dio)),
        demoMode: false);
    addTearDown(controller.dispose);
    await controller.load();
    expect(controller.state.hasError, isTrue);
    expect(
        controller.state.error.toString(), contains('Demasiadas solicitudes'));
    await controller.load();
    await controller.load();
    expect(count, 1);
    expect(controller.state.hasError, isTrue);
  });

  test('500 is not empty and no automatic retry occurs', () async {
    var count = 0;
    final dio = Dio()
      ..interceptors.add(InterceptorsWrapper(onRequest: (r, h) {
        count++;
        h.reject(DioException(
            requestOptions: r,
            response: Response(requestOptions: r, statusCode: 500)));
      }));
    final controller = CortesController(CortesRepository(api: FinanzasApi(dio)),
        demoMode: false);
    addTearDown(controller.dispose);
    await controller.load();
    expect(controller.state.hasError, isTrue);
    expect(count, 1);
  });

  test('only a valid empty list produces empty state', () async {
    final dio = Dio()
      ..interceptors.add(InterceptorsWrapper(onRequest: (r, h) {
        h.resolve(Response(
            requestOptions: r, data: {'data': <dynamic>[], 'total': 0}));
      }));
    final controller = CortesController(CortesRepository(api: FinanzasApi(dio)),
        demoMode: false);
    addTearDown(controller.dispose);
    await controller.load();
    expect(controller.state.requireValue, isEmpty);
  });

  test('409 period duplicate is translated into a clear, non-technical message',
      () {
    final error = DioException(
      requestOptions: RequestOptions(path: '/finanzas/cortes'),
      response: Response(
        requestOptions: RequestOptions(path: '/finanzas/cortes'),
        statusCode: 409,
        data: {
          'message':
              'Ya existe un corte no cancelado para el período seleccionado. Consulta el corte existente desde el listado.',
          'statusCode': 409,
        },
      ),
      type: DioExceptionType.badResponse,
    );
    final message = CortesRepository().userFacingWriteError(error);
    expect(message, contains('Ya existe un corte para este período'));
    expect(message, isNot(contains('DioException')));
    expect(message, isNot(contains('status code')));
  });

  test('409 distribution conflict keeps the server reason readable', () {
    final error = DioException(
      requestOptions: RequestOptions(path: '/finanzas/cortes/cut/generar'),
      response: Response(
        requestOptions: RequestOptions(path: '/finanzas/cortes/cut/generar'),
        statusCode: 409,
        data: {
          'message':
              'No se puede generar el corte todavía. 1 pago(s) Validados aún requieren configurar o confirmar su distribución.',
          'pagos': [
            {'cantidad_comisiones_pendientes': 2, 'monto_pendiente': '15.00'}
          ],
        },
      ),
      type: DioExceptionType.badResponse,
    );
    expect(CortesRepository().userFacingWriteError(error),
        contains('requieren configurar o confirmar su distribución'));
  });

  test('failed detail refresh cannot lose a successful POST or resend it',
      () async {
    var posts = 0;
    final dio = Dio()
      ..interceptors.add(InterceptorsWrapper(onRequest: (r, h) {
        if (r.method == 'POST') {
          posts++;
          h.resolve(Response(requestOptions: r, data: cut()));
        } else if (r.path == '/finanzas/cortes') {
          h.resolve(Response(
              requestOptions: r, data: {'data': <dynamic>[], 'total': 0}));
        } else {
          h.reject(DioException(
              requestOptions: r,
              response: Response(requestOptions: r, statusCode: 500)));
        }
      }));
    final repo = CortesRepository(api: FinanzasApi(dio));
    final controller = CortesController(repo, demoMode: false);
    addTearDown(controller.dispose);
    await controller.load();
    final created = await controller.createDemo(
        periodStart: DateTime(2026, 11, 13), actor: 'Admin');
    await expectLater(repo.loadDetail(created.id), throwsStateError);
    expect(controller.state.requireValue!.single.id, created.id);
    expect(posts, 1);
  });
}
