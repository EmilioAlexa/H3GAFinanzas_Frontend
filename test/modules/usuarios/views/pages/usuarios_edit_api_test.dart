import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:h3ga_finanzas/app/theme/app_theme.dart';
import 'package:h3ga_finanzas/core/widgets/app_dialog.dart';
import 'package:h3ga_finanzas/modules/usuarios/controllers/usuarios_controller.dart';
import 'package:h3ga_finanzas/modules/usuarios/repositories/usuarios_repository.dart';
import 'package:h3ga_finanzas/modules/usuarios/views/pages/usuarios_page.dart';

void main() {
  testWidgets('failed API update keeps the editor and entered values',
      (tester) async {
    final adapter = _UsersApi()..failUpdate = true;
    await _mount(tester, adapter);
    await _action(tester, 'Editar usuario');
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Nombre'), 'Ana María');
    await tester.ensureVisible(find.text('Guardar cambios'));
    await tester.tap(find.text('Guardar cambios'));
    await tester.pumpAndSettle();
    expect(find.byType(AppDialog), findsOneWidget);
    expect(find.text('Ana María'), findsOneWidget);
    expect(find.text('Datos actualizados.'), findsNothing);
    expect(adapter.requests.where((r) => r.method == 'PATCH'), hasLength(1));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'editing real role 266 opens original form and saves profile without changing role',
      (tester) async {
    final adapter = _UsersApi();
    await _mount(tester, adapter);
    await _action(tester, 'Editar usuario');
    expect(find.byType(AppDialog), findsOneWidget);
    expect(
        tester
            .widget<DropdownButtonFormField<String>>(
                find.byType(DropdownButtonFormField<String>))
            .initialValue,
        '266');
    expect(tester.takeException(), isNull);
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Nombre'), 'Ana María');
    await tester.ensureVisible(find.text('Guardar cambios'));
    await tester.tap(find.text('Guardar cambios'));
    await tester.pumpAndSettle();
    final request = adapter.requests.where((r) => r.method == 'PATCH').single;
    expect(request.path, '/usuarios/user-1');
    expect(request.data, {
      'nombre': 'Ana María',
      'apellido_paterno': 'López',
      'apellido_materno': null,
      'correo_electronico': 'ana@example.test'
    });
    expect(find.byType(AppDialog), findsNothing);
    expect(find.text('Ana María López'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('editing and changing role uses numeric API id, never demo id',
      (tester) async {
    final adapter = _UsersApi();
    await _mount(tester, adapter);
    await _action(tester, 'Editar usuario');
    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('administrador financiero').last);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Guardar cambios'));
    await tester.tap(find.text('Guardar cambios'));
    await tester.pumpAndSettle();
    final patches = adapter.requests.where((r) => r.method == 'PATCH').toList();
    expect(patches.map((r) => r.path),
        ['/usuarios/user-1', '/usuarios/user-1/rol']);
    expect(patches.last.data, {'rol_id': 267});
    expect(tester.takeException(), isNull);
  });

  testWidgets('change role dialog also preselects actual id 266',
      (tester) async {
    final adapter = _UsersApi();
    await _mount(tester, adapter);
    await _action(tester, 'Cambiar rol');
    expect(
        tester
            .widget<DropdownButtonFormField<String>>(
                find.byType(DropdownButtonFormField<String>))
            .initialValue,
        '266');
    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('administrador financiero').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirmar cambio'));
    await tester.pumpAndSettle();
    expect(adapter.requests.where((r) => r.method == 'PATCH').single.data,
        {'rol_id': 267});
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'unknown role stays unselected instead of crashing or silently assigning another',
      (tester) async {
    final adapter = _UsersApi()..roleId = 999;
    await _mount(tester, adapter);
    await _action(tester, 'Editar usuario');
    expect(
        tester
            .widget<DropdownButtonFormField<String>>(
                find.byType(DropdownButtonFormField<String>))
            .initialValue,
        isNull);
    await tester.ensureVisible(find.text('Guardar cambios'));
    await tester.tap(find.text('Guardar cambios'));
    await tester.pumpAndSettle();
    expect(find.text('Selecciona un rol.'), findsOneWidget);
    expect(adapter.requests.where((r) => r.method == 'PATCH'), isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('catalogue failure does not open a form with demo role options',
      (tester) async {
    final adapter = _UsersApi()..failRoles = true;
    await _mount(tester, adapter);
    await _action(tester, 'Editar usuario');
    expect(find.byType(AppDialog), findsNothing);
    expect(find.text('No se pudieron cargar los roles. Inténtalo de nuevo.'),
        findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

Future<void> _mount(WidgetTester tester, _UsersApi adapter) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(1280, 1000);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'))
    ..httpClientAdapter = adapter;
  await tester.pumpWidget(ProviderScope(
      overrides: [
        usuariosDemoModeProvider.overrideWith((ref) => false),
        usuariosRepositoryProvider
            .overrideWith((ref) => UsuariosRepository(dio: dio)),
      ],
      child: MaterialApp(
          theme: AppTheme.light, home: const Scaffold(body: UsuariosPage()))));
  await tester.pumpAndSettle();
}

Future<void> _action(WidgetTester tester, String label) async {
  await tester.tap(find.byTooltip('Acciones para Ana López'));
  await tester.pumpAndSettle();
  await tester.tap(find.text(label));
  await tester.pumpAndSettle();
}

class _UsersApi implements HttpClientAdapter {
  final requests = <RequestOptions>[];
  var roleId = 266;
  var name = 'Ana';
  var failRoles = false;
  var failUpdate = false;
  Map<String, dynamic> get user => {
        'id': 'user-1',
        'nombre': name,
        'apellido_paterno': 'López',
        'apellido_materno': null,
        'correo_electronico': 'ana@example.test',
        'rol_id': roleId,
        'roles': {
          'id': roleId,
          'nombre': roleId == 267 ? 'administrador financiero' : 'administrador'
        },
        'activo': true,
        'fecha_creacion': '2026-01-01T00:00:00.000Z',
      };
  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    requests.add(options);
    Object body;
    var status = 200;
    if (options.path == '/roles') {
      body = failRoles
          ? {'message': 'No disponible'}
          : [
              {'id': 266, 'nombre': 'administrador'},
              {'id': 267, 'nombre': 'administrador financiero'},
              {'id': 268, 'nombre': 'asesor'},
            ];
      if (failRoles) status = 503;
    } else if (options.method == 'PATCH') {
      if (failUpdate) {
        return ResponseBody.fromString(
            jsonEncode({'message': 'Cambio no permitido'}), 400,
            headers: {
              Headers.contentTypeHeader: [Headers.jsonContentType]
            });
      }
      final data = options.data as Map;
      if (options.path.endsWith('/rol')) {
        roleId = data['rol_id'] as int;
      } else {
        name = data['nombre'] as String;
      }
      body = user;
    } else {
      body = [user];
    }
    return ResponseBody.fromString(jsonEncode(body), status, headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType]
    });
  }

  @override
  void close({bool force = false}) {}
}
