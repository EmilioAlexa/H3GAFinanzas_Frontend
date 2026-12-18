import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:h3ga_finanzas/app/theme/app_theme.dart';
import 'package:h3ga_finanzas/core/network/api_client.dart';
import 'package:h3ga_finanzas/core/storage/token_storage.dart';
import 'package:h3ga_finanzas/core/widgets/app_searchable_select.dart';
import 'package:h3ga_finanzas/modules/auth/auth.dart';
import 'package:h3ga_finanzas/modules/contratos/contratos.dart';
import 'package:intl/date_symbol_data_local.dart';

Future<void> main() async {
  await initializeDateFormatting('es_MX');
  for (final (code, role) in [
    for (final role in UserRole.values) ('M10', role),
    ('M40', UserRole.administrador),
    ('APD', UserRole.administrador),
    ('M40R', UserRole.administrador),
  ]) {
    testWidgets(
        '$role creates $code without a fixed price or a client-selected state',
        (tester) async {
      final api = _Api();
      await _mountForm(tester, api, code, role);
      await _select(tester, 'Cliente', 'Cliente prueba');
      if (role != UserRole.asesor) {
        await _select(tester, 'Asesor', 'Asesor prueba');
      }
      await _select(tester, 'Tipo de servicio', code);
      expect(find.text('Estado contractual'), findsNothing);
      await _pickDate(tester, 'Fecha de inicio', DateTime(2027, 1, 15));
      final termApplies = code == 'M10' || code == 'M40';
      expect(
          find.text('14/01/2028'), termApplies ? findsWidgets : findsNothing);
      expect(find.text('Monto total pactado (MXN)'), findsNothing);
      expect(find.text('Actualizar catálogos'), findsNothing);
      expect(find.textContaining('No se generan obligaciones automaticamente.'),
          findsNothing);
      expect(api.catalogRequests, 1);
      expect(api.clientRequests, 1);
      final save = find.widgetWithText(FilledButton, 'Crear contrato');
      await tester.ensureVisible(save);
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(api.payload!.containsKey('monto_total_pactado'), false);
      expect(api.payload?['fecha_termino_estimada'],
          termApplies ? '2028-01-14' : null);
      expect(api.payload?['plazo_indefinido'], termApplies ? false : null);
      expect(api.payload!.containsKey('estado_contrato_id'), false);
      expect(api.payload!.containsKey('folio'), false);
      expect(api.payload!.containsKey('asesor_id'), role != UserRole.asesor);
      expect(api.payload!.containsKey('fecha_fin'), false);
      expect(find.text('Destino del contrato'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }, tags: 'api-mode');
  }

  testWidgets('shows the active contract conflict and preserves the form',
      (tester) async {
    final api = _Api()..activeConflict = true;
    await _mountForm(tester, api, 'M10', UserRole.asesor);
    await _select(tester, 'Cliente', 'Cliente prueba');
    await _select(tester, 'Tipo de servicio', 'M10');
    await _pickDate(tester, 'Fecha de inicio', DateTime(2027, 1, 15));
    final save = find.widgetWithText(FilledButton, 'Crear contrato');
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(find.text(_Api.activeMessage), findsOneWidget);
    expect(find.text('Destino del contrato'), findsNothing);
  }, tags: 'api-mode');

  testWidgets('busca la segunda página, omite pausados y envía su UUID',
      (tester) async {
    final api = _Api()..pagedClients = true;
    await _mountForm(tester, api, 'M10', UserRole.asesor);
    await _select(tester, 'Tipo de servicio', 'M10');
    final client = find.byType(AppSearchableSelect);
    await tester.ensureVisible(client);
    await tester.tap(client);
    await tester.pumpAndSettle();
    final search = _textField('Buscar');
    await tester.enterText(search, 'pausado');
    await tester.pumpAndSettle();
    expect(find.text('No se encontraron resultados'), findsOneWidget);
    await tester.enterText(search, '  MORALES   PEREZ ');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lucía Morales Pérez'));
    await tester.pumpAndSettle();
    await _pickDate(tester, 'Fecha de inicio', DateTime(2027, 1, 15));
    final save = find.widgetWithText(FilledButton, 'Crear contrato');
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(api.payload?['cliente_id'], 'client-page-2');
    expect(api.clientRequests, 2);
    expect(tester.takeException(), isNull);
  }, tags: 'api-mode');

  for (final (before, after) in [
    ('M40', 'APD'),
    ('M10', 'APD'),
    ('APD', 'M40'),
    ('M40', 'M40R'),
    ('M10', 'M40'),
    ('M40', 'M10'),
    ('M40R', 'M10'),
    ('APD', 'M40R'),
  ]) {
    testWidgets(
        '$before to $after clears incompatible unsaved conditions and submits only the selected modality',
        (tester) async {
      final api = _Api()..allServices = true;
      await _mountForm(tester, api, before, UserRole.administradorFinanciero);
      await _select(tester, 'Cliente', 'Cliente prueba');
      await _select(tester, 'Asesor', 'Asesor prueba');
      await _select(tester, 'Tipo de servicio', before);
      if (['M40', 'M40R'].contains(before)) {
        await tester.enterText(
            _textField('Salario diario de cotización'), 'invalid');
      }
      if (['M10', 'M40'].contains(before)) {
        await tester.enterText(_textField('Monto mensual'), 'invalid');
        await tester.enterText(_textField('Duración (meses)'), '6');
      }
      if (before == 'APD') await _select(tester, 'Tipo de venta', 'Marketing');
      await _select(tester, 'Tipo de servicio', after);
      final term = ['M10', 'M40'].contains(after);
      final salary = ['M40', 'M40R'].contains(after);
      expect(_textField('Salario diario de cotización'),
          salary ? findsOneWidget : findsNothing);
      expect(_textField('Monto mensual'), term ? findsOneWidget : findsNothing);
      if (salary) {
        expect(
            tester
                .widget<TextField>(_textField('Salario diario de cotización'))
                .controller!
                .text,
            isEmpty);
        await tester.enterText(
            _textField('Salario diario de cotización'), '300.00');
      }
      if (term) {
        expect(
            tester
                .widget<TextField>(_textField('Monto mensual'))
                .controller!
                .text,
            isEmpty);
        await tester.enterText(_textField('Monto mensual'), '1250.25');
      }
      await _pickDate(tester, 'Fecha de inicio', DateTime(2027, 1, 15));
      final save = find.widgetWithText(FilledButton, 'Crear contrato');
      await tester.ensureVisible(save);
      await tester.tap(save);
      await tester.pumpAndSettle();
      final payload = api.payload!;
      expect(payload['cliente_id'], 'client');
      expect(payload['asesor_id'], 'advisor');
      expect(payload.containsKey('estado_contrato_id'), false);
      expect(payload.containsKey('folio'), false);
      expect(payload['salario_diario'], salary ? '300.00' : null);
      expect(payload['monto_mensual'], term ? '1250.25' : null);
      expect(payload['periodo_contrato'], term ? '12 meses' : null);
      expect(payload['fecha_termino_estimada'], term ? '2028-01-14' : null);
      expect(payload.containsKey('tipo_venta_id'), false);
      expect(api.catalogRequests, 1);
      expect(api.clientRequests, 1);
      expect(find.text('Destino del contrato'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }, tags: 'api-mode');
  }

  for (final platform in [TargetPlatform.windows, TargetPlatform.android]) {
    for (final width in [390.0, 768.0, 1024.0, 1366.0, 1920.0]) {
      testWidgets(
          'create switches all modalities at $width on $platform without overflow',
          (tester) async {
        debugDefaultTargetPlatformOverride = platform;
        try {
          final api = _Api()..allServices = true;
          await _mountForm(tester, api, 'APD', UserRole.administrador,
              width: width);
          for (final code in ['APD', 'M10', 'M40', 'M40R']) {
            await _select(tester, 'Tipo de servicio', code);
            expect(find.text('Estado contractual'), findsNothing);
            expect(_textField('Salario diario de cotización'),
                ['M40', 'M40R'].contains(code) ? findsOneWidget : findsNothing);
            expect(_textField('Monto mensual'),
                ['M10', 'M40'].contains(code) ? findsOneWidget : findsNothing);
            await tester.ensureVisible(
                find.widgetWithText(FilledButton, 'Crear contrato'));
            expect(tester.takeException(), isNull);
          }
          expect(api.payload, isNull);
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
      }, tags: 'api-mode');
    }
  }

  testWidgets(
      'visible amounts validate while a switch removes hidden invalid fields',
      (tester) async {
    final api = _Api()..allServices = true;
    await _mountForm(tester, api, 'M40', UserRole.administrador);
    await _select(tester, 'Cliente', 'Cliente prueba');
    await _select(tester, 'Asesor', 'Asesor prueba');
    await _select(tester, 'Tipo de servicio', 'M40');
    final salary = _textField('Salario diario de cotización');
    final monthly = _textField('Monto mensual');
    await tester.enterText(salary, '12.');
    await tester.enterText(monthly, '123.45');
    await tester.enterText(monthly, '12.345');
    expect(tester.widget<TextField>(monthly).controller!.text, '123.45');
    await tester.enterText(monthly, '12.');

    final save = find.widgetWithText(FilledButton, 'Crear contrato');
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(api.payload, isNull);
    expect(find.text('Captura un importe no negativo con hasta dos decimales.'),
        findsNWidgets(2));
    await _select(tester, 'Tipo de servicio', 'APD');
    await _select(tester, 'Tipo de venta', 'Marketing');
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(api.payload!['tipo_venta_id'], 77);
    expect(api.payload!.containsKey('salario_diario'), false);
    expect(api.payload!.containsKey('monto_mensual'), false);
    expect(find.text('Destino del contrato'), findsOneWidget);
    expect(tester.takeException(), isNull);
  }, tags: 'api-mode');

  testWidgets(
      'M40 recalculates minimum while retaining a valid manual extension',
      (tester) async {
    final api = _Api();
    await _mountForm(tester, api, 'M40', UserRole.administrador);
    await _select(tester, 'Cliente', 'Cliente prueba');
    await _select(tester, 'Asesor', 'Asesor prueba');
    await _select(tester, 'Tipo de servicio', 'M40');
    await _pickDate(tester, 'Fecha de inicio', DateTime(2027, 1, 15));
    await _pickDate(tester, 'Fecha de término estimada', DateTime(2028, 2, 15),
        minimum: DateTime(2028, 1, 14));
    await _pickDate(tester, 'Fecha de inicio', DateTime(2027, 1, 20));
    expect(find.text('15/02/2028'), findsWidgets);
    await tester.enterText(_textField('Duración (meses)'), '24');
    await tester.pumpAndSettle();
    expect(find.text('19/01/2029'), findsWidgets);
    await tester.tap(find.widgetWithText(CheckboxListTile, 'Indefinido'));
    await tester.pumpAndSettle();
    expect(find.text('19/01/2029'), findsNothing);
    await _pickDate(tester, 'Fecha de término estimada', DateTime(2029, 1, 30),
        minimum: DateTime(2027, 1, 20));
    expect(find.text('30/01/2029'), findsWidgets);
    final save = find.widgetWithText(FilledButton, 'Crear contrato');
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(api.payload!['periodo_contrato'], 'Indefinido');
    expect(api.payload!['plazo_indefinido'], true);
    expect(api.payload!['fecha_termino_estimada'], '2029-01-30');
    expect(tester.takeException(), isNull);
  }, tags: 'api-mode');

  for (final platform in [TargetPlatform.windows, TargetPlatform.android]) {
    testWidgets('duration stepper validates and saves on $platform',
        (tester) async {
      debugDefaultTargetPlatformOverride = platform;
      try {
        final api = _Api();
        await _mountForm(tester, api, 'M40', UserRole.asesor, width: 390);
        await _select(tester, 'Cliente', 'Cliente prueba');
        await _select(tester, 'Tipo de servicio', 'M40');
        await _pickDate(tester, 'Fecha de inicio', DateTime(2027, 1, 31));
        final months = _textField('Duración (meses)');
        final indefinite = find.widgetWithText(CheckboxListTile, 'Indefinido');
        final save = find.widgetWithText(FilledButton, 'Crear contrato');
        String value() => tester.widget<TextField>(months).controller!.text;
        bool arrowEnabled(String label) =>
            tester
                .widget<IconButton>(
                  find.byWidgetPredicate(
                      (w) => w is IconButton && w.tooltip == label),
                )
                .onPressed !=
            null;

        await tester.ensureVisible(months);
        await tester.enterText(months, '1');
        await tester.pumpAndSettle();
        expect(arrowEnabled('Disminuir un mes'), isFalse);
        await tester.tap(find.byTooltip('Aumentar un mes'));
        await tester.pumpAndSettle();
        expect(value(), '2');
        await tester.tap(find.byTooltip('Disminuir un mes'));
        await tester.pumpAndSettle();
        expect(value(), '1');

        await tester.enterText(months, '32767');
        await tester.pumpAndSettle();
        expect(arrowEnabled('Aumentar un mes'), isFalse);
        await tester.tap(find.byTooltip('Disminuir un mes'));
        await tester.pumpAndSettle();
        expect(value(), '32766');
        for (final invalid in [
          '0',
          '-2',
          '1.5',
          '32768',
          'abc',
          '2 ',
          '2#',
        ]) {
          await tester.enterText(months, invalid);
          await tester.pumpAndSettle();
          expect(value(), '32766');
        }
        await tester.enterText(months, '');
        await tester.ensureVisible(save);
        await tester.tap(save);
        await tester.pumpAndSettle();
        expect(find.text('Indica la duración en meses.'), findsOneWidget);
        expect(api.payload, isNull);

        await tester.ensureVisible(months);
        await tester.enterText(months, '13');
        await tester.pumpAndSettle();
        final amount = _textField('Monto mensual');
        await tester.ensureVisible(amount);
        await tester.tap(amount);
        await tester.pumpAndSettle();
        expect(value(), '13');
        expect(find.text('28/02/2028'), findsWidgets);
        await tester.ensureVisible(indefinite);
        await tester.tap(indefinite);
        await tester.pumpAndSettle();
        expect(tester.widget<TextField>(months).enabled, isFalse);
        expect(arrowEnabled('Aumentar un mes'), isFalse);
        expect(find.text('28/02/2028'), findsNothing);
        await tester.tap(indefinite);
        await tester.pumpAndSettle();
        expect(tester.widget<TextField>(months).enabled, isTrue);
        expect(value(), '13');
        expect(find.text('28/02/2028'), findsWidgets);
        await tester.ensureVisible(save);
        await tester.tap(save);
        await tester.pumpAndSettle();
        expect(api.payload?['periodo_contrato'], '13 meses');
        expect(api.payload?['cantidad_pagos'], 13);
        expect(api.payload?['plazo_indefinido'], false);
        expect(api.payload?['fecha_termino_estimada'], '2028-02-28');
        expect(tester.takeException(), isNull);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    }, tags: 'api-mode');
  }

  testWidgets('catalog failure uses a transient error and blocks saving',
      (tester) async {
    final api = _Api()..catalogError = true;
    await _mountForm(tester, api, 'APD', UserRole.administrador);
    expect(api.catalogRequests, 1);
    expect(find.byType(SnackBar), findsOneWidget);
    final save = find.widgetWithText(FilledButton, 'Crear contrato');
    expect(tester.widget<FilledButton>(save).onPressed, isNull);
    expect(find.text('Actualizar catálogos'), findsNothing);
    expect(api.payload, isNull);
    expect(tester.takeException(), isNull);
  }, tags: 'api-mode');

  for (final code in ['APD', 'M40R']) {
    testWidgets('$code keeps contractual term fields non applicable',
        (tester) async {
      await _mountForm(tester, _Api(), code, UserRole.administrador);
      await _select(tester, 'Tipo de servicio', code);
      expect(
          find.byWidgetPredicate((w) =>
              w is InputDecorator &&
              w.decoration.labelText == 'Fecha de término estimada'),
          findsNothing);
      expect(_textField('Duración (meses)'), findsNothing);
      expect(find.text('Monto mensual'), findsNothing);
      expect(find.text('Monto total pactado (MXN)'), findsNothing);
      expect(tester.takeException(), isNull);
    }, tags: 'api-mode');
  }

  for (final width in [390.0, 1366.0]) {
    testWidgets(
        'real detail displays persisted and historical conditions at $width',
        (tester) async {
      debugDefaultTargetPlatformOverride =
          width == 390 ? TargetPlatform.android : TargetPlatform.windows;
      try {
        await _mountDetail(tester, _Api(), width);
        expect(find.text('Monto total pactado'), findsOneWidget);
        expect(find.text(r'$12,000.25'), findsOneWidget);
        expect(find.text('14/01/2028'), findsOneWidget);
        expect(find.text('Definido'), findsOneWidget);
        expect(find.text('20,000.00'), findsNothing);
        expect(tester.takeException(), isNull);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    }, tags: 'api-mode');
  }
  testWidgets('historical detail never substitutes a price and APD has no term',
      (tester) async {
    final api = _Api()..historical = true;
    await _mountDetail(tester, api, 1366);
    final summary = find
        .ancestor(
            of: find.text('Resumen económico'),
            matching: find.byType(Container))
        .first;
    expect(
        find.descendant(
            of: summary, matching: find.text('Monto total pactado')),
        findsNothing);
    expect(find.descendant(of: summary, matching: find.text('Monto mensual')),
        findsNothing);
    expect(find.descendant(of: summary, matching: find.text('Plazo')),
        findsNothing);
    expect(
        find.descendant(
            of: summary, matching: find.text('Fecha de término estimada')),
        findsNothing);
    expect(find.text('14/01/2028'), findsNothing);
    expect(tester.takeException(), isNull);
  }, tags: 'api-mode');
}

Finder _textField(String label) => find.byWidgetPredicate(
    (w) => w is TextField && w.decoration?.labelText == label);

Future<void> _select(WidgetTester tester, String label, String text) async {
  final finder = find.byWidgetPredicate((w) =>
      (w is DropdownButtonFormField<String> &&
          w.decoration.labelText == label) ||
      (w is DropdownButtonFormField<int> && w.decoration.labelText == label) ||
      (w is AppSearchableSelect && w.decoration.labelText == label));
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
  await tester.tap(find.text(text).last);
  await tester.pumpAndSettle();
}

Future<void> _pickDate(WidgetTester tester, String label, DateTime date,
    {DateTime? minimum}) async {
  final finder = find.byWidgetPredicate(
      (w) => w is InputDecorator && w.decoration.labelText == label);
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
  final calendar =
      tester.widget<CalendarDatePicker>(find.byType(CalendarDatePicker));
  if (minimum != null) expect(calendar.firstDate, minimum);
  calendar.onDateChanged(date);
  await tester.pumpAndSettle();
  await tester.tap(find.text('OK').last);
  await tester.pumpAndSettle();
}

Future<void> _mountForm(
    WidgetTester tester, _Api api, String code, UserRole role,
    {double width = 1366}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, 1200);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  api.code = code;
  final router = GoRouter(initialLocation: '/form', routes: [
    GoRoute(
        path: '/form',
        builder: (_, __) => const Scaffold(body: ContratoFormPage())),
    GoRoute(
        path: '/contratos/:id',
        builder: (_, __) => const Scaffold(body: Text('Destino del contrato'))),
  ]);
  addTearDown(router.dispose);
  await tester.pumpWidget(ProviderScope(overrides: [
    authControllerProvider.overrideWith((ref) => _Auth(role)),
    contratosRepositoryProvider
        .overrideWithValue(ContratosRepository(demoMode: false, dio: api.dio)),
    apiClientProvider.overrideWithValue(api.dio),
  ], child: MaterialApp.router(theme: AppTheme.light, routerConfig: router)));
  await tester.pumpAndSettle();
}

Future<void> _mountDetail(WidgetTester tester, _Api api, double width) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, 1200);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  // Preexisting ListTiles in Documents use a decorated parent. Exclude only
  // that diagnostic; retain the normal handler for overflow and all other errors.
  await tester.pumpWidget(ProviderScope(
      overrides: [
        authControllerProvider
            .overrideWith((ref) => _Auth(UserRole.administrador)),
        contratosRepositoryProvider.overrideWithValue(
            ContratosRepository(demoMode: false, dio: api.dio)),
      ],
      child: MaterialApp(
          theme: AppTheme.light,
          home: const Scaffold(
              body: ContratoDetallePage(contratoId: 'created')))));
  await tester.pumpAndSettle();
}

class _Api {
  _Api() {
    dio.interceptors.add(InterceptorsWrapper(onRequest: (request, handler) {
      if (request.path == '/finanzas/contratos/opciones') {
        catalogRequests++;
        if (catalogError) {
          handler.reject(DioException(requestOptions: request));
          return;
        }
        handler.resolve(Response(requestOptions: request, data: {
          'servicios': [
            if (allServices)
              for (final (index, name) in ['APD', 'M10', 'M40', 'M40R'].indexed)
                {'id': 72 + index, 'codigo_folio': name, 'nombre': name}
            else
              {'id': 72, 'codigo_folio': code, 'nombre': code}
          ],
          'estados': [
            {'id': 106, 'nombre': 'Borrador'},
            {'id': 107, 'nombre': 'Pendiente de aprobación'},
            {'id': 108, 'nombre': 'Activo'},
            {'id': 109, 'nombre': 'Finalizado'},
            {'id': 110, 'nombre': 'Cancelado'},
          ],
          'asesores': [
            {'id': 'advisor', 'nombre': 'Asesor prueba'}
          ],
          'tipos_venta': [
            {'id': 77, 'nombre': 'Marketing'}
          ],
          'capacidades': {'documentos': false},
        }));
      } else if (request.path == '/clientes') {
        clientRequests++;
        final secondPage = request.queryParameters['page'] == 2;
        handler.resolve(Response(requestOptions: request, data: {
          'data': [
            if (!secondPage) {'id': 'client', 'nombre': 'Cliente prueba'},
            if (pagedClients && !secondPage)
              {'id': 'paused', 'nombre': 'Cliente pausado', 'pausado': true},
            if (secondPage)
              {
                'id': 'client-page-2',
                'nombre': 'Lucía',
                'apellido_paterno': 'Morales',
                'apellido_materno': 'Pérez',
                'pausado': false,
              },
          ],
          'pagination': {'totalPages': pagedClients ? 2 : 1},
        }));
      } else if (request.method == 'POST') {
        if (activeConflict) {
          handler.reject(DioException(
              requestOptions: request,
              response: Response(
                  requestOptions: request,
                  statusCode: 409,
                  data: {
                    'codigo': 'CLIENTE_CON_CONTRATO_ACTIVO',
                    'message': activeMessage
                  })));
          return;
        }
        payload = Map<String, dynamic>.from(request.data as Map);
        handler.resolve(Response(
            requestOptions: request,
            statusCode: 201,
            data: _contract(payload!)));
      } else if (request.path.endsWith('/created')) {
        handler.resolve(Response(requestOptions: request, data: _contract({})));
      } else {
        handler.resolve(Response(requestOptions: request, data: {
          'data': <dynamic>[],
          'pagination': {'totalPages': 0}
        }));
      }
    }));
  }
  final dio = Dio();
  Map<String, dynamic>? payload;
  String code = 'M10';
  int catalogRequests = 0;
  static const activeMessage =
      'Este cliente ya tiene un contrato activo. Debe finalizarlo o cancelarlo antes de contratar otro servicio.';
  bool activeConflict = false;
  bool catalogError = false;
  bool allServices = false;
  int clientRequests = 0;
  bool pagedClients = false;
  bool historical = false;
  Map<String, dynamic> _contract(Map<String, dynamic> data) => {
        'id': 'created',
        'cliente_id': 'client',
        'servicio_id': 72,
        'asesor_id': 'advisor',
        'folio': 'FOLIO',
        'fecha_contrato': '2027-01-15',
        'creado_en': '2027-01-15T17:00:00Z',
        'estado_contrato_id': 106,
        'estados_contratos': {'nombre': 'Borrador'},
        'servicios': {
          'codigo_folio': historical ? 'APD' : 'M10',
          'nombre': historical ? 'APD' : 'Modalidad 10'
        },
        'clientes': {'nombre': 'Cliente prueba'},
        'usuarios': {'nombre': 'Asesor prueba'},
        'seguimiento_m10': historical ? null : {'periodo_contrato': '12 meses'},
        'monto_total_pactado': historical ? null : '12000.25',
        'fecha_termino_estimada': historical ? null : '2028-01-14',
        'plazo_indefinido': historical ? null : false,
        ...data,
      };
}

class _Auth extends AuthController {
  _Auth(UserRole role)
      : super(AuthRepository(Dio(), const TokenStorage(FlutterSecureStorage())),
            demoMode: true, demoRole: role) {
    state = AsyncData(AuthSessionModel(
        id: 'session',
        name: 'Asesor prueba',
        email: 'test@example.test',
        role: role));
  }
}
