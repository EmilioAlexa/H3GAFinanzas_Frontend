import 'package:dio/dio.dart';

import '../models/usuario_model.dart';
import 'usuarios_repository_exception.dart';

class UsuariosRepository {
  UsuariosRepository({List<UsuarioModel>? initialUsers, Dio? dio})
      : _users = List.of(initialUsers ?? demoUsers),
        _dio = dio;

  final List<UsuarioModel> _users;
  final Dio? _dio;

  Future<List<({String id, String nombre})>> loadRoles() async {
    final response = await _dio!.get<List<dynamic>>('/roles');
    final records = response.data;
    if (records == null) {
      throw const FormatException('El catálogo de roles está vacío.');
    }
    final result = <String, ({String id, String nombre})>{};
    for (final record in records) {
      if (record is! Map ||
          record['id'] is! int ||
          record['nombre'] is! String) {
        throw const FormatException('El catálogo de roles no es válido.');
      }
      final id = record['id'].toString();
      result[id] = (id: id, nombre: record['nombre'] as String);
    }
    const assignable = {
      'administrador',
      'administrador financiero',
      'asesor',
    };
    return List.unmodifiable(result.values.where(
      (role) => assignable.contains(role.nombre.trim().toLowerCase()),
    ));
  }

  Future<UsuarioModel> update(
    String id, {
    required String nombre,
    required String apellidoPaterno,
    required String? apellidoMaterno,
    required String correo,
  }) async {
    final response =
        await _dio!.patch<Map<String, dynamic>>('/usuarios/$id', data: {
      'nombre': nombre.trim(),
      'apellido_paterno': apellidoPaterno.trim(),
      'apellido_materno': _optional(apellidoMaterno),
      'correo_electronico': correo.trim(),
    });
    return UsuarioModel.fromApi(response.data!);
  }

  Future<UsuarioModel> create({
    required String nombre,
    required String apellidoPaterno,
    required String? apellidoMaterno,
    required String correo,
    required String rolId,
    required String contrasena,
  }) async {
    final response = await _dio!.post<Map<String, dynamic>>('/usuarios', data: {
      'nombre': nombre.trim(),
      'apellido_paterno': apellidoPaterno.trim(),
      'apellido_materno': _optional(apellidoMaterno),
      'correo_electronico': correo.trim(),
      'rol_id': int.parse(rolId),
      'contrasena': contrasena,
    });
    return UsuarioModel.fromApi(response.data!);
  }

  Future<UsuarioModel> changeRole(String id, String roleId) async {
    final response = await _dio!.patch<Map<String, dynamic>>(
        '/usuarios/$id/rol',
        data: {'rol_id': int.parse(roleId)});
    return UsuarioModel.fromApi(response.data!);
  }

  Future<UsuarioModel> changeStatus(String id, bool active) async {
    try {
      final response = await _dio!.patch<Map<String, dynamic>>(
        '/usuarios/$id/estado',
        data: {'activo': active},
      );
      return UsuarioModel.fromApi(response.data!);
    } on DioException catch (error) {
      throw _apiException(
          error, 'No se pudo actualizar el estado del usuario.');
    }
  }

  Future<void> delete(String id) async {
    try {
      await _dio!.delete<void>('/usuarios/$id');
    } on DioException catch (error) {
      throw UsuariosRepositoryException(_deleteErrorMessage(error));
    }
  }

  String _deleteErrorMessage(DioException error) {
    final status = error.response?.statusCode;
    final data = error.response?.data;
    final serverMessage = data is Map && data['message'] is String
        ? (data['message'] as String).trim()
        : '';

    if (status == 409 && serverMessage.contains('registros asociados')) {
      return 'No se puede eliminar este usuario porque tiene clientes, contratos, pagos u otros registros asociados. Puedes mantener su cuenta suspendida para conservar la información.';
    }
    if (status == 403) {
      return 'No tienes permisos para eliminar usuarios.';
    }
    if (status == 404 && !serverMessage.startsWith('Cannot DELETE')) {
      return 'El usuario ya no existe o ya fue eliminado.';
    }

    // No exponer texto de rutas inexistentes, Dio, SQL ni excepciones internas.
    return 'No se pudo eliminar el usuario en este momento. Inténtalo de nuevo más tarde.';
  }

  UsuariosRepositoryException _apiException(
    DioException error,
    String fallback,
  ) {
    final data = error.response?.data;
    final message = data is Map && data['message'] is String
        ? data['message'] as String
        : fallback;
    return UsuariosRepositoryException(message);
  }

  Future<List<UsuarioModel>> load() async {
    final response = await _dio!.get<List<dynamic>>('/usuarios');
    final records = response.data;
    if (records == null) {
      throw const FormatException('La respuesta de usuarios está vacía.');
    }
    return List.unmodifiable(records
        .whereType<Map<Object?, Object?>>()
        .map((record) => UsuarioModel.fromApi(
              record.map((key, value) => MapEntry(key.toString(), value)),
            ))
        .toList());
  }

  static const roles = <({String id, String nombre})>[
    (id: 'demo-role-admin', nombre: 'Administrador'),
    (id: 'demo-role-finanzas', nombre: 'Administrador Financiero'),
    (id: 'demo-role-asesor', nombre: 'Asesor'),
  ];

  List<UsuarioModel> listDemo() => List.unmodifiable(_users);

  Future<UsuarioModel> createDemo({
    required String nombre,
    required String apellidoPaterno,
    required String? apellidoMaterno,
    required String correo,
    required String rolId,
    required String contrasena,
  }) async {
    if (_users
        .any((user) => user.correo.toLowerCase() == correo.toLowerCase())) {
      throw const UsuariosRepositoryException('Ese correo ya está registrado.');
    }
    if (contrasena.length < 8) {
      throw const UsuariosRepositoryException(
        'La contraseña debe tener al menos 8 caracteres.',
      );
    }
    final role = roles.where((item) => item.id == rolId).firstOrNull;
    if (role == null) {
      throw const UsuariosRepositoryException('Selecciona un rol válido.');
    }
    final user = UsuarioModel(
      id: 'demo-user-${DateTime.now().microsecondsSinceEpoch}',
      nombre: nombre.trim(),
      apellidoPaterno: apellidoPaterno.trim(),
      apellidoMaterno: _optional(apellidoMaterno),
      correo: correo.trim(),
      rolId: role.id,
      rolNombre: role.nombre,
      activo: true,
      fechaCreacion: DateTime.now(),
      ultimoAccesoDemo: 'Sin accesos',
    );
    _users.insert(0, user);
    return user;
  }

  Future<UsuarioModel> updateDemo(
    String id, {
    required String nombre,
    required String apellidoPaterno,
    required String? apellidoMaterno,
    required String correo,
  }) async {
    final index = _users.indexWhere((user) => user.id == id);
    if (index < 0) {
      throw const UsuariosRepositoryException('Usuario no encontrado.');
    }
    if (_users.any((user) =>
        user.id != id && user.correo.toLowerCase() == correo.toLowerCase())) {
      throw const UsuariosRepositoryException('Ese correo ya está registrado.');
    }
    final updated = _users[index].copyWith(
      nombre: nombre.trim(),
      apellidoPaterno: apellidoPaterno.trim(),
      apellidoMaterno: _optional(apellidoMaterno),
      correo: correo.trim(),
    );
    _users[index] = updated;
    return updated;
  }

  Future<UsuarioModel> changeRoleDemo(String id, String rolId) async {
    final role = roles.where((item) => item.id == rolId).firstOrNull;
    final index = _users.indexWhere((user) => user.id == id);
    if (index < 0 || role == null) {
      throw const UsuariosRepositoryException('Usuario o rol no válido.');
    }
    _users[index] =
        _users[index].copyWith(rolId: role.id, rolNombre: role.nombre);
    return _users[index];
  }

  Future<UsuarioModel> changeStatusDemo(String id, bool active) async {
    final index = _users.indexWhere((user) => user.id == id);
    if (index < 0) {
      throw const UsuariosRepositoryException('Usuario no encontrado.');
    }
    _users[index] = _users[index].copyWith(activo: active);
    return _users[index];
  }

  Future<void> deleteDemo(String id) async {
    final index = _users.indexWhere((user) => user.id == id);
    if (index < 0) {
      throw const UsuariosRepositoryException('Usuario no encontrado.');
    }
    if (_users[index].activo) {
      throw const UsuariosRepositoryException(
        'Solo puedes eliminar usuarios suspendidos.',
      );
    }
    _users.removeAt(index);
  }

  static String? _optional(String? value) =>
      value == null || value.trim().isEmpty ? null : value.trim();

  static final demoUsers = <UsuarioModel>[
    UsuarioModel(
        id: 'demo-user-1',
        nombre: 'Lucía',
        apellidoPaterno: 'Méndez',
        apellidoMaterno: 'Soto',
        correo: 'lucia.mendez@h3ga.local',
        rolId: 'demo-role-admin',
        rolNombre: 'Administrador',
        activo: true,
        fechaCreacion: DateTime(2026, 1, 14),
        ultimoAccesoDemo: 'Hoy · 09:42'),
    UsuarioModel(
        id: 'demo-user-2',
        nombre: 'Joyce',
        apellidoPaterno: 'Mabel',
        correo: 'joyce.mabel@h3ga.local',
        rolId: 'demo-role-finanzas',
        rolNombre: 'Administrador Financiero',
        activo: true,
        fechaCreacion: DateTime(2026, 2, 10),
        ultimoAccesoDemo: 'Hoy · 08:15'),
    UsuarioModel(
        id: 'demo-user-3',
        nombre: 'Daniela',
        apellidoPaterno: 'Cruz',
        correo: 'daniela.cruz@h3ga.local',
        rolId: 'demo-role-asesor',
        rolNombre: 'Asesor',
        activo: true,
        fechaCreacion: DateTime(2026, 3, 2),
        ultimoAccesoDemo: 'Ayer · 18:26'),
    UsuarioModel(
        id: 'demo-user-4',
        nombre: 'Jorge',
        apellidoPaterno: 'Silva',
        correo: 'jorge.silva@h3ga.local',
        rolId: 'demo-role-asesor',
        rolNombre: 'Asesor',
        activo: true,
        fechaCreacion: DateTime(2026, 3, 18),
        ultimoAccesoDemo: 'Sin accesos'),
    UsuarioModel(
        id: 'demo-user-5',
        nombre: 'Mónica',
        apellidoPaterno: 'Ruiz',
        correo: 'monica.ruiz@h3ga.local',
        rolId: 'demo-role-asesor',
        rolNombre: 'Asesor',
        activo: false,
        fechaCreacion: DateTime(2026, 4, 6),
        ultimoAccesoDemo: '12 may. · 16:04'),
    UsuarioModel(
        id: 'demo-user-6',
        nombre: 'Ricardo',
        apellidoPaterno: 'Treviño',
        correo: 'ricardo.trevino@h3ga.local',
        rolId: 'demo-role-asesor',
        rolNombre: 'Asesor',
        activo: true,
        fechaCreacion: DateTime(2026, 5, 1),
        ultimoAccesoDemo: 'Hoy · 07:58'),
    UsuarioModel(
        id: 'demo-user-7',
        nombre: 'Paola',
        apellidoPaterno: 'Garza',
        correo: 'paola.garza@h3ga.local',
        rolId: 'demo-role-asesor',
        rolNombre: 'Asesor',
        activo: true,
        fechaCreacion: DateTime(2026, 5, 12),
        ultimoAccesoDemo: 'Ayer · 19:10'),
  ];
}
