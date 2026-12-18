import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:h3ga_finanzas/app/theme/app_theme.dart';
import 'package:h3ga_finanzas/core/storage/token_storage.dart';
import 'package:h3ga_finanzas/modules/auth/auth.dart';
import 'package:h3ga_finanzas/modules/contratos/contratos.dart';
import 'package:intl/date_symbol_data_local.dart';

Future<void> main() async {
  await initializeDateFormatting('es_MX');
  for (final modal in [false, true]) {
    testWidgets(
        'demo observations remain editable without state controls modal=$modal',
        (tester) async {
      final api = _Api();
      await _mount(tester, api, modal: modal, demo: true);
      expect(find.byKey(const Key('contract-edit-state')), findsNothing);
      await tester.enterText(_notes(), 'Notas demo');
      await _save(tester, modal);
      expect(find.text('Notas demo'), findsWidgets);
      expect(api.stateRequests, isEmpty);
      expect(api.notesRequests, isEmpty);
      expect(tester.takeException(), isNull);
    }, tags: 'demo-mode');
  }
  testWidgets(
      'changing state with empty original notes does not patch observations',
      (tester) async {
    final api = _Api()..notes = '';
    await _mount(tester, api, modal: true);
    await _selectState(tester, 'Finalizado');
    await _save(tester, true);
    await tester.tap(find.text('Confirmar cambio'));
    await tester.pumpAndSettle();
    expect(api.state, 'Finalizado');
    expect(api.notesRequests, isEmpty);
    expect(tester.takeException(), isNull);
  }, tags: 'api-mode');
  for (final modal in [false, true]) {
    for (final role in UserRole.values) {
      testWidgets(
          'editing observations modal=$modal role=$role preserves the original PATCH',
          (tester) async {
        final api = _Api();
        await _mount(tester, api, modal: modal, role: role);
        expect(find.text('Estado actual: Activo'), findsOneWidget);
        expect(find.byKey(const Key('contract-edit-state')),
            role == UserRole.asesor ? findsNothing : findsOneWidget);
        await tester.enterText(_notes(), 'Notas corregidas');
        await _save(tester, modal);
        expect(api.notesRequests.single.data,
            {'observaciones': 'Notas corregidas'});
        expect(api.stateRequests, isEmpty);
        if (role == UserRole.asesor) expect(api.availabilityReads, 0);
        expect(tester.takeException(), isNull);
      }, tags: 'api-mode');
    }
    for (final role in [
      UserRole.administrador,
      UserRole.administradorFinanciero
    ]) {
      for (final target in ['Finalizado', 'Cancelado']) {
        testWidgets(
            'modal=$modal $role changes to $target only after confirmation',
            (tester) async {
          final api = _Api();
          await _mount(tester, api, modal: modal, role: role);
          await _selectState(tester, target);
          if (target == 'Cancelado') {
            await _save(tester, modal);
            expect(
                find.text('Indica el motivo de cancelación.'), findsOneWidget);
            expect(api.stateRequests, isEmpty);
            await tester.enterText(_reason(), 'Decisión administrativa');
          }
          await _save(tester, modal);
          expect(find.text('Confirmar cambio de estado'), findsOneWidget);
          expect(api.stateRequests, isEmpty);
          await tester.tap(find.text('Volver'));
          await tester.pumpAndSettle();
          expect(api.stateRequests, isEmpty);
          await _save(tester, modal);
          await tester.tap(find.text('Confirmar cambio'));
          await tester.pumpAndSettle();
          final payload = api.stateRequests.single.data as Map;
          expect(payload['estado'], target);
          expect(payload.containsKey('estado_contrato_id'), false);
          expect(
              payload['solicitud_id'],
              matches(RegExp(
                  r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$')));
          expect(payload['motivo'],
              target == 'Cancelado' ? 'Decisión administrativa' : null);
          expect(api.notesRequests, isEmpty);
          expect(api.state, target);
          expect(api.events, 1);
          expect(find.text(target), findsWidgets);
          expect(tester.takeException(), isNull);
        }, tags: 'api-mode');
      }
    }
    testWidgets('modal=$modal absent audit disables state only',
        (tester) async {
      final api = _Api()..available = false;
      await _mount(tester, api, modal: modal);
      final field = tester.widget<DropdownButtonFormField<String>>(
          find.byKey(const Key('contract-edit-state')));
      expect(field.onChanged, isNull);
      await tester.enterText(_notes(), 'Notas sin migración');
      await _save(tester, modal);
      expect(api.notesRequests, hasLength(1));
      expect(api.stateRequests, isEmpty);
      expect(tester.takeException(), isNull);
    }, tags: 'api-mode');
    for (final state in [
      'Finalizado',
      'Cancelado',
      'Borrador',
      'Pendiente de aprobación'
    ]) {
      testWidgets('modal=$modal preserves $state without transition controls',
          (tester) async {
        final api = _Api()..state = state;
        await _mount(tester, api, modal: modal);
        expect(find.text('Estado actual: $state'), findsOneWidget);
        expect(find.byKey(const Key('contract-edit-state')), findsNothing);
        await tester.enterText(_notes(), 'Nota histórica');
        await _save(tester, modal);
        expect(api.state, state);
        expect(api.stateRequests, isEmpty);
        expect(api.availabilityReads, 0);
        expect(tester.takeException(), isNull);
      }, tags: 'api-mode');
    }
    testWidgets(
        'modal=$modal shows dependency rejection without changing observations or state',
        (tester) async {
      final api = _Api()..blockState = true;
      await _mount(tester, api, modal: modal);
      await tester.enterText(_notes(), 'Nota no guardada');
      await _selectState(tester, 'Finalizado');
      await _save(tester, modal);
      await tester.tap(find.text('Confirmar cambio'));
      await tester.pumpAndSettle();
      expect(find.text('Hay obligaciones pendientes.'), findsOneWidget);
      expect(api.state, 'Activo');
      expect(api.notesRequests, isEmpty);
      expect(api.events, 0);
      expect(tester.takeException(), isNull);
    }, tags: 'api-mode');
  }
  testWidgets('lost state response retries with the same request identity',
      (tester) async {
    final api = _Api()..loseResponse = true;
    await _mount(tester, api, modal: true);
    await _selectState(tester, 'Cancelado');
    await tester.enterText(_reason(), 'Motivo');
    await _save(tester, true);
    await tester.tap(find.text('Confirmar cambio'));
    await tester.pumpAndSettle();
    expect(api.events, 1);
    await _save(tester, true);
    await tester.tap(find.text('Confirmar cambio'));
    await tester.pumpAndSettle();
    expect(api.stateRequests, hasLength(2));
    expect((api.stateRequests[0].data as Map)['solicitud_id'],
        (api.stateRequests[1].data as Map)['solicitud_id']);
    expect(api.events, 1);
    expect(tester.takeException(), isNull);
  }, tags: 'api-mode');
  testWidgets(
      'notes failure after a state change is explicit and retry updates notes only',
      (tester) async {
    final api = _Api()..failNotes = true;
    await _mount(tester, api, modal: true);
    await tester.enterText(_notes(), 'Nueva nota');
    await _selectState(tester, 'Finalizado');
    await _save(tester, true);
    await tester.tap(find.text('Confirmar cambio'));
    await tester.pumpAndSettle();
    expect(
        find.textContaining(
            'El estado cambió a Finalizado, pero no se guardaron las observaciones.'),
        findsOneWidget);
    expect(api.state, 'Finalizado');
    expect(find.byKey(const Key('contract-edit-state')), findsNothing);
    await _save(tester, true);
    expect(api.notes, 'Nueva nota');
    expect(api.stateRequests, hasLength(1));
    expect(api.notesRequests, hasLength(2));
    expect(tester.takeException(), isNull);
  }, tags: 'api-mode');
  for (final modal in [false, true]) {
    for (final role in [
      UserRole.administrador,
      UserRole.administradorFinanciero
    ]) {
      testWidgets(
          'corrects monthly with only changed fields modal=$modal role=$role',
          (tester) async {
        final api = _Api()..corrections = true;
        await _mount(tester, api, modal: modal, role: role);
        expect(
            tester
                .widget<TextFormField>(
                    find.byKey(const Key('correction-monto_mensual')))
                .controller!
                .text,
            '100.00');
        await tester.enterText(
            find.byKey(const Key('correction-monto_mensual')), '250.50');
        await tester.pumpAndSettle();
        await _save(tester, modal);
        expect(find.text('Indica el motivo de corrección.'), findsOneWidget);
        expect(api.correctionRequests, isEmpty);
        await tester.enterText(
            find.byKey(const Key('correction-reason')), 'Error de captura');
        await _save(tester, modal);
        final payload = api.correctionRequests.single.data as Map;
        expect(payload.keys.toSet(),
            {'solicitud_id', 'version', 'motivo', 'monto_mensual'});
        expect(payload['monto_mensual'], '250.50');
        expect(payload['version'], 'a' * 64);
        expect(api.notesRequests, isEmpty);
        expect(api.stateRequests, isEmpty);
        expect(api.values['monto_mensual'], '250.50');
        expect(tester.takeException(), isNull);
      }, tags: 'api-mode');
    }
    testWidgets(
        'blocked initial conditions keep real values and notes editable modal=$modal',
        (tester) async {
      final api = _Api()
        ..corrections = true
        ..correctionAvailable = false;
      await _mount(tester, api, modal: modal);
      final field = tester.widget<TextFormField>(
          find.byKey(const Key('correction-monto_mensual')));
      expect(field.enabled, false);
      expect(field.controller!.text, '100.00');
      expect(find.text('Hay dependencias que impiden corregir condiciones.'),
          findsOneWidget);
      await tester.enterText(_notes(), 'Nota permitida');
      await _save(tester, modal);
      expect(api.notesRequests, hasLength(1));
      expect(api.correctionRequests, isEmpty);
      expect(tester.takeException(), isNull);
    }, tags: 'api-mode');
    testWidgets('rejected correction restores persisted amount modal=$modal',
        (tester) async {
      final api = _Api()
        ..corrections = true
        ..rejectCorrection = true;
      await _mount(tester, api, modal: modal);
      await tester.enterText(
          find.byKey(const Key('correction-monto_mensual')), '250.50');
      await tester.pumpAndSettle();
      await tester.enterText(
          find.byKey(const Key('correction-reason')), 'Corrección');
      await _save(tester, modal);
      expect(find.text('El contrato tiene una programación.'), findsOneWidget);
      expect(
          tester
              .widget<TextFormField>(
                  find.byKey(const Key('correction-monto_mensual')))
              .controller!
              .text,
          '100.00');
      expect(api.values['monto_mensual'], '100.00');
      expect(api.notesRequests, isEmpty);
      expect(tester.takeException(), isNull);
    }, tags: 'api-mode');
  }
  for (final code in ['APD', 'M10', 'M40', 'M40R']) {
    testWidgets('initial fields belong to actual modality $code',
        (tester) async {
      final api = _Api()
        ..corrections = true
        ..code = code;
      await _mount(tester, api);
      final term = ['M10', 'M40'].contains(code);
      expect(find.byKey(const Key('correction-monto_mensual')),
          term ? findsOneWidget : findsNothing);
      expect(find.byKey(const Key('correction-period')),
          term ? findsOneWidget : findsNothing);
      expect(find.byKey(const Key('correction-salario_diario')),
          ['M40', 'M40R'].contains(code) ? findsOneWidget : findsNothing);
      expect(find.byKey(const Key('correction-sale')),
          code == 'APD' ? findsOneWidget : findsNothing);
      expect(tester.takeException(), isNull);
    }, tags: 'api-mode');
  }
  testWidgets('advisor keeps notes without requesting financial availability',
      (tester) async {
    final api = _Api()..corrections = true;
    await _mount(tester, api, role: UserRole.asesor);
    expect(api.correctionReads, 0);
    expect(find.byKey(const Key('correction-monto_mensual')), findsNothing);
    await tester.enterText(_notes(), 'Observaciones del asesor');
    await _save(tester, false);
    expect(api.notesRequests, hasLength(1));
    expect(api.correctionRequests, isEmpty);
  }, tags: 'api-mode');
  testWidgets('authorized correction submits custom months', (tester) async {
    final api = _Api()..corrections = true;
    await _mount(tester, api);
    final months = find.byKey(const Key('correction-period'));
    await tester.ensureVisible(months);
    await tester.enterText(months, '16');
    await tester.pumpAndSettle();
    final reason = find.byKey(const Key('correction-reason'));
    await tester.ensureVisible(reason);
    await tester.enterText(reason, 'Corregir plazo');
    await _save(tester, false);
    final payload = api.correctionRequests.single.data as Map;
    expect(payload['periodo_contrato'], '16 meses');
    expect(payload['fecha_termino_estimada'], isNotNull);
    expect(tester.takeException(), isNull);
  }, tags: 'api-mode');
  testWidgets('indefinite period derives dates without sending null',
      (tester) async {
    final api = _Api()..corrections = true;
    await _mount(tester, api);
    final indefinite = find.widgetWithText(CheckboxListTile, 'Indefinido');
    await tester.ensureVisible(indefinite);
    await tester.tap(indefinite);
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byKey(const Key('correction-reason')), 'Periodo equivocado');
    await _save(tester, false);
    final payload = api.correctionRequests.single.data as Map;
    expect(payload['periodo_contrato'], 'Indefinido');
    expect(payload['plazo_indefinido'], true);
    expect(payload.containsKey('fecha_termino_estimada'), false);
    expect(payload.values, isNot(contains(null)));
    expect(tester.takeException(), isNull);
  }, tags: 'api-mode');
  for (final platform in [TargetPlatform.windows, TargetPlatform.android]) {
    for (final width in [390.0, 768.0, 1024.0, 1366.0, 1920.0]) {
      for (final modal in [false, true]) {
        testWidgets(
            'correction fields $platform $width modal=$modal stay inside editor',
            (tester) async {
          debugDefaultTargetPlatformOverride = platform;
          try {
            await _mount(tester, _Api()..corrections = true,
                width: width, modal: modal);
            await tester.ensureVisible(
                find.byKey(const Key('correction-monto_mensual')));
            await tester.enterText(
                find.byKey(const Key('correction-monto_mensual')),
                '9999999999.99');
            await tester.pumpAndSettle();
            await tester
                .ensureVisible(find.byKey(const Key('correction-reason')));
            await tester.enterText(
                find.byKey(const Key('correction-reason')), 'Corrección');
            expect(tester.takeException(), isNull);
          } finally {
            debugDefaultTargetPlatformOverride = null;
          }
        }, tags: 'api-mode');
      }
    }
  }
  for (final platform in [TargetPlatform.windows, TargetPlatform.android]) {
    for (final width in [390.0, 768.0, 1024.0, 1366.0, 1920.0]) {
      for (final modal in [false, true]) {
        testWidgets('edit $width $platform modal=$modal has no overflow',
            (tester) async {
          debugDefaultTargetPlatformOverride = platform;
          try {
            await _mount(tester, _Api(), modal: modal, width: width);
            await _selectState(tester, 'Cancelado');
            await tester.enterText(_reason(), 'Motivo');
            await _save(tester, modal);
            expect(find.text('Confirmar cambio de estado'), findsOneWidget);
            expect(tester.takeException(), isNull);
          } finally {
            debugDefaultTargetPlatformOverride = null;
          }
        }, tags: 'api-mode');
      }
    }
  }
}

Finder _notes() => find.byWidgetPredicate(
    (w) => w is TextField && w.decoration?.labelText == 'Observaciones');
Finder _reason() => find.byWidgetPredicate((w) =>
    w is TextField && w.decoration?.labelText == 'Motivo de cancelación');
Future<void> _selectState(WidgetTester tester, String state) async {
  final field = find.byKey(const Key('contract-edit-state'));
  await tester.ensureVisible(field);
  await tester.tap(field);
  await tester.pumpAndSettle();
  await tester.tap(find.text(state).last);
  await tester.pumpAndSettle();
}

Future<void> _save(WidgetTester tester, bool modal) async {
  final button =
      find.widgetWithText(FilledButton, modal ? 'Guardar' : 'Guardar cambios');
  await tester.ensureVisible(button);
  await tester.tap(button);
  await tester.pumpAndSettle();
}

Future<void> _mount(WidgetTester tester, _Api api,
    {bool modal = false,
    bool demo = false,
    UserRole role = UserRole.administrador,
    double width = 1366}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, 1000);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  // Existing detail ListTiles have an unrelated decoration diagnostic. Keep overflow checks.
  final id = demo ? ContratosDemoFixtures.contracts.first.id : 'c';
  final router = GoRouter(
      initialLocation: modal ? '/contratos/$id' : '/contratos/$id/editar',
      routes: [
        GoRoute(
            path: '/contratos',
            builder: (_, __) => const Scaffold(body: ContratosPage())),
        GoRoute(
            path: '/contratos/:id/editar',
            builder: (_, __) =>
                Scaffold(body: ContratoFormPage(contratoId: id))),
        GoRoute(
            path: '/contratos/:id',
            builder: (_, __) =>
                Scaffold(body: ContratoDetallePage(contratoId: id))),
      ]);
  addTearDown(router.dispose);
  await tester.pumpWidget(ProviderScope(overrides: [
    authControllerProvider.overrideWith((ref) => _Auth(role)),
    contratosRepositoryProvider
        .overrideWithValue(ContratosRepository(demoMode: demo, dio: api.dio)),
  ], child: MaterialApp.router(theme: AppTheme.light, routerConfig: router)));
  await tester.pumpAndSettle();
  if (modal) {
    await tester.tap(find.widgetWithText(OutlinedButton, 'Editar'));
    await tester.pumpAndSettle();
  }
}

class _Api {
  _Api() {
    dio.interceptors.add(InterceptorsWrapper(onRequest: (r, h) {
      if (corrections && r.path.endsWith('/condiciones/opciones')) {
        correctionReads++;
        h.resolve(Response(requestOptions: r, data: correctionOptions()));
        return;
      }
      if (corrections &&
          r.method == 'PATCH' &&
          r.path.endsWith('/condiciones')) {
        correctionRequests.add(r);
        if (rejectCorrection) {
          h.reject(DioException(
              requestOptions: r,
              response: Response(
                  requestOptions: r,
                  statusCode: 409,
                  data: {'message': 'El contrato tiene una programación.'})));
          return;
        }
        for (final entry in (r.data as Map).entries) {
          if (values.containsKey(entry.key)) {
            values[entry.key as String] = entry.value;
          }
        }
        h.resolve(Response(
            requestOptions: r,
            data: {...contract(), 'correccion': correctionOptions()}));
        return;
      }
      if (r.path.endsWith('/estado/opciones')) {
        availabilityReads++;
        h.resolve(Response(requestOptions: r, data: {'disponible': available}));
        return;
      }
      if (r.method == 'PATCH' && r.path.endsWith('/estado')) {
        stateRequests.add(r);
        if (blockState) {
          h.reject(DioException(
              requestOptions: r,
              response: Response(
                  requestOptions: r,
                  statusCode: 409,
                  data: {'message': 'Hay obligaciones pendientes.'})));
          return;
        }
        final payload = r.data as Map;
        final key = payload['solicitud_id'] as String;
        if (keys.add(key)) {
          state = payload['estado'] as String;
          events++;
        }
        if (loseResponse) {
          loseResponse = false;
          h.reject(DioException(requestOptions: r));
          return;
        }
        h.resolve(Response(requestOptions: r, data: contract()));
        return;
      }
      if (r.method == 'PATCH') {
        notesRequests.add(r);
        if (failNotes) {
          failNotes = false;
          h.reject(DioException(
              requestOptions: r,
              response: Response(
                  requestOptions: r,
                  statusCode: 409,
                  data: {'message': 'No se guardaron las notas.'})));
          return;
        }
        notes = (r.data as Map)['observaciones'] as String?;
        h.resolve(Response(requestOptions: r, data: contract()));
        return;
      }
      if (r.path == '/finanzas/contratos') {
        h.resolve(Response(requestOptions: r, data: {
          'data': [contract()],
          'pagination': {'page': 1, 'totalPages': 1}
        }));
        return;
      }
      h.resolve(Response(requestOptions: r, data: contract()));
    }));
  }
  bool corrections = false,
      correctionAvailable = true,
      rejectCorrection = false;
  String code = 'M40';
  int correctionReads = 0;
  final correctionRequests = <RequestOptions>[];
  final values = <String, dynamic>{
    'fecha_contrato': '2027-01-15',
    'fecha_termino_estimada': '2028-01-14',
    'plazo_indefinido': false,
    'periodo_contrato': '12 meses',
    'monto_mensual': '100.00',
    'salario_diario': '200.00',
    'tipo_venta_id': 50
  };
  Map<String, dynamic> correctionOptions() => {
        'modalidad': code,
        'version': 'a' * 64,
        'valores': {...values},
        'disponible': correctionAvailable,
        'campos_editables': correctionAvailable
            ? [
                'fecha_contrato',
                'monto_mensual',
                'salario_diario',
                'periodo_contrato',
                'plazo_indefinido',
                'fecha_termino_estimada',
                'tipo_venta_id'
              ]
            : <String>[],
        'motivo_bloqueo': correctionAvailable
            ? null
            : 'Hay dependencias que impiden corregir condiciones.',
        'tipos_venta': [
          {'id': 50, 'nombre': 'Marketing'},
          {'id': 80, 'nombre': 'Cambaceo'}
        ]
      };
  final dio = Dio();
  final stateRequests = <RequestOptions>[], notesRequests = <RequestOptions>[];
  final keys = <String>{};
  String state = 'Activo';
  String? notes = 'Notas originales';
  int events = 0, availabilityReads = 0;
  bool available = true,
      blockState = false,
      loseResponse = false,
      failNotes = false;
  Map<String, dynamic> contract() => {
        'id': 'c',
        'cliente_id': 'client',
        'servicio_id': 72,
        'asesor_id': 'advisor',
        'folio': 'CONTRATO-PRUEBA',
        'fecha_contrato': '2026-01-01',
        'creado_en': '2026-01-01T12:00:00Z',
        'estado_contrato_id': state == 'Activo' ? 701 : 702,
        'estados_contratos': {'nombre': state},
        'observaciones': notes,
        'clientes': {'nombre': 'Cliente prueba'},
        'usuarios': {'nombre': 'Asesor prueba'},
        'servicios': {'codigo_folio': code, 'nombre': code},
        'capacidades': {'documentos': false},
      };
}

class _Auth extends AuthController {
  _Auth(UserRole role)
      : super(AuthRepository(Dio(), const TokenStorage(FlutterSecureStorage())),
            demoMode: true, demoRole: role) {
    state = AsyncData(AuthSessionModel(
        id: role == UserRole.asesor ? 'advisor' : 'admin',
        name: 'Usuario prueba',
        email: 'test@example.test',
        role: role));
  }
}
