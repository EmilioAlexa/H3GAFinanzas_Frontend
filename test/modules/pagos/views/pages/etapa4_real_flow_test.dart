import 'dart:collection';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:h3ga_finanzas/app/theme/app_theme.dart';
import 'package:h3ga_finanzas/core/platform/selected_file.dart';
import 'package:h3ga_finanzas/core/storage/token_storage.dart';
import 'package:h3ga_finanzas/modules/auth/auth.dart';
import 'package:h3ga_finanzas/modules/contratos/models/contrato_model.dart';
import 'package:h3ga_finanzas/modules/pagos/controllers/pago_options_controller.dart';
import 'package:h3ga_finanzas/modules/pagos/controllers/pagos_controller.dart';
import 'package:h3ga_finanzas/modules/pagos/models/pago_model.dart';
import 'package:h3ga_finanzas/modules/pagos/repositories/pagos_repository.dart';
import 'package:h3ga_finanzas/modules/pagos/views/pages/pago_form_page.dart';
import 'package:h3ga_finanzas/modules/pagos/views/widgets/payment_evidence_widgets.dart';
import 'package:h3ga_finanzas/modules/validacion/views/pages/validacion_detalle_page.dart';
import 'package:intl/date_symbol_data_local.dart';

const _id = '00000000-0000-4000-8000-000000000001';
PagoModel _payment(String state,
        {String actor = _id,
        bool evidence = false,
        bool coordinated = false,
        bool evidenceDeleted = false,
        String method = 'Efectivo',
        String? date}) =>
    PagoModel.fromJson({
      'id': _id,
      'contrato_id': _id,
      'forma_pago_id': 72,
      'estado_pago_id': 19,
      'reenvio_coordinado': coordinated,
      'monto': '10.00',
      'fecha_pago': date,
      'registrado_por': actor,
      'formas_pago': {'nombre': method},
      'estados_pago': {'nombre': state},
      if (evidence)
        'evidencias_pago': [
          {
            'id': 'evidence-test',
            'nombre_original': 'evidencia-previa.pdf',
            'vigente': !evidenceDeleted,
            'puede_eliminar': coordinated && !evidenceDeleted,
            if (evidenceDeleted) 'eliminacion': 'eliminada',
            'tipos_evidencia_pago': {
              'nombre': method == 'Transferencia'
                  ? 'Comprobante bancario'
                  : 'Comprobante de efectivo'
            },
          },
        ],
      'contratos': {
        'folio': 'APD Test',
        'cliente_id': _id,
        'asesor_id': _id,
        'clientes': {'nombre': 'Cliente Test'},
        'servicios': {'nombre': 'APD'}
      },
    });

Future<void> main() async {
  await initializeDateFormatting('es_MX');
  PagosRepository repository() {
    final dio = Dio();
    dio.interceptors.add(InterceptorsWrapper(
        onRequest: (request, handler) =>
            handler.resolve(Response(requestOptions: request, data: {
              'data': <Object>[],
              'pagination': {'page': 1, 'total': 0, 'totalPages': 0},
            }))));
    return PagosRepository(dio: dio);
  }

  Widget page(Widget child, UserRole role, {PagoModel? payment}) =>
      ProviderScope(
        overrides: [
          authControllerProvider.overrideWith((ref) => _Auth(role)),
          pagosRepositoryProvider.overrideWithValue(repository()),
          pagoOptionsProvider.overrideWith((ref, role) async => (
                contracts: <ContratoModel>[],
                methods: <PagoOption>[],
                chargeTypes: <PagoOption>[],
                receivers: <PaymentReceiver>[],
                receiverMessage: null,
                methodError: null,
                chargeError: null,
              )),
          if (payment != null)
            pagoDetailProvider(_id).overrideWith((ref) async => payment),
        ],
        child: MaterialApp(theme: AppTheme.light, home: Scaffold(body: child)),
      );
  testWidgets(
      'formulario real conserva secciones con catálogos vacíos y bloquea alta',
      (tester) async {
    await tester.pumpWidget(page(const PagoFormPage(), UserRole.asesor));
    await tester.pumpAndSettle();
    expect(find.text('Relación del pago'), findsOneWidget);
    expect(find.text('Información del pago'), findsOneWidget);
    expect(find.text('Evidencia'), findsOneWidget);
    expect(find.text('No hay métodos de pago activos.'), findsOneWidget);
    expect(find.text('Actualizar opciones'), findsNothing);
    final button =
        find.widgetWithText(FilledButton, 'Registrar y enviar a revisión');
    expect(tester.widget<FilledButton>(button).onPressed, isNull);
    expect(tester.takeException(), isNull);
  }, tags: 'api-mode');

  testWidgets('reintentar opciones solo aparece ante un error de carga',
      (tester) async {
    var attempts = 0;
    await tester.pumpWidget(ProviderScope(overrides: [
      authControllerProvider.overrideWith((_) => _Auth(UserRole.asesor)),
      pagosRepositoryProvider.overrideWithValue(repository()),
      pagoOptionsProvider.overrideWith((_, __) async {
        if (++attempts == 1) {
          throw StateError('Catálogo temporalmente no disponible');
        }
        return (
          contracts: <ContratoModel>[],
          methods: [(id: 72, name: 'Transferencia')],
          chargeTypes: <PagoOption>[],
          receivers: <PaymentReceiver>[],
          receiverMessage: null,
          methodError: null,
          chargeError: null,
        );
      }),
    ], child: const MaterialApp(home: Scaffold(body: PagoFormPage()))));
    await tester.pumpAndSettle();
    final retry = find.text('Reintentar carga');
    await tester.ensureVisible(retry);
    await tester.tap(retry);
    await tester.pumpAndSettle();
    expect(attempts, 2);
    expect(retry, findsNothing);
    expect(find.text('Actualizar opciones'), findsNothing);
    expect(tester.takeException(), isNull);
  }, tags: 'api-mode');

  for (final width in [390.0, 768.0, 1024.0, 1366.0, 1920.0]) {
    testWidgets(
        'final authorization preserves a real conflict and reloads at $width',
        (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 900);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      var reads = 0;
      var writes = 0;
      final previouslyValidated = width != 390.0;
      final conflict = previouslyValidated
          ? 'El estado Validado no admite transiciones'
          : 'La validación excedería el importe esperado de la obligación';
      final dio = Dio()
        ..interceptors.add(InterceptorsWrapper(onRequest: (r, h) {
          if (r.method == 'PATCH') {
            writes++;
            expect(r.path, '/finanzas/pagos/$_id/estado');
            expect((r.data as Map)['accion'], 'validar');
            h.reject(DioException(
                requestOptions: r,
                response: Response(requestOptions: r, statusCode: 409, data: {
                  'message': conflict,
                })));
          } else {
            h.resolve(Response(requestOptions: r, data: <Object>[]));
          }
        }));
      await tester.pumpWidget(ProviderScope(
          overrides: [
            authControllerProvider
                .overrideWith((_) => _Auth(UserRole.administrador)),
            pagosRepositoryProvider
                .overrideWithValue(PagosRepository(dio: dio)),
            pagoDetailProvider(_id).overrideWith((_) async => _payment(
                ++reads == 1 || !previouslyValidated
                    ? 'Pendiente de autorización'
                    : 'Validado',
                evidence: true)),
            evidenceBytesProvider('evidence-test')
                .overrideWith((_) async => Uint8List(0)),
          ],
          child: MaterialApp(
              theme: AppTheme.light,
              home: const Scaffold(
                  body: ValidacionDetallePage(paymentId: _id)))));
      await tester.pumpAndSettle();
      final approve = find.widgetWithText(FilledButton, 'Aprobar pago');
      final reject = find.widgetWithText(FilledButton, 'Rechazar pago');
      if (width == 390.0) {
        expect(tester.getTopLeft(reject).dy,
            greaterThan(tester.getBottomLeft(approve).dy));
      }
      if (width == 1920.0) {
        expect(tester.getTopLeft(reject).dy, tester.getTopLeft(approve).dy);
      }
      await tester.ensureVisible(approve);
      await tester.tap(approve);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Confirmar'));
      await tester.pumpAndSettle();
      expect(writes, 1);
      expect(reads, 2);
      expect(find.text(conflict), findsOneWidget);
      expect(find.text('Estado actualizado.'), findsNothing);
      expect(approve, previouslyValidated ? findsNothing : findsOneWidget);
      expect(tester.takeException(), isNull);
    }, tags: 'api-mode');
  }
  testWidgets('financiero no puede enviar a autorización sin evidencia vigente',
      (tester) async {
    await tester.pumpWidget(page(const ValidacionDetallePage(paymentId: _id),
        UserRole.administradorFinanciero,
        payment: _payment('Pendiente de revisión financiera')));
    await tester.pumpAndSettle();
    final approve = find.widgetWithText(FilledButton, 'Enviar a autorización');
    expect(tester.widget<FilledButton>(approve).onPressed, isNull);
    expect(
        tester
            .widget<FilledButton>(
                find.widgetWithText(FilledButton, 'Rechazar pago'))
            .onPressed,
        isNotNull);
    expect(tester.takeException(), isNull);
  });
  testWidgets('corrección queda bloqueada si otro usuario registró el pago',
      (tester) async {
    await tester.pumpWidget(page(
        const PagoFormPage(paymentId: _id), UserRole.asesor,
        payment: _payment('Rechazado',
            actor: '00000000-0000-4000-8000-000000000002')));
    await tester.pumpAndSettle();
    expect(find.text('Pago no editable'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final (coordinated, keepEvidence) in [
    (false, false),
    (true, false),
    (true, true)
  ]) {
    testWidgets(
        keepEvidence
            ? 'el reenvío conserva automáticamente el comprobante previo'
            : coordinated
                ? 'el reenvío coordinado espera evidencia persistida antes del PATCH'
                : 'una corrección confirmada solo reintenta su evidencia pendiente',
        (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1024, 1100);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      var corrections = 0;
      var uploads = 0;
      var deletions = 0;
      void Function()? finishList;
      final dio = Dio()
        ..interceptors.add(InterceptorsWrapper(onRequest: (r, h) {
          if (r.path.endsWith('/eliminar')) {
            deletions++;
            expect(r.path,
                '/finanzas/pagos/$_id/evidencias/evidence-test/eliminar');
            expect((r.data as Map)['motivo'], 'Archivo equivocado');
            h.resolve(Response(
                requestOptions: r, data: {'eliminacion': 'eliminada'}));
          } else if (r.path.endsWith('/corregir')) {
            corrections++;
            expect(r.path, '/finanzas/pagos/$_id/corregir');
            final payload = r.data as Map;
            expect(payload.containsKey('contrato_id'), isFalse);
            if (coordinated) {
              expect(uploads, keepEvidence ? 0 : 2);
              expect(payload.containsKey('evidencias_reenvio_ids'), isFalse);
            }
            h.resolve(Response(requestOptions: r, data: {
              'id': _id,
              'contrato_id': _id,
              'monto': '12.00',
            }));
          } else if (r.path.endsWith('/evidencias')) {
            uploads++;
            if (coordinated) {
              expect(r.queryParameters['forma_pago_correccion'], 72);
            }
            if (uploads == 1) {
              h.reject(DioException(
                  requestOptions: r,
                  response: Response(
                      requestOptions: r,
                      statusCode: 500,
                      data: {'message': 'Fallo de storage simulado'})));
            } else {
              h.resolve(Response(requestOptions: r, data: {
                'id': 'archivo-sintetico',
                'vigente': true,
                'tipos_evidencia_pago': {'nombre': 'Comprobante bancario'},
              }));
            }
          } else if (r.method == 'GET' &&
              r.path == '/finanzas/pagos' &&
              corrections > 0) {
            finishList =
                () => h.resolve(Response(requestOptions: r, data: <Object>[]));
          } else {
            h.resolve(Response(requestOptions: r, data: <Object>[]));
          }
        }));
      final router = GoRouter(initialLocation: '/editar', routes: [
        GoRoute(
            path: '/editar',
            builder: (_, __) =>
                const Scaffold(body: PagoFormPage(paymentId: _id))),
        GoRoute(
            path: '/pagos/$_id',
            builder: (_, __) => const Scaffold(body: Text('Mismo pago'))),
      ]);
      addTearDown(router.dispose);
      await tester.pumpWidget(ProviderScope(
          overrides: [
            authControllerProvider.overrideWith((_) => _Auth(UserRole.asesor)),
            pagosRepositoryProvider
                .overrideWithValue(PagosRepository(dio: dio)),
            pagoDetailProvider(_id).overrideWith((_) async => _payment(
                corrections == 0
                    ? 'Rechazado'
                    : 'Pendiente de revisión financiera',
                evidence: corrections == 0,
                coordinated: coordinated,
                evidenceDeleted: deletions > 0,
                method: 'Transferencia',
                date: '2026-12-10T15:00:00Z')),
            paymentEvidencePickerProvider.overrideWithValue(() async =>
                SelectedFile(
                    name: 'nueva.pdf',
                    bytes: Uint8List.fromList('%PDF-1'.codeUnits))),
            pagoOptionsProvider.overrideWith((_, __) async => (
                  contracts: [
                    ContratoModel.fromJson({
                      'id': _id,
                      'cliente_id': _id,
                      'asesor_id': _id,
                      'servicio_id': 4,
                      'folio': 'Historic APD',
                      'fecha_contrato': '2026-12-01',
                      'creado_en': '2026-12-01T15:00:00Z',
                      'estado_contrato_id': 108,
                      'clientes': {'nombre': 'Cliente Test'},
                      'servicios': {'nombre': 'APD', 'codigo_folio': 'APD'},
                    })
                  ],
                  methods: [(id: 72, name: 'Transferencia')],
                  chargeTypes: <PagoOption>[],
                  receivers: <PaymentReceiver>[],
                  receiverMessage: null,
                  methodError: null,
                  chargeError: null,
                )),
          ],
          child:
              MaterialApp.router(theme: AppTheme.light, routerConfig: router)));
      await tester.pumpAndSettle();
      expect(find.text('evidencia-previa.pdf'), findsOneWidget);
      expect(find.text('Usar al reenviar'), findsNothing);
      final reason = find.byWidgetPredicate((w) =>
          w is TextField &&
          w.decoration?.labelText == 'Motivo de corrección *');
      await tester.ensureVisible(reason);
      await tester.enterText(reason, 'Importe corregido');
      Future<void> tap(String label) async {
        final button = find.text(label);
        await tester.ensureVisible(button);
        await tester.tap(button);
        await tester.pumpAndSettle();
      }

      if (keepEvidence) {
        await tap('Guardar y reenviar a revisión');
        expect(corrections, 1);
        expect(uploads, 0);
        expect(deletions, 0);
        expect(find.text('Mismo pago'), findsOneWidget);
        finishList!();
        await tester.pumpAndSettle();
        return;
      }
      if (coordinated) {
        await tap('Seleccionar archivos');
        final removeLocal = find.byTooltip('Quitar archivo');
        await tester.ensureVisible(removeLocal);
        await tester.tap(removeLocal);
        await tester.pumpAndSettle();
        expect(deletions, 0);
        expect(uploads, 0);
        expect(find.text('evidencia-previa.pdf'), findsOneWidget);
        await tap('Eliminar evidencia');
        expect(deletions, 0);
        await tester.enterText(
            find.widgetWithText(TextField, 'Motivo *'), 'Archivo equivocado');
        await tester.pump();
        await tap('Eliminar definitivamente');
        expect(deletions, 1);
        expect(
            find.textContaining('Eliminada definitivamente'), findsOneWidget);
      }
      await tap('Seleccionar archivos');
      await tap('Guardar y reenviar a revisión');
      expect(corrections, coordinated ? 0 : 1);
      expect(find.text('Pago no editable'), findsNothing);
      await tap(coordinated
          ? 'Guardar y reenviar a revisión'
          : 'Reintentar evidencia');
      expect(corrections, 1);
      expect(uploads, 2);
      expect(find.text('Mismo pago'), findsOneWidget);
      expect(finishList, isNotNull);
      finishList!();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }, tags: 'api-mode');
  }

  for (final width in [390.0, 768.0, 1024.0, 1366.0, 1920.0]) {
    testWidgets(
        'reintenta el alta incierta y solo el archivo pendiente a $width',
        (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 1000);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final sends = <Map<String, dynamic>>[];
      final uploads = <(String, String?)>[];
      final files = Queue.of([
        for (final name in ['primero.pdf', 'segundo.pdf'])
          SelectedFile(
              name: name, bytes: Uint8List.fromList('%PDF-1'.codeUnits)),
      ]);
      final dio = Dio();
      void Function()? finishSchedule;
      var scheduleReads = 0;
      dio.interceptors.add(InterceptorsWrapper(onRequest: (request, handler) {
        if (request.path.startsWith('/finanzas/pagos-programados/')) {
          final id = request.path.split('/').last;
          final hasBalance = id == 'schedule-1';
          final delayed = hasBalance && ++scheduleReads == 1;
          void reply() =>
              handler.resolve(Response(requestOptions: request, data: {
                'id': id,
                'contrato_id': _id,
                'numero_pago': hasBalance ? 1 : 4,
                'estado_operativo': {'nombre': 'Pendiente'},
                'fecha_vencimiento': '2026-12-15',
                'tipos_cobro': {'nombre': 'Mensualidad'},
                'monto_esperado': hasBalance ? '200.00' : null,
                'monto_abonado_validado': delayed ? '60.00' : '40.00',
                'saldo_pendiente_confirmado':
                    hasBalance ? (delayed ? '140.00' : '160.00') : null,
                if (!hasBalance)
                  'motivo_saldo_no_disponible': 'IMPORTE_NO_DEFINIDO',
              }));
          if (delayed) {
            finishSchedule = reply;
          } else {
            reply();
          }
          return;
        }
        if (request.path == '/finanzas/pagos-programados') {
          handler.resolve(Response(requestOptions: request, data: {
            'data': [
              for (final (number, state, balance) in [
                (1, 'Vencido', '160.00'),
                (2, 'Cubierto', '0.00'),
                (3, 'Cancelado', null),
                (4, 'Pendiente', null),
              ])
                {
                  'id': 'schedule-$number',
                  'contrato_id': _id,
                  'numero_pago': number,
                  'estado_operativo': {'nombre': state},
                  'tipo_cobro_id': 1,
                  'tipos_cobro': {'nombre': 'Mensualidad'},
                  'fecha_vencimiento': '2026-12-15',
                  'monto_esperado': balance == null ? null : '200.00',
                  'monto_abonado_validado': '40.00',
                  'saldo_pendiente_confirmado': balance,
                  if (number == 4)
                    'motivo_saldo_no_disponible': 'IMPORTE_NO_DEFINIDO',
                },
            ],
            'pagination': {'page': 1, 'total': 4, 'totalPages': 1},
          }));
          return;
        }
        if (request.method == 'POST' && request.path == '/finanzas/pagos') {
          final draft = Map<String, dynamic>.from(request.data as Map);
          sends.add(draft);
          if (sends.length == 1) {
            handler.reject(DioException(
                requestOptions: request,
                type: DioExceptionType.receiveTimeout));
            return;
          }
          handler.resolve(Response(requestOptions: request, data: {
            'id': draft['solicitud_id'],
            'contrato_id': _id,
            'monto': '100',
          }));
          return;
        }
        if (request.method == 'POST' && request.path.endsWith('/evidencias')) {
          final form = request.data as FormData;
          uploads.add((request.path, form.files.single.value.filename));
          if (uploads.length == 2) {
            handler.reject(DioException(
                requestOptions: request,
                type: DioExceptionType.badResponse,
                response: Response(
                    requestOptions: request,
                    statusCode: 500,
                    data: {
                      'message': 'Almacenamiento temporalmente indisponible'
                    })));
            return;
          }
          handler.resolve(Response(
              requestOptions: request,
              data: {'id': 'evidencia-${uploads.length}'}));
          return;
        }
        handler.resolve(Response(requestOptions: request, data: {
          'data': <Object>[],
          'pagination': {'page': 1, 'total': 0, 'totalPages': 0},
        }));
      }));
      final router = GoRouter(routes: [
        GoRoute(
            path: '/',
            builder: (_, __) => const Scaffold(body: PagoFormPage())),
        GoRoute(
            path: '/pagos/:id',
            builder: (_, state) =>
                Scaffold(body: Text('Pago ${state.pathParameters['id']}'))),
      ]);
      addTearDown(router.dispose);
      await tester.pumpWidget(ProviderScope(
          overrides: [
            authControllerProvider
                .overrideWith((ref) => _Auth(UserRole.administrador)),
            pagosRepositoryProvider
                .overrideWithValue(PagosRepository(dio: dio)),
            paymentEvidencePickerProvider
                .overrideWithValue(() async => files.removeFirst()),
            pagoOptionsProvider.overrideWith((ref, role) async => (
                  contracts: [
                    ContratoModel.fromJson({
                      'id': _id,
                      'cliente_id': _id,
                      'asesor_id': _id,
                      'servicio_id': 1,
                      'folio': 'FOLIO M40',
                      'fecha_contrato': '2026-12-01',
                      'creado_en': '2026-12-01',
                      'estado_contrato_id': 109,
                      'estados_contratos': {'nombre': 'Finalizado'},
                      'clientes': {'nombre': 'Cliente Test'},
                      'servicios': {'nombre': 'M40', 'codigo_folio': 'M40'},
                    }),
                    for (final paused in [false, true])
                      ContratoModel.fromJson({
                        'id': paused ? 'paused-contract' : 'other-contract',
                        'cliente_id': paused ? 'paused-client' : 'other-client',
                        'asesor_id': _id,
                        'servicio_id': 1,
                        'folio': paused ? 'PAUSADO' : 'FOLIO M10',
                        'fecha_contrato': '2026-12-01',
                        'creado_en': '2026-12-01',
                        'estado_contrato_id': 108,
                        'estados_contratos': {'nombre': 'Activo'},
                        'clientes': {
                          'nombre': paused ? 'Cliente pausado' : 'José Julián',
                          'pausado': paused,
                        },
                        'servicios': {'nombre': 'M10', 'codigo_folio': 'M10'},
                      }),
                  ],
                  methods: [
                    (id: 1, name: 'Transferencia'),
                    (id: 2, name: 'Efectivo')
                  ],
                  chargeTypes: <PagoOption>[],
                  receivers: [(id: _id, name: 'Receptor activo')],
                  receiverMessage: null,
                  methodError: null,
                  chargeError: null,
                )),
          ],
          child:
              MaterialApp.router(routerConfig: router, theme: AppTheme.light)));
      await tester.pumpAndSettle();
      Future<void> tap(Finder f) async {
        await tester.ensureVisible(f);
        await tester.tap(f);
        await tester.pumpAndSettle();
      }

      Finder label(String name) => find.byWidgetPredicate((widget) =>
          widget is InputDecorator && widget.decoration.labelText == name);
      await tap(label('Cliente'));
      expect(find.text('Cliente pausado'), findsNothing);
      final search = find.byWidgetPredicate((widget) =>
          widget is TextField && widget.decoration?.labelText == 'Buscar');
      await tester.enterText(search, '  teST  ');
      await tester.pumpAndSettle();
      await tap(find.text('Cliente Test').last);
      await tap(label('Contrato'));
      await tap(find.text('FOLIO M40 · M40').last);
      if (width == 1366) {
        await tap(label('Cliente'));
        await tester.enterText(search, 'jose julian');
        await tester.pumpAndSettle();
        await tap(find.text('José Julián').last);
        expect(find.text('Se asigna con el contrato'), findsOneWidget);
        expect(find.text('FOLIO M40 · M40'), findsNothing);
        await tap(label('Contrato'));
        await tap(find.text('FOLIO M10 · M10').last);
      }
      await tap(label('Método de pago'));
      await tap(find.text(width == 1920 ? 'Efectivo' : 'Transferencia').last);
      if (width == 1920) {
        expect(find.textContaining('Folio de recibo'), findsNothing);
        await tap(label('Recibido por *'));
        await tap(find.text('Receptor activo').last);
      }
      final amount = find.byWidgetPredicate((widget) =>
          widget is TextField && widget.decoration?.labelText == 'Monto');
      if (width == 390) {
        await tap(label('Pago programado'));
        expect(find.textContaining('Mensualidad 2'), findsNothing);
        expect(find.textContaining('Mensualidad 3'), findsNothing);
        await tap(find.textContaining('Mensualidad 1').last);
        expect(tester.widget<TextField>(amount).controller!.text, '160');
        expect(find.text('Abonos validados'), findsOneWidget);
        await tester.ensureVisible(amount);
        await tester.enterText(amount, '200');
        expect(finishSchedule, isNotNull);
        finishSchedule!();
        await tester.pumpAndSettle();
        expect(tester.widget<TextField>(amount).controller!.text, '200');
        expect(find.textContaining('El monto supera'), findsOneWidget);
        await tap(label('Pago programado'));
        await tap(find.textContaining('Mensualidad 4').last);
        expect(tester.widget<TextField>(amount).controller!.text, '200');
        expect(find.text('La obligación aún no tiene un importe esperado.'),
            findsOneWidget);
        await tap(label('Pago programado'));
        await tap(find.textContaining('Mensualidad 1').last);
        expect(tester.widget<TextField>(amount).controller!.text, '160');
      }
      await tester.ensureVisible(amount);
      await tester.enterText(amount, '100');
      await tester.pumpAndSettle();
      await tap(find.text('Seleccionar archivos'));
      await tap(find.text('Seleccionar archivos'));
      await tap(find.text('Registrar y enviar a revisión'));
      expect(uploads, isEmpty);
      expect(find.textContaining('aún no confirmó'), findsOneWidget);
      await tap(find.text('Verificar y reintentar registro'));
      expect(sends, hasLength(2));
      expect(sends[1], sends[0]);
      expect(sends.first['monto'], '100');
      if (width == 390) expect(sends.first['pago_programado_id'], 'schedule-1');
      if (width == 1920) {
        expect(sends.first['recibido_por'], _id);
        expect(sends.first.containsKey('folio_recibo'), isFalse);
        expect(sends.first.containsKey('referencia_pago'), isFalse);
      }
      expect(
          sends.first['contrato_id'], width == 1366 ? 'other-contract' : _id);
      expect(find.text('El pago se guardó. Completa la evidencia pendiente.'),
          findsOneWidget);
      expect(find.text('primero.pdf'), findsNothing);
      expect(find.text('segundo.pdf'), findsOneWidget);
      final id = sends.first['solicitud_id'];
      await tap(find.text('Reintentar evidencia'));
      expect(sends, hasLength(2));
      expect(uploads.map((upload) => upload.$1).toSet(),
          {'/finanzas/pagos/$id/evidencias'});
      expect(uploads.map((upload) => upload.$2),
          ['primero.pdf', 'segundo.pdf', 'segundo.pdf']);
      expect(find.text('Pago $id'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }, tags: 'api-mode');
  }
}

class _Auth extends AuthController {
  _Auth(UserRole role)
      : super(AuthRepository(Dio(), const TokenStorage(FlutterSecureStorage())),
            demoMode: true, demoRole: role) {
    state = AsyncData(AuthSessionModel(
        id: _id, name: 'Sesión Test', email: 'test@example.test', role: role));
  }
}
