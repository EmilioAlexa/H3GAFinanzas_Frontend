import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:h3ga_finanzas/app/config/env.dart';
import 'package:h3ga_finanzas/app/theme/app_theme.dart';
import 'package:h3ga_finanzas/core/storage/token_storage.dart';
import 'package:h3ga_finanzas/modules/auth/auth.dart';
import 'package:h3ga_finanzas/modules/contratos/models/contrato_model.dart';
import 'package:h3ga_finanzas/modules/pagos/controllers/pago_options_controller.dart';
import 'package:h3ga_finanzas/modules/pagos/controllers/pagos_controller.dart';
import 'package:h3ga_finanzas/modules/pagos/models/pago_programado_model.dart';
import 'package:h3ga_finanzas/modules/pagos/repositories/pagos_repository.dart';
import 'package:h3ga_finanzas/modules/pagos/views/pages/pago_programado_form_page.dart';
import 'package:h3ga_finanzas/modules/pagos/views/pages/pagos_programados_page.dart';
import 'package:intl/date_symbol_data_local.dart';

void main() {
  setUpAll(() => initializeDateFormatting('es_MX'));

  testWidgets('only Active contracts can be selected for a new obligation',
      (tester) async {
    final api = _Api();
    await _mount(tester, api);
    await _tap(
        tester,
        find.byWidgetPredicate((widget) =>
            widget is InputDecorator &&
            widget.decoration.labelText == 'Contrato *'));
    expect(find.text('FOLIO-M40 · Cliente de prueba'), findsOneWidget);
    expect(find.textContaining('FOLIO-CERRADO'), findsNothing);
    expect(api.posts, isEmpty);
    expect(tester.takeException(), isNull);
  }, skip: AppEnv.demoMode);

  testWidgets('busca por folio y apellido e ignora una numeración anterior',
      (tester) async {
    final oldNumbers = Completer<List<int>>();
    final newNumbers = Completer<List<int>>();
    final api = _Api()
      ..numberReplies['M40'] = oldNumbers.future
      ..numberReplies['M40R'] = newNumbers.future;
    await _mount(tester, api);
    final contract = find.byWidgetPredicate((widget) =>
        widget is InputDecorator &&
        widget.decoration.labelText == 'Contrato *');
    await _tap(tester, contract);
    await _enter(tester, 'Buscar', '  FOLIO-M40 ');
    expect(find.text('FOLIO-M10 · Cliente de prueba'), findsNothing);
    await _tap(tester, find.text('FOLIO-M40 · Cliente de prueba'));
    await _tap(tester, contract);
    await _enter(tester, 'Buscar', '  mEDINA   perez ');
    await _tap(tester, find.text('FOLIO-M40R · Fernando Medina Pérez'));
    newNumbers.complete([1]);
    await tester.pumpAndSettle();
    oldNumbers.complete([1, 2, 3]);
    await tester.pumpAndSettle();
    expect(
        tester.widget<TextField>(_field('Número de pago *')).controller!.text,
        '2');
    await _date(tester, 'Fecha de vencimiento *');
    await _tap(tester, find.text('Guardar programación'));
    expect(api.payload?['contrato_id'], 'M40R');
    expect(api.payload?['numero_pago'], 2);
    expect(api.posts, hasLength(1));
    expect(tester.takeException(), isNull);
  }, skip: AppEnv.demoMode);

  for (final code in ['APD', 'M10', 'M40', 'M40R']) {
    testWidgets(
        'suggests an unused number while preserving partial and historical obligations for $code',
        (tester) async {
      final api = _Api()..registered = true;
      await _mount(tester, api);
      await _pick(tester, 'Contrato *', 'FOLIO-$code · Cliente de prueba');
      final field = _field('Número de pago *');
      expect(tester.widget<TextField>(field).controller!.text, '4');
      await _tap(tester, find.text('Números registrados (3)'));
      expect(find.text('N.º 1 · Cubierto'), findsOneWidget);
      expect(find.text('N.º 2 · Pendiente'), findsOneWidget);
      expect(find.text('N.º 3 · Cancelado'), findsOneWidget);
      await _enter(tester, 'Número de pago *', '2');
      expect(find.textContaining('Este número ya está registrado'),
          findsOneWidget);
      expect(api.posts, isEmpty);
    }, skip: AppEnv.demoMode);
  }

  for (final platform in [TargetPlatform.windows, TargetPlatform.android]) {
    for (final width in [390.0, 768.0, 1024.0, 1366.0, 1920.0]) {
      testWidgets('Programar pago adapts to $width $platform', (tester) async {
        debugDefaultTargetPlatformOverride = platform;
        try {
          await _mount(tester, _Api(), width: width);
          await _pick(tester, 'Contrato *', 'FOLIO-APD · Cliente de prueba');
          expect(find.text('Datos APD'), findsOneWidget);
          final number = tester.getRect(_field('Número de pago *'));
          final amount = tester.getRect(_field('Monto esperado (opcional)'));
          if (width == 390) {
            expect(amount.top, greaterThan(number.top));
          } else {
            expect(amount.top, number.top);
            expect(amount.left, greaterThan(number.left));
          }
          final save =
              find.widgetWithText(FilledButton, 'Guardar programación');
          final cancel = find.widgetWithText(OutlinedButton, 'Cancelar');
          expect(cancel, findsOneWidget);
          expect(tester.getSize(save).width, lessThanOrEqualTo(342));
          if (width >= 768) {
            expect(tester.getCenter(cancel).dy, tester.getCenter(save).dy);
            expect(tester.getRect(cancel).right,
                lessThan(tester.getRect(save).left));
          }
          expect(find.text('Actualizar opciones'), findsNothing);
          expect(tester.takeException(), isNull);
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
      }, skip: AppEnv.demoMode);
    }
  }

  testWidgets(
      'APD penalty uses the original endpoint with reason, dates and zero beneficiary amount',
      (tester) async {
    final api = _Api();
    await _mount(tester, api);
    await _pick(tester, 'Contrato *', 'FOLIO-APD · Cliente de prueba');
    await _pick(tester, 'Tipo de cobro (opcional)', 'Penalización');
    await _pick(tester, 'Clasificación APD (opcional)', 'No topado');
    await _enter(tester, 'Número de pago *', '2');
    await _enter(tester, 'Monto esperado *', '0');
    await _enter(tester, 'Motivo de penalización *', 'Motivo de prueba');
    await _enter(tester, 'Justificación de duplicado (si corresponde)',
        'Cobro independiente');
    await _enter(tester, 'Importe recibido por el beneficiario', '0');
    await _date(tester, 'Fecha esperada *');
    await _date(tester, 'Fecha de vencimiento *');
    await _date(tester, 'Período (opcional)');
    await _tap(tester, find.text('Guardar programación'));
    expect(api.posts, isEmpty);
    expect(find.text('El monto esperado debe ser mayor que cero.'),
        findsOneWidget);
    await _enter(tester, 'Monto esperado *', '20.00');
    await _tap(tester, find.text('Guardar programación'));
    expect(find.text('Destino programaciones'), findsOneWidget);
    expect(api.posts.single, '/finanzas/pagos-programados');
    expect(api.payload, containsPair('contrato_id', 'APD'));
    expect(api.payload, containsPair('numero_pago', 2));
    expect(api.payload, containsPair('tipo_cobro_id', 3));
    expect(api.payload, containsPair('clasificacion_tope_apd', 'NO_TOPADO'));
    expect(api.payload, containsPair('monto_esperado', '20'));
    expect(api.payload, containsPair('monto_recibido_beneficiario_apd', '0'));
    expect(
        api.payload, containsPair('motivo_penalizacion', 'Motivo de prueba'));
    expect(api.payload,
        containsPair('justificacion_duplicado', 'Cobro independiente'));
    for (final key in ['fecha_esperada', 'fecha_vencimiento', 'periodo']) {
      expect(api.payload![key], matches(r'^\d{4}-\d{2}-\d{2}$'));
    }
  }, skip: AppEnv.demoMode);

  testWidgets(
      'switching from APD clears incompatible fields and leaves unknown amount omitted',
      (tester) async {
    final api = _Api();
    await _mount(tester, api, role: UserRole.asesor);
    await _pick(tester, 'Contrato *', 'FOLIO-APD · Cliente de prueba');
    await _pick(tester, 'Tipo de cobro (opcional)', 'Penalización');
    await _pick(tester, 'Clasificación APD (opcional)', 'Topado');
    await _pick(tester, 'Contrato *', 'FOLIO-M10 · Cliente de prueba');
    expect(find.text('Datos APD'), findsNothing);
    expect(find.text('Motivo de penalización *'), findsNothing);
    await _pick(tester, 'Tipo de cobro (opcional)', 'Mensualidad');
    await _date(tester, 'Fecha de vencimiento *');
    await _tap(tester, find.text('Guardar programación'));
    expect(api.posts.single, '/finanzas/pagos-programados');
    expect(api.payload, containsPair('tipo_cobro_id', 2));
    for (final k in [
      'monto_esperado',
      'motivo_penalizacion',
      'clasificacion_tope_apd',
      'monto_recibido_beneficiario_apd'
    ]) {
      expect(api.payload!.containsKey(k), false);
    }
  }, skip: AppEnv.demoMode);

  testWidgets('one request is sent while saving and actions are disabled',
      (tester) async {
    final api = _Api()..release = Completer<void>();
    await _mount(tester, api);
    await _pick(tester, 'Contrato *', 'FOLIO-M10 · Cliente de prueba');
    await _date(tester, 'Fecha de vencimiento *');
    final save = find.widgetWithText(FilledButton, 'Guardar programación');
    final cancel = find.widgetWithText(OutlinedButton, 'Cancelar');
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(api.posts, ['/finanzas/pagos-programados']);
    expect(tester.widget<FilledButton>(save).onPressed, isNull);
    expect(tester.widget<OutlinedButton>(cancel).onPressed, isNull);
    await tester.tapAt(tester.getCenter(save));
    await tester.pumpAndSettle();
    expect(api.posts, hasLength(1));
    api.release!.complete();
    await tester.pumpAndSettle();
    expect(find.text('Destino programaciones'), findsOneWidget);
  }, skip: AppEnv.demoMode);

  testWidgets('Cancel returns to the list without creating an obligation',
      (tester) async {
    final api = _Api();
    await _mount(tester, api, width: 390);
    await _tap(tester, find.widgetWithText(OutlinedButton, 'Cancelar'));
    expect(find.text('Destino programaciones'), findsOneWidget);
    expect(api.posts, isEmpty);
  }, skip: AppEnv.demoMode);

  test('upcoming uses due date, Cancun and verified operational state', () {
    final now = DateTime.utc(2026, 12, 11, 3);
    PagoProgramadoModel row(String? state, String? due) =>
        PagoProgramadoModel.fromJson({
          'id': 'p',
          'contrato_id': 'c',
          'numero_pago': 1,
          'fecha_vencimiento': due,
          'fecha_esperada': '2026-12-11',
          'estado_operativo': state == null ? null : {'nombre': state},
          'estados_pago_programado': {'nombre': 'Pendiente'},
        });
    for (final date in ['2026-12-10', '2027-01-09']) {
      expect(venceEnProximos30Dias(row('Pendiente', date), now), true);
    }
    for (final date in [null, '2026-12-09', '2027-01-10']) {
      expect(venceEnProximos30Dias(row('Pendiente', date), now), false);
    }
    for (final state in [null, 'Cubierto', 'Cancelado', 'Vencido']) {
      expect(venceEnProximos30Dias(row(state, '2026-12-11'), now), false);
    }
  }, skip: AppEnv.demoMode);
}

Finder _field(String label) => find.byWidgetPredicate(
    (w) => w is TextField && w.decoration?.labelText == label);
Future<void> _enter(WidgetTester tester, String label, String value) async {
  final field = _field(label);
  await tester.ensureVisible(field);
  await tester.enterText(field, value);
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> _pick(WidgetTester tester, String label, String value) async {
  await _tap(
      tester,
      find.byWidgetPredicate(
          (w) => w is InputDecorator && w.decoration.labelText == label));
  await _tap(tester, find.text(value).last);
}

Future<void> _date(WidgetTester tester, String label) async {
  await _tap(tester, _field(label));
  await _tap(tester, find.text('OK'));
}

class _Api {
  _Api() {
    dio.interceptors
        .add(InterceptorsWrapper(onRequest: (request, handler) async {
      if (request.method == 'POST') {
        posts.add(request.path);
        payload = Map<String, dynamic>.from(request.data as Map);
        await release?.future;
        handler.resolve(Response(
            requestOptions: request,
            statusCode: 201,
            data: {'id': 'new', ...payload!}));
        return;
      }
      final requested = request.queryParameters['contrato_id'];
      final numbers = numberReplies[requested];
      if (numbers != null) {
        handler.resolve(Response(requestOptions: request, data: {
          'data': [
            for (final number in await numbers)
              {
                'id': '$requested-$number',
                'contrato_id': requested,
                'numero_pago': number,
                'estado_operativo': {'nombre': 'Pendiente'},
              },
          ],
          'pagination': {'totalPages': 1},
        }));
        return;
      }
      if (registered && requested != null) {
        handler.resolve(Response(requestOptions: request, data: {
          'data': [
            for (final (index, state)
                in ['Cubierto', 'Pendiente', 'Cancelado'].indexed)
              {
                'id': 'obligation-$index',
                'contrato_id': request.queryParameters['contrato_id'],
                'numero_pago': index + 1,
                'estado_operativo': {'nombre': state},
                'saldo_pendiente_confirmado': index == 1 ? '500' : null,
                'pagos': index == 1
                    ? <Object>[
                        {'id': 'abono'}
                      ]
                    : <Object>[],
              }
          ],
          'pagination': {'totalPages': 1},
        }));
        return;
      }
      handler.resolve(Response(requestOptions: request, data: {
        'data': <Object>[],
        'pagination': {'page': 1, 'total': 0, 'totalPages': 0},
      }));
    }));
  }
  final dio = Dio();
  final posts = <String>[];
  final numberReplies = <String, Future<List<int>>>{};
  bool registered = false;
  Completer<void>? release;
  Map<String, dynamic>? payload;
}

Future<void> _mount(WidgetTester tester, _Api api,
    {double width = 1366, UserRole role = UserRole.administrador}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, 940);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  final router = GoRouter(initialLocation: '/pagos-programados/nuevo', routes: [
    GoRoute(
        path: '/pagos-programados/nuevo',
        builder: (_, __) => const Scaffold(body: PagoProgramadoFormPage())),
    GoRoute(
        path: '/pagos-programados',
        builder: (_, __) =>
            const Scaffold(body: Text('Destino programaciones'))),
  ]);
  addTearDown(router.dispose);
  await tester.pumpWidget(ProviderScope(overrides: [
    authControllerProvider.overrideWith((ref) => _Auth(role)),
    pagosRepositoryProvider.overrideWithValue(PagosRepository(dio: api.dio)),
    pagoOptionsProvider.overrideWith((ref, role) async => (
          contracts: [
            for (final code in ['APD', 'M10', 'M40', 'M40R', 'CERRADO'])
              ContratoModel.fromJson({
                'id': code,
                'cliente_id': 'c',
                'asesor_id': 'u',
                'servicio_id': 1,
                'folio': 'FOLIO-$code',
                'fecha_contrato': '2026-01-01',
                'creado_en': '2026-01-01',
                'estado_contrato_id': 1,
                'estados_contratos': {
                  'nombre': code == 'CERRADO' ? 'Finalizado' : 'Activo'
                },
                'clientes': {
                  'nombre': api.numberReplies.isNotEmpty && code == 'M40R'
                      ? 'Fernando Medina Pérez'
                      : 'Cliente de prueba',
                },
                'servicios': {'nombre': 'Servicio $code', 'codigo_folio': code},
              })
          ],
          methods: <PagoOption>[],
          chargeTypes: [
            (id: 2, name: 'Mensualidad'),
            (id: 3, name: 'Penalización')
          ],
          receivers: <PaymentReceiver>[],
          receiverMessage: null,
          methodError: null,
          chargeError: null,
        )),
  ], child: MaterialApp.router(theme: AppTheme.light, routerConfig: router)));
  await tester.pumpAndSettle();
}

class _Auth extends AuthController {
  _Auth(UserRole role)
      : super(AuthRepository(Dio(), const TokenStorage(FlutterSecureStorage())),
            demoMode: true, demoRole: role) {
    state = AsyncData(AuthSessionModel(
        id: 'u', name: 'Sesión Test', email: 'test@example.test', role: role));
  }
}
