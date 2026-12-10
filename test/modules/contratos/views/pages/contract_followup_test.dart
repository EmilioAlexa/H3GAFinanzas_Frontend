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
import 'package:h3ga_finanzas/modules/contratos/contratos.dart';
import 'package:h3ga_finanzas/modules/contratos/models/contract_followup_model.dart';
import 'package:h3ga_finanzas/modules/contratos/views/widgets/contract_followup_dialog.dart';
import 'package:intl/date_symbol_data_local.dart';

Future<void> main() async {
  await initializeDateFormatting('es_MX');
  test('draft preserves omitted, null and zero with stable retry identity', () {
    final api = _Api('APD'), draft = ContractFollowupDraft();
    draft.initialize(api.data());
    expect(draft.dirty, false);
    draft.controllers['monto_cobro_esperado']!.text = '0';
    draft.reason.text = 'Estimación';
    final first = draft.payload();
    expect(first['monto_cobro_esperado'], '0.00');
    expect(first.keys.toSet(),
        {'version', 'solicitud_id', 'motivo', 'monto_cobro_esperado'});
    expect(draft.payload()['solicitud_id'], first['solicitud_id']);
    draft.controllers['porcentaje_cobro']!.text = '25.5';
    expect(draft.payload()['solicitud_id'], isNot(first['solicitud_id']));
    draft.reject();
    expect(draft.dirty, false);
    draft.dispose();
  });
  test(
      'explicit clear differs from an untouched value without treating zero as null',
      () {
    final api = _Api('M40R')..values['monto_confirmado'] = '50.00';
    final draft = ContractFollowupDraft()..initialize(api.data());
    draft.controllers['monto_confirmado']!.clear();
    expect(draft.changes, {'monto_confirmado': null});
    draft.controllers['monto_confirmado']!.text = '0';
    expect(draft.changes, {'monto_confirmado': '0.00'});
    draft.dispose();
  });
  for (final code in ['APD', 'M10', 'M40', 'M40R']) {
    testWidgets(
        '$code displays only its real followup fields and never creates data on GET',
        (tester) async {
      final api = _Api(code);
      await _mount(tester, api);
      for (final field in followupFields[code]!) {
        if (api.editable.contains(field.key) &&
            ![FollowupFieldKind.provider, FollowupFieldKind.modality]
                .contains(field.kind)) {
          expect(find.byKey(ValueKey('followup-${field.key}')), findsOneWidget);
        }
      }
      expect(find.byKey(const Key('followup-salario_diario')), findsNothing);
      expect(find.byKey(const Key('followup-monto_mensual')), findsNothing);
      if (code != 'APD') {
        expect(find.text('Gestionar proveedores'), findsNothing);
      }
      if (code == 'M40R') {
        expect(find.text('Importe retroactivo estimado'), findsOneWidget);
        expect(find.text('Importe retroactivo confirmado'), findsOneWidget);
        expect(find.text('Término contractual estimado'), findsNothing);
      }
      expect(api.patches, isEmpty);
      expect(api.reads, 1);
      expect(find.text('No registrado'), findsWidgets);
      expect(tester.takeException(), isNull);
    }, skip: AppEnv.demoMode);
  }
  for (final role in [
    UserRole.administrador,
    UserRole.administradorFinanciero
  ]) {
    testWidgets(
        '$role saves manual APD estimates without calculating or creating obligations',
        (tester) async {
      final api = _Api('APD');
      await _mount(tester, api, role: role);
      await tester
          .ensureVisible(find.byKey(const Key('followup-porcentaje_cobro')));
      await tester.enterText(
          find.byKey(const Key('followup-porcentaje_cobro')), '101');
      await tester.pumpAndSettle();
      await _save(tester);
      expect(
          find.text('El porcentaje debe estar entre 0 y 100.'), findsOneWidget);
      expect(api.patches, isEmpty);
      await tester.enterText(
          find.byKey(const Key('followup-porcentaje_cobro')), '25.50');
      await tester.enterText(
          find.byKey(const Key('followup-monto_cobro_esperado')), '123.45');
      await tester.pumpAndSettle();
      await _save(tester);
      expect(find.text('Indica el motivo de actualización.'), findsOneWidget);
      await tester.enterText(
          find.byKey(const Key('followup-reason')), 'Estimación comunicada');
      await _save(tester);
      expect(api.patches.single.path, '/finanzas/contratos/c/seguimiento');
      final body = api.patches.single.data as Map;
      expect(body.keys.toSet(), {
        'version',
        'solicitud_id',
        'motivo',
        'porcentaje_cobro',
        'monto_cobro_esperado'
      });
      expect(body['porcentaje_cobro'], '25.50');
      expect(body['monto_cobro_esperado'], '123.45');
      expect(api.reads, 1);
      expect(api.events, 1);
      expect(find.text('Seguimiento guardado.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }, skip: AppEnv.demoMode);
  }
  testWidgets(
      'advisor consults historical provider without administrative controls',
      (tester) async {
    final api = _Api('APD')..role = UserRole.asesor;
    api.providers.add({
      'id': 10,
      'nombre': 'Proveedor anterior',
      'descripcion': null,
      'activo': false,
      'version': 'a' * 64
    });
    api.values['proveedor_id'] = 10;
    await _mount(tester, api, role: UserRole.asesor);
    expect(find.text('Proveedor anterior'), findsOneWidget);
    expect(find.text('Guardar seguimiento'), findsNothing);
    expect(find.text('Gestionar proveedores'), findsNothing);
    expect(find.byKey(const Key('followup-porcentaje_cobro')), findsNothing);
    expect(api.providerReads, 0);
    expect(tester.takeException(), isNull);
  }, skip: AppEnv.demoMode);
  testWidgets(
      'optional provider can be assigned and an inactive historical provider stays visible',
      (tester) async {
    final api = _Api('APD');
    api.providers.addAll([
      {
        'id': 10,
        'nombre': 'Proveedor activo',
        'descripcion': null,
        'activo': true,
        'version': 'a' * 64
      },
      {
        'id': 20,
        'nombre': 'Proveedor anterior',
        'descripcion': null,
        'activo': false,
        'version': 'a' * 64
      },
    ]);
    api.values['proveedor_id'] = 20;
    await _mount(tester, api);
    final select = _selector('provider');
    await tester.ensureVisible(select);
    await tester.tap(select);
    await tester.pumpAndSettle();
    expect(find.text('Proveedor anterior (inactivo)'), findsWidgets);
    await tester.tap(find.text('Proveedor activo').last);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('followup-reason')));
    await tester.enterText(
        find.byKey(const Key('followup-reason')), 'Proveedor asignado');
    await _save(tester);
    expect((api.patches.single.data as Map)['proveedor_id'], 10);
    expect(tester.takeException(), isNull);
  }, skip: AppEnv.demoMode);
  testWidgets(
      'provider catalog creates and deactivates without deleting historical records',
      (tester) async {
    final api = _Api('APD');
    await _mount(tester, api);
    await tester.ensureVisible(find.text('Gestionar proveedores'));
    await tester.tap(find.text('Gestionar proveedores'));
    await tester.pumpAndSettle();
    expect(find.text('No hay proveedores registrados.'), findsOneWidget);
    await tester.tap(find.text('Registrar proveedor'));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byKey(const Key('provider-name')), 'Proveedor de prueba');
    await tester.enterText(
        find.byKey(const Key('provider-description')), 'Alta y baja');
    await tester.ensureVisible(find.text('Guardar proveedor'));
    await tester.tap(find.text('Guardar proveedor'));
    await tester.pumpAndSettle();
    expect(api.providers, hasLength(1));
    expect(find.text('Proveedor de prueba'), findsOneWidget);
    await tester.tap(find.byTooltip('Editar proveedor'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(SwitchListTile));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Guardar proveedor'));
    await tester.tap(find.text('Guardar proveedor'));
    await tester.pumpAndSettle();
    expect(api.providers.single['activo'], false);
    expect(find.text('Inactivo'), findsOneWidget);
    expect(api.requests.where((r) => r.method == 'DELETE'), isEmpty);
    expect(api.providerPatches.single.data,
        {'version': 'a' * 64, 'activo': false});
    expect(tester.takeException(), isNull);
  }, skip: AppEnv.demoMode);
  testWidgets('M10 captures agreed inscription without an automatic collection',
      (tester) async {
    final api = _Api('M10');
    await _mount(tester, api);
    await tester.ensureVisible(
        find.byKey(const Key('followup-monto_pago_inscripcion')));
    await tester.enterText(
        find.byKey(const Key('followup-monto_pago_inscripcion')), '1250.50');
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byKey(const Key('followup-reason')), 'Importe acordado');
    await _save(tester);
    expect(
        (api.patches.single.data as Map)['monto_pago_inscripcion'], '1250.50');
    expect((api.patches.single.data as Map).containsKey('fecha_tramite_pago'),
        false);
    expect(api.values['fecha_tramite_pago'], isNull);
    expect(api.requests.where((r) => r.path.contains('pagos-programados')),
        isEmpty);
  }, skip: AppEnv.demoMode);

  for (final role in [
    UserRole.administrador,
    UserRole.administradorFinanciero
  ]) {
    testWidgets(
        '$role selects an optional APD modality with reason and minimal payload',
        (tester) async {
      final api = _Api('APD');
      api.modalities.addAll([
        {
          'id': 10,
          'nombre': 'Modalidad vigente',
          'descripcion': null,
          'activo': true,
          'version': 'a' * 64
        },
        {
          'id': 20,
          'nombre': 'Modalidad anterior',
          'descripcion': null,
          'activo': false,
          'version': 'a' * 64
        },
      ]);
      api.values['modalidad_apd_id'] = 20;
      await _mount(tester, api, role: role);
      await tester.ensureVisible(_selector('modality'));
      await tester.tap(_selector('modality'));
      await tester.pumpAndSettle();
      expect(find.text('Modalidad anterior (inactiva)'), findsWidgets);
      await tester.tap(find.text('Modalidad vigente').last);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('followup-reason')));
      await tester.enterText(
          find.byKey(const Key('followup-reason')), 'Asignación de modalidad');
      await _save(tester);
      final body = api.patches.single.data as Map;
      expect(body.keys.toSet(),
          {'version', 'solicitud_id', 'motivo', 'modalidad_apd_id'});
      expect(body['modalidad_apd_id'], 10);
      expect(api.reads, 1);
      expect(api.events, 1);
      expect(tester.takeException(), isNull);
    }, skip: AppEnv.demoMode);
  }
  testWidgets(
      'explicitly removes an APD modality without changing other fields',
      (tester) async {
    final api = _Api('APD');
    api.modalities.add({
      'id': 10,
      'nombre': 'Modalidad vigente',
      'descripcion': null,
      'activo': true
    });
    api.values['modalidad_apd_id'] = 10;
    await _mount(tester, api);
    await tester.ensureVisible(_selector('modality'));
    await tester.tap(_selector('modality'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('No registrado').last);
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byKey(const Key('followup-reason')), 'Retiro explícito');
    await _save(tester);
    final body = api.patches.single.data as Map;
    expect(body.containsKey('modalidad_apd_id'), true);
    expect(body['modalidad_apd_id'], null);
    expect(body.containsKey('proveedor_id'), false);
  }, skip: AppEnv.demoMode);
  testWidgets(
      'modality maintenance uses the existing dialog pattern and keeps used names protected',
      (tester) async {
    final api = _Api('APD');
    await _mount(tester, api);
    await tester.ensureVisible(find.text('Gestionar modalidades'));
    await tester.tap(find.text('Gestionar modalidades'));
    await tester.pumpAndSettle();
    expect(find.text('No hay modalidades registradas.'), findsOneWidget);
    await tester.tap(find.text('Registrar modalidad'));
    await tester.pumpAndSettle();
    expect(find.byType(SwitchListTile), findsNothing);
    await tester.enterText(
        find.byKey(const Key('modality-name')), 'Modalidad empresarial');
    await tester.enterText(
        find.byKey(const Key('modality-description')), 'Definición vigente');
    await tester.ensureVisible(find.text('Guardar modalidad'));
    await tester.tap(find.text('Guardar modalidad'));
    await tester.pumpAndSettle();
    expect(api.modalities.single['activo'], true);
    await tester.tap(find.byTooltip('Editar modalidad'));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byKey(const Key('modality-name')), 'Modalidad actualizada');
    await tester.tap(find.byType(SwitchListTile));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Guardar modalidad'));
    await tester.tap(find.text('Guardar modalidad'));
    await tester.pumpAndSettle();
    expect(api.modalities.single['nombre'], 'Modalidad actualizada');
    expect(api.modalities.single['activo'], false);
    await tester.tap(find.byTooltip('Editar modalidad'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(SwitchListTile));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Guardar modalidad'));
    await tester.tap(find.text('Guardar modalidad'));
    await tester.pumpAndSettle();
    expect(api.modalities.single['activo'], true);
    expect(api.requests.where((r) => r.method == 'DELETE'), isEmpty);
    api.usedModalities.add(api.modalities.single['id'] as int);
    await tester.tap(find.text('Cerrar').last);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Gestionar modalidades'));
    await tester.tap(find.text('Gestionar modalidades'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Editar modalidad'));
    await tester.pumpAndSettle();
    expect(
        tester
            .widget<TextFormField>(find.byKey(const Key('modality-name')))
            .enabled,
        false);
    expect(find.text('El nombre está protegido por su uso histórico.'),
        findsOneWidget);
    expect(tester.takeException(), isNull);
  }, skip: AppEnv.demoMode);
  testWidgets(
      'advisor sees assigned inactive APD modality without catalog access',
      (tester) async {
    final api = _Api('APD');
    api.modalities.add({
      'id': 10,
      'nombre': 'Modalidad histórica',
      'descripcion': null,
      'activo': false
    });
    api.values['modalidad_apd_id'] = 10;
    await _mount(tester, api, role: UserRole.asesor);
    expect(find.text('Modalidad histórica (inactiva)'), findsOneWidget);
    expect(find.text('Gestionar modalidades'), findsNothing);
    expect(_selector('modality'), findsNothing);
    expect(api.modalityReads, 0);
  }, skip: AppEnv.demoMode);
  testWidgets(
      'resources are read per obligation including unknown and zero, with legacy value separate',
      (tester) async {
    final api = _Api('APD');
    api.values['monto_recurso_cliente'] = '75.00';
    api.resources.addAll([
      {
        'programacion_id': 'obligation-1',
        'numero_pago': 1,
        'monto_recibido_beneficiario_apd': '10.00'
      },
      {
        'programacion_id': 'obligation-2',
        'numero_pago': 2,
        'monto_recibido_beneficiario_apd': '10.00'
      },
      {
        'programacion_id': 'obligation-3',
        'numero_pago': 3,
        'monto_recibido_beneficiario_apd': null
      },
      {
        'programacion_id': 'obligation-4',
        'numero_pago': 4,
        'monto_recibido_beneficiario_apd': '0.00'
      },
    ]);
    await _mount(tester, api);
    await tester
        .ensureVisible(find.text('Recursos registrados en Programaciones'));
    expect(find.text('Programación 1'), findsOneWidget);
    expect(find.text('Programación 4'), findsOneWidget);
    expect(find.text(r'$10.00'), findsNWidgets(2));
    expect(find.text(r'$0.00'), findsOneWidget);
    expect(find.text(r'$75.00'), findsOneWidget);
    expect(find.text(r'$20.00'), findsNothing);
    expect(
        find.text('Cantidad recibida — histórico contractual'), findsOneWidget);
    expect(
        find.byKey(const Key('followup-monto_recurso_cliente')), findsNothing);
    expect(api.patches, isEmpty);
    expect(api.events, 0);
    expect(tester.takeException(), isNull);
  }, skip: AppEnv.demoMode);
  testWidgets(
      'no resources show No registrado without a null legacy field or computed total',
      (tester) async {
    final api = _Api('APD');
    await _mount(tester, api);
    expect(find.text('Recursos registrados en Programaciones'), findsOneWidget);
    expect(find.text('No registrado'), findsWidgets);
    expect(
        find.text('Cantidad recibida — histórico contractual'), findsNothing);
    expect(api.patches, isEmpty);
  }, skip: AppEnv.demoMode);
  testWidgets(
      'M40R separates estimated and confirmed figures including explicit clearing',
      (tester) async {
    final api = _Api('M40R')
      ..values['monto_estimado'] = '1000.00'
      ..values['monto_confirmado'] = '950.00';
    await _mount(tester, api);
    expect(
        tester
            .widget<TextFormField>(
                find.byKey(const Key('followup-monto_estimado')))
            .controller!
            .text,
        '1000.00');
    await tester.enterText(
        find.byKey(const Key('followup-monto_confirmado')), '');
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byKey(const Key('followup-reason')), 'Corrección de confirmación');
    await _save(tester);
    expect((api.patches.single.data as Map)['monto_confirmado'], null);
    expect(
        (api.patches.single.data as Map).containsKey('monto_estimado'), false);
    expect(api.values['monto_estimado'], '1000.00');
  }, skip: AppEnv.demoMode);
  testWidgets('HTTP rejection shows business error and reloads persisted data',
      (tester) async {
    final api = _Api('M40R')..values['monto_estimado'] = '100.00';
    await _mount(tester, api);
    await tester.enterText(
        find.byKey(const Key('followup-monto_estimado')), '200.00');
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byKey(const Key('followup-reason')), 'Corrección');
    api.reject = true;
    api.values['monto_estimado'] = '150.00';
    api.version++;
    await _save(tester);
    expect(find.text('El seguimiento cambió. Revisa los valores actuales.'),
        findsOneWidget);
    expect(find.text('Seguimiento guardado.'), findsNothing);
    expect(
        tester
            .widget<TextFormField>(
                find.byKey(const Key('followup-monto_estimado')))
            .controller!
            .text,
        '150.00');
    expect(api.events, 0);
    expect(api.reads, 2);
    expect(tester.takeException(), isNull);
  }, skip: AppEnv.demoMode);
  testWidgets('lost response retries the same audited operation',
      (tester) async {
    final api = _Api('M10')..lose = true;
    await _mount(tester, api);
    await tester.enterText(
        find.byKey(const Key('followup-observaciones')), 'Avance del trámite');
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('followup-reason')), 'Captura');
    await _save(tester);
    expect(find.text('No se pudo conectar con el servidor.'), findsOneWidget);
    await _save(tester);
    expect(api.patches, hasLength(2));
    expect((api.patches[0].data as Map)['solicitud_id'],
        (api.patches[1].data as Map)['solicitud_id']);
    expect(api.events, 1);
    expect(tester.takeException(), isNull);
  }, skip: AppEnv.demoMode);
  testWidgets(
      'date capture is optional and clear does not replace it with today',
      (tester) async {
    final api = _Api('M10');
    await _mount(tester, api);
    final date = find.byKey(const Key('followup-fecha_inicio_tramite'));
    expect(tester.widget<TextFormField>(date).controller!.text, isEmpty);
    await tester.ensureVisible(date);
    await tester.tap(date);
    await tester.pumpAndSettle();
    await tester.tap(find.text('15').last);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    final selected = tester.widget<TextFormField>(date).controller!.text;
    expect(selected, matches(RegExp(r'^\d{4}-\d{2}-15$')));
    await tester.enterText(
        find.byKey(const Key('followup-reason')), 'Inicio conocido');
    await _save(tester);
    expect(api.values['fecha_inicio_tramite'], selected);
    await tester.ensureVisible(find.byTooltip('Quitar fecha'));
    await tester.tap(find.byTooltip('Quitar fecha'));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byKey(const Key('followup-reason')), 'Corrección de fecha');
    await _save(tester);
    expect(api.values['fecha_inicio_tramite'], null);
  }, skip: AppEnv.demoMode);
  testWidgets('existing payment navigation remains an external read workflow',
      (tester) async {
    final api = _Api('APD');
    await _mount(tester, api);
    await tester.ensureVisible(find.text('Ver programaciones'));
    await tester.tap(find.text('Ver programaciones'));
    await tester.pumpAndSettle();
    expect(find.text('Destino programaciones'), findsOneWidget);
    expect(api.patches, isEmpty);
    expect(
        api.requests.any((r) => r.path.contains('pagos-programados')), false);
  }, skip: AppEnv.demoMode);
  testWidgets(
      'contract detail opens followup without changing its edit controls',
      (tester) async {
    final api = _Api('M40R');
    await _mount(tester, api, detail: true);
    expect(find.text('Seguimiento M40R'), findsOneWidget);
    expect(api.reads, 1);
    expect(tester.takeException(), isNull);
  }, skip: AppEnv.demoMode);
  for (final platform in [TargetPlatform.windows, TargetPlatform.android]) {
    for (final width in [390.0, 768.0, 1366.0, 1920.0]) {
      for (final code in ['APD', 'M10', 'M40', 'M40R']) {
        testWidgets(
            '$code followup adapts at $width $platform without overflow',
            (tester) async {
          debugDefaultTargetPlatformOverride = platform;
          try {
            final api = _Api(code);
            await _mount(tester, api, width: width);
            if (code == 'APD') {
              final provider =
                  find.widgetWithText(TextButton, 'Gestionar proveedores');
              final modality =
                  find.widgetWithText(TextButton, 'Gestionar modalidades');
              final wrap = tester.widget<Wrap>(find
                  .ancestor(of: provider, matching: find.byType(Wrap))
                  .first);
              expect(wrap.spacing, AppTheme.space2);
              expect(wrap.runSpacing, AppTheme.space2);
              final providerRect = tester.getRect(provider);
              final modalityRect = tester.getRect(modality);
              if (width >= 768) {
                expect(modalityRect.top, providerRect.top);
                expect(modalityRect.left, greaterThan(providerRect.right));
              } else {
                expect(modalityRect.top,
                    greaterThanOrEqualTo(providerRect.bottom));
              }
              final content =
                  tester.getRect(find.byKey(const Key('app-dialog-content')));
              for (final rect in [providerRect, modalityRect]) {
                expect(rect.left, greaterThanOrEqualTo(content.left));
                expect(rect.right, lessThanOrEqualTo(content.right));
              }
              expect(api.patches, isEmpty);
            }

            await tester
                .ensureVisible(find.byKey(const Key('followup-observaciones')));
            await tester.enterText(
                find.byKey(const Key('followup-observaciones')),
                'Observaciones operativas');
            await tester.pumpAndSettle();
            await tester
                .ensureVisible(find.byKey(const Key('followup-reason')));
            await tester.enterText(
                find.byKey(const Key('followup-reason')), 'Actualización');
            expect(tester.takeException(), isNull);
          } finally {
            debugDefaultTargetPlatformOverride = null;
          }
        }, skip: AppEnv.demoMode);
      }
    }
  }
}

Finder _selector(String kind) => find.byWidgetPredicate((w) =>
    w is DropdownButtonFormField<int> &&
    w.key is ValueKey<String> &&
    (w.key as ValueKey<String>).value.startsWith('followup-$kind-'));
Future<void> _save(WidgetTester tester) async {
  final button = find.widgetWithText(FilledButton, 'Guardar seguimiento');
  await tester.ensureVisible(button);
  await tester.tap(button);
  await tester.pumpAndSettle();
}

Future<void> _mount(WidgetTester tester, _Api api,
    {UserRole role = UserRole.administrador,
    double width = 1366,
    bool detail = false}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, 1000);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  api.role = role;
  final previous = FlutterError.onError;
  FlutterError.onError = (details) {
    if (details.exception is FlutterError &&
        (details.exception as FlutterError).diagnostics.any((node) =>
            node is ErrorSummary &&
            node.toDescription() ==
                'ListTile background color or ink splashes may be invisible.')) {
      return;
    }
    previous?.call(details);
  };
  addTearDown(() => FlutterError.onError = previous);
  final router = GoRouter(initialLocation: '/contratos/c', routes: [
    GoRoute(
        path: '/contratos/c',
        builder: (context, _) => Scaffold(
            body: detail
                ? const ContratoDetallePage(contratoId: 'c')
                : Center(
                    child: FilledButton(
                        onPressed: () => showDialog<void>(
                            context: context,
                            builder: (_) => ContractFollowupDialog(
                                contractId: 'c', role: role)),
                        child: const Text('Abrir seguimiento'))))),
    GoRoute(
        path: '/pagos-programados',
        builder: (_, __) =>
            const Scaffold(body: Text('Destino programaciones'))),
    GoRoute(
        path: '/pagos',
        builder: (_, __) => const Scaffold(body: Text('Destino pagos'))),
  ]);
  addTearDown(router.dispose);
  await tester.pumpWidget(ProviderScope(overrides: [
    authControllerProvider.overrideWith((ref) => _Auth(role)),
    contratosRepositoryProvider
        .overrideWithValue(ContratosRepository(demoMode: false, dio: api.dio)),
  ], child: MaterialApp.router(theme: AppTheme.light, routerConfig: router)));
  await tester.pumpAndSettle();
  await tester.tap(find.text(detail ? 'Seguimiento' : 'Abrir seguimiento'));
  await tester.pumpAndSettle();
}

class _Auth extends AuthController {
  _Auth(UserRole role)
      : super(AuthRepository(Dio(), const TokenStorage(FlutterSecureStorage())),
            demoMode: true, demoRole: role) {
    state = AsyncData(AuthSessionModel(
        id: 'admin',
        name: 'Usuario prueba',
        email: 'test@example.test',
        role: role));
  }
}

class _Api {
  _Api(this.code) {
    for (final f in followupFields[code]!) {
      values[f.key] = null;
    }
    dio.interceptors.add(InterceptorsWrapper(onRequest: (r, h) {
      requests.add(r);
      if (r.path.endsWith('/seguimiento')) {
        if (r.method == 'GET') {
          reads++;
          h.resolve(Response(requestOptions: r, data: data()));
          return;
        }
        patches.add(r);
        if (reject) {
          h.reject(DioException(
              requestOptions: r,
              response: Response(requestOptions: r, statusCode: 409, data: {
                'message': 'El seguimiento cambió. Revisa los valores actuales.'
              })));
          return;
        }
        final body = r.data as Map;
        if (keys.add(body['solicitud_id'] as String)) {
          if (body.containsKey('modalidad_apd_id')) {
            final old = values['modalidad_apd_id'] as int?;
            final next = body['modalidad_apd_id'] as int?;
            if (old != null) usedModalities.add(old);
            if (next != null) usedModalities.add(next);
          }
          for (final key in values.keys) {
            if (body.containsKey(key)) values[key] = body[key];
          }
          events++;
          version++;
        }
        if (lose) {
          lose = false;
          h.reject(DioException(requestOptions: r));
          return;
        }
        h.resolve(Response(requestOptions: r, data: data()));
        return;
      }
      if (r.path == '/finanzas/contratos/modalidades-apd') {
        if (r.method == 'GET') {
          modalityReads++;
          h.resolve(Response(requestOptions: r, data: {
            'data': modalities
                .map((m) => {
                      ...m,
                      'nombre_editable': !usedModalities.contains(m['id']) &&
                          values['modalidad_apd_id'] != m['id']
                    })
                .toList()
          }));
          return;
        }
        modalities.add({
          'id': modalities.length + 1,
          'version': 'a' * 64,
          'activo': true,
          'nombre_editable': true,
          ...Map<String, dynamic>.from(r.data as Map)
        });
        h.resolve(Response(
            requestOptions: r, statusCode: 201, data: modalities.last));
        return;
      }
      if (r.method == 'PATCH' && r.path.contains('/modalidades-apd/')) {
        modalityPatches.add(r);
        final id = int.parse(r.path.split('/').last);
        final row = modalities.singleWhere((m) => m['id'] == id);
        row.addAll(Map<String, dynamic>.from(r.data as Map));
        row['version'] = 'b' * 64;
        h.resolve(Response(requestOptions: r, data: row));
        return;
      }
      if (r.path == '/finanzas/contratos/proveedores-apd') {
        if (r.method == 'GET') {
          providerReads++;
          h.resolve(Response(requestOptions: r, data: {
            'data': providers.map((p) => {...p}).toList()
          }));
          return;
        }
        providers.add({
          'id': providers.length + 1,
          'version': 'a' * 64,
          ...Map<String, dynamic>.from(r.data as Map)
        });
        h.resolve(
            Response(requestOptions: r, statusCode: 201, data: providers.last));
        return;
      }
      if (r.method == 'PATCH' && r.path.contains('/proveedores-apd/')) {
        providerPatches.add(r);
        final id = int.parse(r.path.split('/').last);
        final row = providers.singleWhere((p) => p['id'] == id);
        row.addAll(Map<String, dynamic>.from(r.data as Map));
        row['version'] = 'b' * 64;
        h.resolve(Response(requestOptions: r, data: row));
        return;
      }
      h.resolve(Response(requestOptions: r, data: contract()));
    }));
  }
  final String code;
  final dio = Dio();
  final values = <String, dynamic>{}, providers = <Map<String, dynamic>>[];
  final modalities = <Map<String, dynamic>>[],
      resources = <Map<String, dynamic>>[];
  final usedModalities = <int>{};
  int modalityReads = 0;
  final patches = <RequestOptions>[],
      providerPatches = <RequestOptions>[],
      modalityPatches = <RequestOptions>[],
      requests = <RequestOptions>[];
  final keys = <String>{};
  UserRole role = UserRole.administrador;
  int reads = 0, events = 0, version = 0, providerReads = 0;
  bool reject = false, lose = false;
  List<String> get editable => (followupFields[code] ?? [])
      .map((f) => f.key)
      .where((k) => k != 'monto_recurso_cliente')
      .toList();
  Map<String, dynamic> data() {
    final assigned =
        providers.where((p) => p['id'] == values['proveedor_id']).firstOrNull;
    return {
      'contrato_id': 'c',
      'folio': 'CONTRATO-PRUEBA',
      'modalidad': code,
      'registrado': true,
      'version': version.toString().padLeft(64, 'a'),
      'valores': {...values},
      'campos_editables': role == UserRole.asesor ? <String>[] : editable,
      'motivo_bloqueo': role == UserRole.asesor
          ? 'El seguimiento es de consulta para tu perfil.'
          : null,
      'condiciones': {
        'fecha_contrato': '2027-01-15',
        'fecha_termino_estimada':
            ['M10', 'M40'].contains(code) ? '2028-01-14' : null,
        'plazo_indefinido': ['M10', 'M40'].contains(code) ? false : null,
        'monto_mensual': ['M10', 'M40'].contains(code) ? '100.00' : null,
        'salario_diario': ['M40', 'M40R'].contains(code) ? '250.00' : null,
        'periodo_contrato': code == 'M10' ? '12 meses' : null,
        'cantidad_meses': code == 'M40' ? 12 : null
      },
      'proveedores': [
        for (final p in providers)
          if (p['activo'] == true || p['id'] == values['proveedor_id']) {...p}
      ],
      'proveedor_actual': assigned == null ? null : {...assigned},
      'modalidad_apd_actual': modalities
          .where((m) => m['id'] == values['modalidad_apd_id'])
          .firstOrNull,
      'modalidades_apd': [
        for (final m in modalities)
          if (m['activo'] == true || m['id'] == values['modalidad_apd_id'])
            {...m}
      ],
      'recursos_por_programacion': resources.map((r) => {...r}).toList(),
      'tipo_venta_actual': code == 'APD' ? {'nombre': 'Marketing'} : null,
      'bloqueos': <String, String>{},
    };
  }

  Map<String, dynamic> contract() => {
        'id': 'c',
        'folio': 'CONTRATO-PRUEBA',
        'cliente_id': 'client',
        'servicio_id': 72,
        'asesor_id': 'advisor',
        'fecha_contrato': '2027-01-15',
        'creado_en': '2027-01-15T12:00:00Z',
        'estado_contrato_id': 108,
        'estados_contratos': {'nombre': 'Activo'},
        'servicios': {'codigo_folio': code, 'nombre': code},
        'clientes': {'nombre': 'Cliente prueba'},
        'usuarios': {'nombre': 'Asesor prueba'},
        'capacidades': {'documentos': false}
      };
}
