import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:h3ga_finanzas/app/theme/app_theme.dart';
import 'package:h3ga_finanzas/core/storage/token_storage.dart';
import 'package:h3ga_finanzas/modules/auth/auth.dart';
import 'package:h3ga_finanzas/modules/clientes/clientes.dart';

void main() {
  for (final role in [UserRole.administrador, UserRole.asesor]) {
    testWidgets('${role.name} edits through original modal without navigation',
        (tester) async {
      final adapter = _ClientesAdapter()
        ..detailOverrides = {
          ..._fullDetail,
          'usuarios': null,
          'asesor_id': role == UserRole.asesor ? null : 'advisor-1',
        };
      final router = await _mount(tester, role, adapter);
      await _openEditModal(tester);
      expect(router.routeInformationProvider.value.uri.path, '/clientes');
      expect(find.byType(Dialog), findsOneWidget);
      expect(find.text('Editar cliente'), findsOneWidget);
      expect(find.text('Centro privado'), findsOneWidget);
      expect(find.text('Nota existente'), findsOneWidget);
      expect(find.text('Sara Díaz'), findsWidgets);
      expect(
          adapter.requests.where(
              (r) => r.method == 'GET' && r.path == '/clientes/client-1'),
          hasLength(1));
      await tester.enterText(
          find.widgetWithText(TextFormField, 'Nombre *'), 'Ana María');
      await tester
          .ensureVisible(find.widgetWithText(TextFormField, 'Observaciones'));
      await tester.enterText(
          find.widgetWithText(TextFormField, 'Observaciones'), '');
      await tester.ensureVisible(find.text('Guardar'));
      await tester.tap(find.text('Guardar'));
      await tester.pumpAndSettle();
      final request = adapter.requests.where((r) => r.method == 'PATCH').single;
      expect(request.path, '/clientes/client-1');
      final body = request.data as Map;
      expect(body['domicilio'], 'Centro privado');
      expect(body['observaciones_generales'], isNull);
      expect(body['fecha_nacimiento'], '1980-01-02');
      for (final key in ['asesor_id', 'fecha_ingreso', 'pausado']) {
        expect(body, isNot(contains(key)));
      }
      expect(find.byType(Dialog), findsNothing);
      expect(find.text('Ana María López Pérez'), findsOneWidget);
      expect(router.routeInformationProvider.value.uri.path, '/clientes');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      router.dispose();
    });
  }

  testWidgets('detail loading failure does not open an empty editor',
      (tester) async {
    final adapter = _ClientesAdapter()..rejectDetail = true;
    final router = await _mount(tester, UserRole.administrador, adapter);
    await _openEditModal(tester);
    expect(find.byType(Dialog), findsNothing);
    expect(find.text('No se pudo cargar el cliente. Inténtalo de nuevo.'),
        findsOneWidget);
    expect(adapter.requests.where((r) => r.method == 'PATCH'), isEmpty);
    expect(router.routeInformationProvider.value.uri.path, '/clientes');
    await tester.pumpWidget(const SizedBox());
    router.dispose();
  });

  testWidgets(
      'cancel edit leaves record untouched and failed save keeps modal values',
      (tester) async {
    final adapter = _ClientesAdapter()..detailOverrides = _fullDetail;
    final router = await _mount(tester, UserRole.administrador, adapter);
    await _openEditModal(tester);
    await tester.ensureVisible(find.text('Cancelar'));
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    expect(adapter.requests.where((r) => r.method == 'PATCH'), isEmpty);
    adapter.rejectUpdate = true;
    await _openEditModal(tester);
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Nombre *'), 'Ana María');
    await tester.ensureVisible(find.text('Guardar'));
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsOneWidget);
    expect(find.text('No se pudo guardar'), findsOneWidget);
    expect(find.text('Ana María'), findsOneWidget);
    expect(router.routeInformationProvider.value.uri.path, '/clientes');
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    router.dispose();
  });

  for (final width in [390.0, 768.0, 1280.0]) {
    testWidgets(
        'original registration modal fits viewport $width and cancels without posting',
        (tester) async {
      final adapter = _ClientesAdapter();
      final router = await _mount(tester, UserRole.asesor, adapter,
          size: Size(width, 1000));
      await tester.tap(find.text('Registrar cliente'));
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsOneWidget);
      expect(
          tester
              .widget<ConstrainedBox>(
                  find.byKey(const Key('app-dialog-content')))
              .constraints
              .maxWidth,
          760);
      for (final label in [
        'Nombre *',
        'Apellido paterno *',
        'Apellido materno *',
        'Teléfono *',
        'Correo electrónico',
        'CURP *',
        'RFC *',
        'Fecha de ingreso *',
        'Fecha de nacimiento *',
        'Asesor *',
        'Dirección',
        'Referido por',
        'Estatus',
        'Observaciones',
      ]) {
        expect(find.text(label), findsOneWidget);
      }
      expect(find.text('Usuario'), findsOneWidget);
      expect(
          tester
              .widget<TextFormField>(
                  find.widgetWithText(TextFormField, 'Fecha de ingreso *'))
              .enabled,
          isFalse);
      await tester.ensureVisible(find.text('Guardar'));
      await tester.tap(find.text('Guardar'));
      await tester.pumpAndSettle();
      expect(find.text('Campo obligatorio'), findsWidgets);
      await tester.ensureVisible(find.text('Cancelar'));
      await tester.tap(find.text('Cancelar'));
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);
      expect(adapter.requests.where((request) => request.method == 'POST'),
          isEmpty);
      expect(router.routeInformationProvider.value.uri.path, '/clientes');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      router.dispose();
    });

    testWidgets('real client relations fit viewport $width', (tester) async {
      final router = await _mount(tester, UserRole.asesor, _ClientesAdapter(),
          size: Size(width, 1000));
      final showRelations = width < 600 || width >= 1024;
      expect(find.text('Sara Díaz'),
          showRelations ? findsOneWidget : findsNothing);
      expect(find.text('APD, Modalidad 40'),
          showRelations ? findsOneWidget : findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      router.dispose();
    });
  }

  testWidgets('real pagination and search preserve all loaded records',
      (tester) async {
    final adapter = _ClientesAdapter();
    for (var index = 2; index <= 7; index++) {
      adapter.records.add({
        'id': 'client-$index',
        'nombre': 'Persona $index',
        'apellido_paterno': 'Prueba',
        'pausado': true
      });
    }
    final router = await _mount(tester, UserRole.administrador, adapter);
    expect(find.text('Mostrando 1–5 de 7 clientes'), findsOneWidget);
    await tester.tap(find.byTooltip('Página siguiente'));
    await tester.pumpAndSettle();
    expect(find.text('Mostrando 6–7 de 7 clientes'), findsOneWidget);
    expect(find.text('Persona 7 Prueba'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('clientes-search')), 'Ana');
    await tester.pumpAndSettle();
    expect(find.text('Mostrando 1–1 de 1 clientes'), findsOneWidget);
    expect(find.text('Ana López'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    router.dispose();
  });

  for (final role in UserRole.values) {
    testWidgets('real directory respects create permission for ${role.name}',
        (tester) async {
      final adapter = _ClientesAdapter();
      final router = await _mount(tester, role, adapter);
      expect(find.text('Registrar cliente'), findsOneWidget);
      expect(find.text('Sara Díaz'), findsOneWidget);
      expect(find.text('APD, Modalidad 40'), findsOneWidget);
      expect(find.text('Activo'), findsWidgets);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      router.dispose();
    });
  }

  for (final role in UserRole.values) {
    testWidgets(
        '${role.name} opens original modal, posts and sees reloaded directory',
        (tester) async {
      final adapter = _ClientesAdapter();
      final router = await _mount(tester, role, adapter);
      await tester.tap(find.text('Registrar cliente'));
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsOneWidget);
      expect(find.text('Nuevo cliente'), findsNothing);
      expect(find.text(role == UserRole.asesor ? 'Usuario' : 'No asignado'),
          findsOneWidget);
      expect(router.routeInformationProvider.value.uri.path, '/clientes');
      await _fillRegistrationModal(tester);
      await tester.ensureVisible(find.text('Guardar'));
      await tester.tap(find.text('Guardar'));
      await tester.pumpAndSettle();
      expect(router.routeInformationProvider.value.uri.path, '/clientes');
      expect(adapter.requests.where((r) => r.method == 'POST').single.path,
          '/clientes');
      expect(adapter.listRequests, greaterThanOrEqualTo(2));
      expect(find.byType(Dialog), findsNothing);
      expect(find.text('Lucía Ortega Pérez'), findsOneWidget);
      final payload =
          adapter.requests.where((r) => r.method == 'POST').single.data as Map;
      expect(payload['fecha_nacimiento'], '1980-01-02');
      expect(payload['domicilio'], 'Centro');
      expect(payload, isNot(contains('asesor_id')));
      expect(payload, isNot(contains('fecha_ingreso')));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      router.dispose();
    });
  }

  for (final role in UserRole.values) {
    testWidgets('${role.name} can also register from ClienteFormPage',
        (tester) async {
      final adapter = _ClientesAdapter();
      final router = await _mount(tester, role, adapter);
      router.go('/clientes/nuevo');
      await tester.pumpAndSettle();
      expect(find.text('Nuevo cliente'), findsOneWidget);
      expect(find.text('No tienes permiso para esta acción'), findsNothing);
      await tester.enterText(
          find.widgetWithText(TextFormField, 'Nombre *'), 'Lucía');
      await tester.enterText(
          find.widgetWithText(TextFormField, 'Apellido paterno *'), 'Ortega');
      await tester.ensureVisible(find.text('Crear cliente'));
      await tester.tap(find.text('Crear cliente'));
      await tester.pumpAndSettle();
      expect(adapter.requests.where((request) => request.method == 'POST'),
          hasLength(1));
      expect(find.text('Lucía Ortega'), findsOneWidget);
      expect(router.routeInformationProvider.value.uri.path, '/clientes');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      router.dispose();
    });
  }

  testWidgets('API validation error keeps form values and allows retry',
      (tester) async {
    final adapter = _ClientesAdapter()..rejectCreate = true;
    final router = await _mount(tester, UserRole.asesor, adapter);
    await tester.tap(find.text('Registrar cliente'));
    await tester.pumpAndSettle();
    await _fillRegistrationModal(tester);
    await tester.ensureVisible(find.text('Guardar'));
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();
    expect(find.text('Dato inválido'), findsOneWidget);
    expect(find.text('Lucía'), findsOneWidget);
    expect(find.byType(Dialog), findsOneWidget);
    expect(router.routeInformationProvider.value.uri.path, '/clientes');
    expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'Guardar'))
            .onPressed,
        isNotNull);
    await tester.pumpWidget(const SizedBox());
    router.dispose();
  });

  testWidgets('real edit fetches detail, patches and refreshes directory',
      (tester) async {
    final adapter = _ClientesAdapter();
    final router = await _mount(tester, UserRole.administrador, adapter);
    router.go('/clientes/client-1/editar');
    await tester.pumpAndSettle();
    expect(find.text('Editar cliente'), findsOneWidget);
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Nombre *'), 'Ana María');
    await tester.ensureVisible(find.text('Guardar cambios'));
    await tester.tap(find.text('Guardar cambios'));
    await tester.pumpAndSettle();
    expect(adapter.requests.where((r) => r.method == 'PATCH').single.path,
        '/clientes/client-1');
    expect(
        router.routeInformationProvider.value.uri.path, '/clientes/client-1');
    router.go('/clientes');
    await tester.pumpAndSettle();
    expect(find.text('Ana María López'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    router.dispose();
  });

  testWidgets(
      'real filters include every service and client operational status',
      (tester) async {
    final adapter = _ClientesAdapter();
    final router = await _mount(tester, UserRole.administrador, adapter);
    await tester.tap(find.text('Filtros'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Todos los servicios'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Modalidad 40').last);
    await tester.pumpAndSettle();
    expect(find.text('Ana López'), findsOneWidget);
    await tester.tap(find.text('Todos los estados'));
    await tester.pumpAndSettle();
    expect(find.text('Seguimiento'), findsNothing);
    await tester.tap(find.text('Pausado').last);
    await tester.pumpAndSettle();
    expect(find.text('Sin clientes para mostrar'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    router.dispose();
  });
}

const _fullDetail = <String, dynamic>{
  'apellido_materno': 'Pérez',
  'telefono': '9981234567',
  'curp': 'LODM800101MQRPRR09',
  'rfc': 'LODM800101AAA',
  'fecha_ingreso': '2026-01-01T00:00:00.000Z',
  'fecha_nacimiento': '1980-01-02T00:00:00.000Z',
  'domicilio': 'Centro privado',
  'observaciones_generales': 'Nota existente',
  'asesor_id': 'advisor-1',
};

Future<void> _openEditModal(WidgetTester tester) async {
  await tester.tap(find.byTooltip('Acciones de Ana López'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Editar cliente'));
  await tester.pumpAndSettle();
}

Future<void> _fillRegistrationModal(WidgetTester tester) async {
  for (final entry in {
    'Nombre *': 'Lucía',
    'Apellido paterno *': 'Ortega',
    'Apellido materno *': 'Pérez',
    'Teléfono *': '9981234567',
    'CURP *': 'LODM800101MQRPRR09',
    'RFC *': 'LODM800101AAA',
    'Dirección': 'Centro',
  }.entries) {
    final field = find.widgetWithText(TextFormField, entry.key);
    await tester.ensureVisible(field);
    await tester.enterText(field, entry.value);
  }
  final birth = tester.widget<TextFormField>(
      find.widgetWithText(TextFormField, 'Fecha de nacimiento *'));
  birth.controller!.text = '02/01/1980';
  await tester.pump();
}

Future<GoRouter> _mount(
    WidgetTester tester, UserRole role, _ClientesAdapter adapter,
    {Size size = const Size(1440, 1100)}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'))
    ..httpClientAdapter = adapter;
  final router = GoRouter(initialLocation: '/clientes', routes: [
    GoRoute(
        path: '/clientes',
        builder: (_, __) => const Scaffold(body: ClientesPage())),
    GoRoute(
        path: '/clientes/nuevo',
        builder: (_, __) => const Scaffold(body: ClienteFormPage())),
    GoRoute(
        path: '/clientes/:id/editar',
        builder: (_, state) => Scaffold(
            body: ClienteFormPage(clienteId: state.pathParameters['id']))),
    GoRoute(
        path: '/clientes/:id',
        builder: (_, __) => const Scaffold(body: Text('Detalle de cliente'))),
  ]);
  await tester.pumpWidget(ProviderScope(overrides: [
    authControllerProvider.overrideWith((ref) => _Auth(role)),
    clientesRepositoryProvider
        .overrideWith((ref) => ClientesRepository(demoMode: false, dio: dio)),
  ], child: MaterialApp.router(theme: AppTheme.light, routerConfig: router)));
  await tester.pumpAndSettle();
  return router;
}

class _Auth extends AuthController {
  _Auth(UserRole role)
      : super(AuthRepository(Dio(), const TokenStorage(FlutterSecureStorage())),
            demoMode: true, demoRole: role) {
    state = AsyncData(AuthSessionModel(
        id: 'test-user',
        name: 'Usuario',
        email: 'user@example.test',
        role: role));
  }
}

class _ClientesAdapter implements HttpClientAdapter {
  final requests = <RequestOptions>[];
  var listRequests = 0;
  var rejectCreate = false;
  var rejectUpdate = false;
  var rejectDetail = false;
  Map<String, dynamic> detailOverrides = {};
  final records = <Map<String, dynamic>>[
    {
      'id': 'client-1',
      'nombre': 'Ana',
      'apellido_paterno': 'López',
      'pausado': false,
      'usuarios': {'nombre': 'Sara', 'apellido_paterno': 'Díaz'},
      'contratos': [
        {
          'servicios': {'nombre': 'APD'}
        },
        {
          'servicios': {'nombre': 'Modalidad 40'}
        }
      ],
    }
  ];

  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    requests.add(options);
    Object body;
    var status = 200;
    if (options.method == 'POST') {
      if (rejectCreate) {
        body = {
          'message': ['Dato inválido']
        };
        status = 400;
      } else {
        final input = Map<String, dynamic>.from(options.data as Map);
        body = {'id': 'client-2', ...input, 'pausado': false};
        records.add(Map<String, dynamic>.from(body as Map));
        status = 201;
      }
    } else if (options.method == 'PATCH') {
      if (rejectUpdate) {
        body = {'message': 'No se pudo guardar'};
        status = 400;
      } else {
        records.first.addAll(Map<String, dynamic>.from(options.data as Map));
        body = records.first;
      }
    } else if (options.path == '/clientes') {
      listRequests++;
      body = {
        'data': records,
        'pagination': {'totalPages': 1}
      };
    } else {
      if (rejectDetail) {
        body = {'message': 'Cliente no encontrado'};
        status = 404;
      } else {
        body = {...records.first, ...detailOverrides};
      }
    }
    return ResponseBody.fromString(jsonEncode(body), status, headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType]
    });
  }

  @override
  void close({bool force = false}) {}
}
