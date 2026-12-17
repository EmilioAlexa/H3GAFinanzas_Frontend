import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:h3ga_finanzas/modules/usuarios/repositories/usuarios_repository.dart';
import 'package:h3ga_finanzas/modules/usuarios/repositories/usuarios_repository_exception.dart';

void main() {
  test('real list maps public API user and nested role fields', () async {
    final dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'))
      ..httpClientAdapter = _UsersAdapter();
    final repository = UsuariosRepository(dio: dio);

    final users = await repository.load();
    expect(users, hasLength(1));
    expect(users.single.id, 'user-1');
    expect(users.single.rolId, '7');
    expect(users.single.rolNombre, 'Administrador');
    expect(users.single.activo, isTrue);
  });

  test('real assignable role list excludes auxiliary roles', () async {
    final dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'))
      ..httpClientAdapter = _RolesAdapter();
    final roles = await UsuariosRepository(dio: dio).loadRoles();
    expect(roles.map((role) => role.nombre), {
      'Administrador',
      'Administrador Financiero',
      'Asesor',
    });
    expect(roles, hasLength(3));
  });

  test('demo list has users in all three backend roles and both states', () {
    final users = UsuariosRepository().listDemo();

    expect(users.map((user) => user.rolNombre).toSet(), {
      'Administrador',
      'Administrador Financiero',
      'Asesor',
    });
    expect(users.any((user) => user.activo), isTrue);
    expect(users.any((user) => !user.activo), isTrue);
  });

  test('create rejects duplicate email regardless of case', () async {
    final repository = UsuariosRepository();

    await expectLater(
      repository.createDemo(
        nombre: 'Otro',
        apellidoPaterno: 'Usuario',
        apellidoMaterno: null,
        correo: 'LUCIA.MENDEZ@H3GA.LOCAL',
        rolId: UsuariosRepository.roles.last.id,
        contrasena: 'demopass123',
      ),
      throwsA(isA<UsuariosRepositoryException>()),
    );
  });

  test('create and status change only update the in-memory demo repository',
      () async {
    final repository = UsuariosRepository();
    final created = await repository.createDemo(
      nombre: 'Eva',
      apellidoPaterno: 'Prueba',
      apellidoMaterno: null,
      correo: 'eva@example.test',
      rolId: UsuariosRepository.roles.last.id,
      contrasena: 'demopass123',
    );

    expect(created.activo, isTrue);
    expect(repository.listDemo(), contains(created));
    expect(
        (await repository.changeStatusDemo(created.id, false)).activo, isFalse);
  });

  test('delete maps dependency conflict to a clear business message', () async {
    final dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'))
      ..httpClientAdapter = _DeleteAdapter(
        409,
        '{"message":"No se puede eliminar este usuario porque tiene registros asociados."}',
      );

    await expectLater(
      UsuariosRepository(dio: dio).delete('suspended-user'),
      throwsA(isA<UsuariosRepositoryException>().having(
        (error) => error.message,
        'message',
        'No se puede eliminar este usuario porque tiene clientes, contratos, pagos u otros registros asociados. Puedes mantener su cuenta suspendida para conservar la información.',
      )),
    );
  });

  test('delete never exposes Cannot DELETE or Dio technical text', () async {
    final dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'))
      ..httpClientAdapter = _DeleteAdapter(
        404,
        'Cannot DELETE /api/usuarios/suspended-user',
        contentType: 'text/plain',
      );

    await expectLater(
      UsuariosRepository(dio: dio).delete('suspended-user'),
      throwsA(isA<UsuariosRepositoryException>().having(
        (error) => error.message,
        'message',
        'No se pudo eliminar el usuario en este momento. Inténtalo de nuevo más tarde.',
      )),
    );
  });

  test('delete distinguishes forbidden and already missing users', () async {
    final forbidden = Dio(BaseOptions(baseUrl: 'https://api.example.test'))
      ..httpClientAdapter = _DeleteAdapter(403, '{"message":"Forbidden"}');
    final missing = Dio(BaseOptions(baseUrl: 'https://api.example.test'))
      ..httpClientAdapter = _DeleteAdapter(
          404, '{"message":"Usuario no encontrado"}');

    await expectLater(
      UsuariosRepository(dio: forbidden).delete('user'),
      throwsA(isA<UsuariosRepositoryException>().having(
        (error) => error.message,
        'message',
        'No tienes permisos para eliminar usuarios.',
      )),
    );
    await expectLater(
      UsuariosRepository(dio: missing).delete('user'),
      throwsA(isA<UsuariosRepositoryException>().having(
        (error) => error.message,
        'message',
        'El usuario ya no existe o ya fue eliminado.',
      )),
    );
  });
}

class _UsersAdapter implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    return ResponseBody.fromString(
      '[{"id":"user-1","rol_id":7,"nombre":"Ana",'
      '"apellido_paterno":"López","apellido_materno":null,'
      '"correo_electronico":"ana@example.test","activo":true,'
      '"fecha_creacion":"2026-01-01T00:00:00.000Z",'
      '"roles":{"id":7,"nombre":"Administrador"}}]',
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType]
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

class _RolesAdapter implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    return ResponseBody.fromString(
      '[{"id":1,"nombre":"Administrador"},'
      '{"id":2,"nombre":"Administrador Financiero"},'
      '{"id":3,"nombre":"Asesor"},'
      '{"id":4,"nombre":"auxiliar administrativo"}]',
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType]
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

class _DeleteAdapter implements HttpClientAdapter {
  _DeleteAdapter(this.statusCode, this.body,
      {this.contentType = Headers.jsonContentType});

  final int statusCode;
  final String body;
  final String contentType;

  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    expect(options.method, 'DELETE');
    expect(options.path, startsWith('/usuarios/'));
    return ResponseBody.fromString(body, statusCode, headers: {
      Headers.contentTypeHeader: [contentType]
    });
  }

  @override
  void close({bool force = false}) {}
}
