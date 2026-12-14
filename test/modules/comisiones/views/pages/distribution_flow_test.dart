import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:h3ga_finanzas/app/theme/app_theme.dart';
import 'package:h3ga_finanzas/core/network/finanzas_api.dart';
import 'package:h3ga_finanzas/core/platform/file_platform.dart';
import 'package:h3ga_finanzas/core/platform/selected_file.dart';
import 'package:h3ga_finanzas/core/storage/token_storage.dart';
import 'package:h3ga_finanzas/modules/auth/auth.dart';
import 'package:h3ga_finanzas/modules/comisiones/controllers/comisiones_controller.dart';
import 'package:h3ga_finanzas/modules/comisiones/repositories/comisiones_repository.dart';
import 'package:h3ga_finanzas/modules/comisiones/views/pages/comision_configuracion_page.dart';
import 'package:h3ga_finanzas/modules/comisiones/views/pages/comision_detalle_page.dart';
import 'package:h3ga_finanzas/modules/comisiones/views/widgets/distribution_actions.dart';

void main() {
  for (final status in [400, 403, 404, 409, 500]) {
    testWidgets(
        'configuration reports HTTP $status without a version diagnosis',
        (tester) async {
      final api = _Api()..configurationError = status;
      await _open(tester, api, navigation: true, directConfiguration: true);
      await _tap(tester, find.text('Guardar configuración del contrato'));
      expect(find.textContaining('HTTP $status'), findsOneWidget);
      expect(find.textContaining('necesita la versión actual'), findsNothing);
      if (status == 400) {
        expect(find.textContaining('property pago_id should not exist'),
            findsOneWidget);
      }
      expect(api.settings, hasLength(1));
      expect(api.listReads, 1);
    }, tags: 'api-mode');
  }

  for (final withPayment in [true, false]) {
    testWidgets(
        'incompatible HTTP 200 save response is not reported as success ($withPayment)',
        (tester) async {
      final api = _Api()..configurationMalformed = true;
      await _open(tester, api,
          navigation: true, directConfiguration: !withPayment);
      if (withPayment) await _tap(tester, find.text('Configurar contrato'));
      await _tap(tester, find.text('Guardar configuración del contrato'));
      expect(find.textContaining('La API no'), findsOneWidget);
      expect(find.textContaining('Configuración guardada'), findsNothing);
      expect(api.settings.single.containsKey('pago_id'), withPayment);
      expect(api.listReads, 1);
    }, tags: 'api-mode');
  }

  testWidgets(
      'adds a manual destination without receptor and saves without selected payment',
      (tester) async {
    final api = _Api();
    await _open(tester, api, navigation: true, directConfiguration: true);
    await _tap(tester, find.text('Agregar comisión'));
    await _tap(tester, find.text('Bróker'));
    await tester.enterText(find.byType(TextField).last, '5');
    await tester.pumpAndSettle();
    final add = find.widgetWithText(FilledButton, 'Agregar comisión').last;
    expect(tester.widget<FilledButton>(add).onPressed, isNotNull);
    await _tap(tester, add);
    await _tap(tester, find.text('Guardar configuración del contrato'));
    expect(api.settings.single.containsKey('pago_id'), isFalse);
    expect(api.settings.single.containsKey('solicitud_id'), isFalse);
    final lines = (api.settings.single['configuracion'] as List)
        .cast<Map<String, Object?>>();
    expect(lines.singleWhere((line) => line['concepto_id'] == 52),
        {'concepto_id': 52, 'valor': '5'});
    expect(find.text('Configuración guardada para próximos pagos.'),
        findsOneWidget);
  }, tags: 'api-mode');

  testWidgets(
      'old HTTP 200 preview displays Empresa with null receiver and no upload capability',
      (tester) async {
    final api = _Api()
      ..examplePayment = true
      ..legacyPreview = true;
    await _open(tester, api);
    expect(find.text('Empresa'), findsWidgets);
    expect(find.textContaining('Ocurrió un error'), findsNothing);
    expect(find.text('Registrar transferencia'), findsNothing);
    expect(find.text('Confirmar dispersión individual'), findsOneWidget);
    expect(tester.takeException(), isNull);
  }, tags: 'api-mode');

  testWidgets(
      'malformed preview produces a retryable message and keeps the persisted rows',
      (tester) async {
    final api = _Api()
      ..examplePayment = true
      ..malformedPreview = true;
    await _open(tester, api);
    expect(find.textContaining('La distribución llegó incompleta'),
        findsOneWidget);
    expect(find.text('Empresa'), findsWidgets);
    api.malformedPreview = false;
    await _tap(tester, find.text('Volver a consultar la distribución'));
    expect(find.text('Confirmar dispersión individual'), findsOneWidget);
    expect(tester.takeException(), isNull);
  }, tags: 'api-mode');

  testWidgets(
      'selected payment is sent once and detail refreshes official distribution',
      (tester) async {
    final api = _Api()
      ..examplePayment = true
      ..pendingConfiguration = Completer<void>();
    await _open(tester, api,
        width: 390, role: UserRole.administradorFinanciero, navigation: true);
    await _tap(tester, find.text('Configurar contrato'));
    final save = find.text('Guardar configuración del contrato');
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.tap(save);
    await tester.pump(const Duration(milliseconds: 80));
    expect(api.settings, hasLength(1));
    expect(api.settings.single['pago_id'], 'payment');
    expect(api.settings.single['configuracion'], [
      {'concepto_id': 33, 'valor': '68'},
      {'concepto_id': 34, 'valor': '10'},
    ]);
    api.pendingConfiguration!.complete();
    await tester.pumpAndSettle();
    expect(find.textContaining('distribución del pago actualizada'),
        findsOneWidget);
    await _tap(tester, find.text('Detalle de comisión'));
    expect(find.text(r'$2,380.00'), findsOneWidget);
    expect(find.text(r'$350.00'), findsOneWidget);
    expect(find.text(r'$770.00'), findsOneWidget);
    expect(find.text('Confirmar dispersión individual'), findsNWidgets(3));
    expect(tester.takeException(), isNull);
  }, tags: 'api-mode');

  testWidgets(
      'timeout retries the same configuration key; blocked payment remains unchanged',
      (tester) async {
    final api = _Api()
      ..examplePayment = true
      ..configurationTimeout = true
      ..futureOnly = true;
    await _open(tester, api, navigation: true);
    await _tap(tester, find.text('Configurar contrato'));
    final save = find.text('Guardar configuración del contrato');
    await _tap(tester, save);
    expect(find.textContaining('No se pudo verificar el guardado'),
        findsOneWidget);
    api.configurationTimeout = false;
    await _tap(tester, save);
    expect(api.settings, hasLength(2));
    expect(api.settings[0], api.settings[1]);
    expect(find.textContaining('Pago reservado'), findsOneWidget);
    await _tap(tester, find.text('Detalle de comisión'));
    expect(find.text('100%'), findsWidgets);
    expect(find.text(r'$2,380.00'), findsNothing);
  }, tags: 'api-mode');

  for (final width in [390.0, 768.0, 1024.0, 1366.0, 1920.0]) {
    testWidgets('detail and three reviews at $width px use the real preview',
        (tester) async {
      final api = _Api();
      await _open(tester, api,
          width: width,
          role: width <= 768
              ? UserRole.administradorFinanciero
              : UserRole.administrador);
      await _tap(tester, find.text('Confirmar toda la dispersión'));
      expect(find.text('1 elegibles · \$12.50'), findsOneWidget);
      expect(_filled(tester, 'Confirmar').onPressed, isNull);
      expect(find.textContaining('Pago reservado en un corte'), findsWidgets);
      await _tap(tester, find.text('Cancelar'));
      await _tap(tester, find.text('Registrar transferencia'));
      await _tap(tester, find.text('Adjuntar comprobante'));
      expect(find.text('fixture.pdf'), findsOneWidget);
      await _tap(tester, find.text('Cancelar'));
      await _tap(tester, find.text('Confirmar dispersión individual'));
      expect(_filled(tester, 'Confirmar').onPressed, isNotNull);
      await _tap(tester, find.text('Cancelar'));
      expect(api.posts, isEmpty);
      expect(api.uploads, isEmpty);
      expect(tester.takeException(), isNull);
    }, tags: 'api-mode');
  }

  testWidgets('advisor never reads preview or sees administrative operations',
      (tester) async {
    final api = _Api();
    await _open(tester, api, role: UserRole.asesor);
    expect(find.text('Mi comisión'), findsWidgets);
    expect(find.text('Confirmar dispersión individual'), findsNothing);
    expect(find.text('Registrar transferencia'), findsNothing);
    expect(api.previewReads, 0);
  }, tags: 'api-mode');

  testWidgets(
      'individual double tap and lost response reconcile exact audit key',
      (tester) async {
    final api = _Api()
      ..loseConfirmation = true
      ..pending = Completer<void>();
    await _open(tester, api);
    await _tap(tester, find.text('Confirmar dispersión individual'));
    final submit = find.widgetWithText(FilledButton, 'Confirmar');
    await tester.tap(submit);
    await tester.tap(submit);
    await tester.pump(const Duration(milliseconds: 100));
    expect(api.posts, hasLength(1));
    expect(_filled(tester, 'Confirmar').onPressed, isNull);
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(submit, findsOneWidget);
    api.pending!.complete();
    await tester.pumpAndSettle();
    expect(find.textContaining('Verificada en el historial'), findsOneWidget);
    expect(api.posts.single['comision_ids'], ['advisor-line']);
    expect(api.posts.single['general'], false);
    expect(api.uploads, isEmpty);
    await _tap(tester, find.text('Cerrar'));
    expect(api.listReads, 2);
    expect(find.text('Confirmación administrativa registrada'), findsOneWidget);
  }, tags: 'api-mode');

  testWidgets(
      'administrative retry reuses the request id after closing the dialog',
      (tester) async {
    final api = _Api()..dropConfirmation = true;
    await _open(tester, api);
    await _tap(tester, find.text('Confirmar dispersión individual'));
    await _tap(tester, find.widgetWithText(FilledButton, 'Confirmar'));
    expect(find.text('Consultar resultado'), findsOneWidget);
    await _tap(tester, find.text('Cerrar'));
    api.dropConfirmation = false;
    await _tap(tester, find.text('Confirmar dispersión individual'));
    await _tap(tester, find.text('Consultar resultado'));
    await _tap(tester, find.text('Reenviar mismo intento'));
    expect(api.posts, hasLength(2));
    expect(api.posts[0], api.posts[1]);
    expect(
        find.text('Confirmación administrativa registrada.'), findsOneWidget);
  }, tags: 'api-mode');

  testWidgets(
      'general uses the full required selection; refresh error is separate',
      (tester) async {
    final api = _Api()
      ..blockDirector = false
      ..failRefresh = true;
    await _open(tester, api);
    await _tap(tester, find.text('Confirmar toda la dispersión'));
    await _tap(tester, find.widgetWithText(FilledButton, 'Confirmar'));
    expect(api.posts.single['comision_ids'], ['advisor-line', 'director-line']);
    expect(api.posts.single['general'], true);
    expect(
        find.text('Confirmación administrativa registrada.'), findsOneWidget);
    await _tap(tester, find.text('Cerrar'));
    expect(
        find.textContaining('No se pudo recargar el listado'), findsOneWidget);
  }, tags: 'api-mode');

  testWidgets(
      'transfer reopens with original reference, file and key; downloads via API',
      (tester) async {
    final api = _Api()..dropTransfer = true;
    final files = await _open(tester, api);
    await _tap(tester, find.text('Registrar transferencia'));
    expect(_filled(tester, 'Registrar transferencia').onPressed, isNull);
    await tester.enterText(find.byType(TextField), ' REF-SINTETICA ');
    await _tap(tester, find.text('Adjuntar comprobante'));
    await _tap(
        tester, find.widgetWithText(FilledButton, 'Registrar transferencia'));
    expect(api.uploads.single.fields.toMap()['referencia_transferencia'],
        'REF-SINTETICA');
    expect(api.uploads.single.files.single.value.contentType.toString(),
        'application/pdf');
    await _tap(tester, find.text('Cerrar'));
    api.dropTransfer = false;
    await _tap(tester, find.text('Registrar transferencia'));
    expect(find.text('fixture.pdf'), findsOneWidget);
    expect(find.text(' REF-SINTETICA '), findsNothing);
    expect(find.text('REF-SINTETICA'), findsOneWidget);
    await _tap(tester, find.text('Reenviar mismo intento'));
    expect(api.uploads, hasLength(2));
    expect(api.uploads.first.fields.toMap(), api.uploads.last.fields.toMap());
    expect(api.posts, isEmpty);
    expect(find.text('Transferencia registrada.'), findsOneWidget);
    await _tap(tester, find.text('Cerrar'));
    api.proofMissing = true;
    await _tap(tester, find.text('Ver comprobante'));
    expect(find.text('Comprobante de transferencia'), findsOneWidget);
    expect(find.text('Conflicto de prueba'), findsOneWidget);
    await _tap(tester, find.text('Cerrar'));
    api.proofMissing = false;
    await _tap(tester, find.text('Descargar comprobante'));
    expect(files.downloaded, 'comprobante-dispersion-receipt.pdf');
    expect(files.bytes, [37, 80, 68, 70]);
    expect(tester.takeException(), isNull);
  }, tags: 'api-mode');

  for (final status in [400, 401, 403, 404, 409, 500]) {
    testWidgets('administrative HTTP $status leaves a recoverable dialog',
        (tester) async {
      final api = _Api()..confirmationError = status;
      await _open(tester, api);
      await _tap(tester, find.text('Confirmar dispersión individual'));
      await _tap(tester, find.widgetWithText(FilledButton, 'Confirmar'));
      expect(api.posts, hasLength(1));
      expect(
          find.text('Confirmación administrativa registrada.'), findsNothing);
      expect(find.text('Cerrar'), findsOneWidget);
      if (status == 500) {
        expect(find.text('Consultar resultado'), findsOneWidget);
      }
      expect(tester.takeException(), isNull);
    }, tags: 'api-mode');
  }

  testWidgets(
      'late HTTP response after route is removed does not touch a disposed widget',
      (tester) async {
    final api = _Api()..pending = Completer<void>();
    await _open(tester, api);
    await _tap(tester, find.text('Confirmar dispersión individual'));
    await tester.tap(find.widgetWithText(FilledButton, 'Confirmar'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(api.posts, hasLength(1));
    await tester.pumpWidget(const SizedBox());
    api.pending!.complete();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  }, tags: 'api-mode');
}

extension on List<MapEntry<String, String>> {
  Map<String, String> toMap() => Map.fromEntries(this);
}

FilledButton _filled(WidgetTester tester, String label) =>
    tester.widget(find.widgetWithText(FilledButton, label));

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<_Files> _open(WidgetTester tester, _Api api,
    {double width = 1366,
    UserRole role = UserRole.administrador,
    bool navigation = false,
    bool directConfiguration = false}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, 870);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final files = _Files();
  final router = navigation
      ? GoRouter(
          initialLocation: directConfiguration
              ? '/comisiones/contratos/contract/configuracion'
              : '/comisiones/payment',
          routes: [
              GoRoute(
                  path: '/comisiones/:id',
                  builder: (_, state) => Scaffold(
                      body: ComisionDetallePage(
                          paymentId: state.pathParameters['id']!))),
              GoRoute(
                  path: '/comisiones/contratos/:id/configuracion',
                  builder: (_, state) => Scaffold(
                      body: ComisionConfiguracionPage(
                          contractId: state.pathParameters['id']!,
                          paymentId: state.uri.queryParameters['pago']))),
            ])
      : null;
  if (router != null) addTearDown(router.dispose);
  await tester.pumpWidget(ProviderScope(
      overrides: [
        authControllerProvider.overrideWith((ref) => _Session(role)),
        finanzasApiProvider.overrideWithValue(api.api),
        comisionesControllerProvider.overrideWith((ref, role) =>
            ComisionesController(ComisionesRepository(api: api.api), role,
                demoMode: false)),
        commissionFilePlatformProvider.overrideWithValue(files),
      ],
      child: router == null
          ? MaterialApp(
              theme: AppTheme.light,
              home: const Scaffold(
                  body: ComisionDetallePage(paymentId: 'payment')))
          : MaterialApp.router(theme: AppTheme.light, routerConfig: router)));
  await tester.pumpAndSettle();
  return files;
}

class _Files implements FilePlatform {
  String? downloaded;
  Uint8List? bytes;

  @override
  Future<SelectedFile?> chooseFile({bool allowPng = false}) async =>
      SelectedFile(
          name: 'fixture.pdf', bytes: Uint8List.fromList([37, 80, 68, 70]));
  @override
  Future<void> downloadFile(String name, Uint8List bytes) async {
    downloaded = name;
    this.bytes = bytes;
  }
}

class _Session extends AuthController {
  _Session(UserRole role)
      : super(AuthRepository(Dio(), const TokenStorage(FlutterSecureStorage())),
            demoMode: true, demoRole: role) {
    state = AsyncData(AuthSessionModel(
        id: 'actor',
        name: 'Fixture',
        email: 'fixture@example.invalid',
        role: role));
  }
}

class _Api {
  _Api() {
    api = FinanzasApi(
        Dio()..interceptors.add(InterceptorsWrapper(onRequest: _route)));
  }
  late final FinanzasApi api;
  final posts = <Map<String, dynamic>>[];
  final uploads = <FormData>[];
  final confirmations = <String, String>{};
  Map<String, dynamic>? receipt;
  bool blockDirector = true;
  bool loseConfirmation = false;
  bool dropConfirmation = false;
  bool dropTransfer = false;
  bool failRefresh = false;
  bool proofMissing = false;
  int? confirmationError;
  int previewReads = 0;
  int listReads = 0;
  Completer<void>? pending;

  bool examplePayment = false;
  bool legacyPreview = false;
  bool malformedPreview = false;
  bool configurationTimeout = false;
  bool configurationMalformed = false;
  int? configurationError;
  bool futureOnly = false;
  bool updated = false;
  Completer<void>? pendingConfiguration;
  final settings = <Map<String, dynamic>>[];

  List<Map<String, dynamic>> get lines {
    if (!examplePayment) {
      return [
        for (final advisor in [true, false]) _line(advisor)
      ];
    }
    final entries = updated
        ? [
            (33, 'Director', '68', '2380.00'),
            (34, 'Gerente', '10', '350.00'),
            (35, 'Empresa', '22', '770.00')
          ]
        : [(35, 'Empresa', '100', '3500.00')];
    return [
      for (final (id, label, percentage, amount) in entries)
        {
          'id': 'line-$id',
          'concept_id': id,
          'concepto': label,
          'receptor': null,
          'porcentaje': percentage,
          'importe': amount,
          'estado': 'Pendiente de dispersión',
          'bloqueo': null,
          if (!legacyPreview) 'bloqueo_transferencia': 'No elegible'
        },
    ];
  }

  Map<String, dynamic> _line(bool advisor) {
    final id = advisor ? 'advisor-line' : 'director-line';
    final done = confirmations.containsKey(id) || advisor && receipt != null;
    return {
      'id': id,
      'concepto': advisor ? 'Asesor' : 'Director',
      'receptor': 'Beneficiario sintético',
      'porcentaje': advisor ? '12.5' : '87.5',
      'importe': advisor ? '12.50' : '87.50',
      'estado': done ? 'Dispersada' : 'Pendiente de dispersión',
      'bloqueo': done
          ? 'Ya dispersada'
          : !advisor && blockDirector
              ? 'Pago reservado en un corte'
              : null,
      'bloqueo_transferencia': advisor && !done ? null : 'No elegible',
      'transferencia': advisor ? receipt : null,
      'confirmacion_administrativa': confirmations.containsKey(id),
      'confirmacion_solicitud_id': confirmations[id]
    };
  }

  Future<void> _route(
      RequestOptions request, RequestInterceptorHandler handler) async {
    void success(Object body) =>
        handler.resolve(Response(requestOptions: request, data: body));
    void failStatus(int code) => handler.reject(DioException.badResponse(
        statusCode: code,
        requestOptions: request,
        response: Response(requestOptions: request, statusCode: code, data: {
          'message': configurationError == 400
              ? [
                  'property pago_id should not exist',
                  'property solicitud_id should not exist'
                ]
              : 'Conflicto de prueba'
        })));
    void timeout() => handler.reject(DioException(
        requestOptions: request, type: DioExceptionType.receiveTimeout));
    switch ((request.method, request.path)) {
      case ('GET', '/finanzas/comisiones'):
        listReads++;
        if (failRefresh && listReads > 1) return failStatus(500);
        success([
          for (final line in lines)
            {
              'id': line['id'],
              'pago_id': 'payment',
              'concepto_id': line['concept_id'] ??
                  (line['concepto'] == 'Asesor' ? 27 : 33),
              'monto_base': examplePayment ? '3500' : '100',
              'monto_comision': line['importe'],
              'valor_aplicado': line['porcentaje'],
              'receptor_nombre_snapshot': line['receptor'],
              'conceptos_dispersion': {'nombre': line['concepto']},
              'estados_comisiones': {'nombre': line['estado']},
              'pagos': {
                'contratos': {'id': 'contract', 'folio': 'FOLIO'}
              }
            }
        ]);
      case ('GET', '/finanzas/pagos/payment/distribucion/confirmacion'):
        previewReads++;
        success({
          'conceptos': malformedPreview
              ? [
                  {'concepto': 'Empresa'}
                ]
              : lines,
          if (!legacyPreview) 'max_comprobante_bytes': 512,
        });
      case ('GET', '/finanzas/catalogos/conceptos-dispersion'):
        success([
          {'id': 33, 'nombre': 'Director', 'tipo_destino': 'externo'},
          {'id': 34, 'nombre': 'Gerente', 'tipo_destino': 'externo'},
          {'id': 52, 'nombre': 'Bróker', 'tipo_destino': 'externo'},
        ]);
      case ('GET', '/finanzas/contratos/contract'):
        success({
          'folio': 'FOLIO',
          'fecha_contrato': '2026-12-13',
          'servicios': {'nombre': 'APD'}
        });
      case ('GET', '/finanzas/contratos/contract/comisiones'):
        success([
          {
            'concepto_id': 33,
            'valor': '68',
            'conceptos_dispersion': {'nombre': 'Director'}
          },
          {
            'concepto_id': 34,
            'valor': '10',
            'conceptos_dispersion': {'nombre': 'Gerente'}
          },
        ]);
      case ('PUT', '/finanzas/contratos/contract/comisiones'):
        settings.add(Map<String, dynamic>.from(request.data as Map));
        if (pendingConfiguration case final wait?) await wait.future;
        if (configurationTimeout) return timeout();
        if (configurationError case final status?) return failStatus(status);
        if (configurationMalformed) return success({'unexpected': true});
        if (!settings.last.containsKey('pago_id')) {
          return success(settings.last['configuracion'] as List);
        }
        updated = !futureOnly;
        success({
          'aplicacion_pago': {
            'pago_id': 'payment',
            'estado': futureOnly ? 'solo_futuros' : 'actualizado',
            if (futureOnly) 'motivo': 'Pago reservado en un corte.',
          }
        });
      case ('POST', '/finanzas/pagos/payment/distribucion/confirmar'):
        final data = Map<String, dynamic>.from(request.data as Map);
        posts.add(data);
        if (pending case final wait?) await wait.future;
        if (confirmationError case final code?) return failStatus(code);
        if (dropConfirmation) return timeout();
        for (final id in (data['comision_ids'] as List).cast<String>()) {
          confirmations[id] = data['solicitud_id'] as String;
        }
        if (loseConfirmation) return timeout();
        success({'confirmadas': data['comision_ids']});
      case ('PUT', '/finanzas/comisiones/advisor-line/dispersar'):
        final upload = request.data as FormData;
        uploads.add(upload);
        if (dropTransfer) return timeout();
        final fields = upload.fields.toMap();
        receipt = {
          'id': 'receipt',
          'referencia': fields['referencia_transferencia'],
          'solicitud_id': fields['idempotency_key'],
          'extension': 'pdf'
        };
        success({
          'comision_id': 'advisor-line',
          'idempotency_key': fields['idempotency_key']
        });
      case ('GET', '/finanzas/dispersiones-comision/receipt/comprobante'):
        if (proofMissing) return failStatus(404);
        success([37, 80, 68, 70]);
      default:
        success(<dynamic>[]);
    }
  }
}
