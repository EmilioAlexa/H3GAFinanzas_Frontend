import 'dart:collection';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:h3ga_finanzas/app/config/env.dart';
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
PagoModel _payment(String state, {String actor = _id}) => PagoModel.fromJson({
      'id': _id,
      'contrato_id': _id,
      'forma_pago_id': 72,
      'estado_pago_id': 19,
      'monto': '10.00',
      'fecha_pago': null,
      'registrado_por': actor,
      'formas_pago': {'nombre': 'Efectivo'},
      'estados_pago': {'nombre': state},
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
    final button =
        find.widgetWithText(FilledButton, 'Registrar y enviar a revisión');
    expect(tester.widget<FilledButton>(button).onPressed, isNull);
    expect(tester.takeException(), isNull);
  }, skip: AppEnv.demoMode);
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
      dio.interceptors.add(InterceptorsWrapper(onRequest: (request, handler) {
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
                  methods: [(id: 1, name: 'Transferencia')],
                  chargeTypes: <PagoOption>[],
                  receivers: <PaymentReceiver>[],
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
      await tap(find.text('Transferencia').last);
      final amount = find.byWidgetPredicate((widget) =>
          widget is TextField && widget.decoration?.labelText == 'Monto');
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
    }, skip: AppEnv.demoMode);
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
