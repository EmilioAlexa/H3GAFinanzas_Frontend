import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/config/env.dart';
import '../../../core/network/api_client.dart';
import '../models/usuario_model.dart';
import '../repositories/usuarios_repository.dart';

final usuariosDemoModeProvider = Provider<bool>((ref) => AppEnv.demoMode);

final usuariosRepositoryProvider = Provider<UsuariosRepository>(
  (ref) => UsuariosRepository(dio: ref.watch(apiClientProvider)),
);

final usuariosControllerProvider =
    StateNotifierProvider<UsuariosController, AsyncValue<List<UsuarioModel>>>(
        (ref) {
  return UsuariosController(
    ref.watch(usuariosRepositoryProvider),
    demoMode: ref.watch(usuariosDemoModeProvider),
  );
});

class UsuariosController extends StateNotifier<AsyncValue<List<UsuarioModel>>> {
  UsuariosController(this._repository, {required this.demoMode})
      : super(const AsyncLoading()) {
    if (demoMode) {
      loadDemo();
    } else {
      unawaited(load());
    }
  }

  final UsuariosRepository _repository;
  final bool demoMode;

  Future<void> load() async {
    state = const AsyncLoading();
    try {
      state = AsyncData(await _repository.load());
    } catch (error, stackTrace) {
      state = AsyncError(error, stackTrace);
    }
  }

  void loadDemo() => state = AsyncData(_repository.listDemo());

  Future<UsuarioModel> createDemo({
    required String nombre,
    required String apellidoPaterno,
    required String? apellidoMaterno,
    required String correo,
    required String rolId,
    required String contrasena,
  }) async {
    if (!demoMode) {
      final created = await _repository.create(
        nombre: nombre,
        apellidoPaterno: apellidoPaterno,
        apellidoMaterno: apellidoMaterno,
        correo: correo,
        rolId: rolId,
        contrasena: contrasena,
      );
      await load();
      return created;
    }
    final created = await _repository.createDemo(
      nombre: nombre,
      apellidoPaterno: apellidoPaterno,
      apellidoMaterno: apellidoMaterno,
      correo: correo,
      rolId: rolId,
      contrasena: contrasena,
    );
    loadDemo();
    return created;
  }

  Future<UsuarioModel> updateDemo(
    String id, {
    required String nombre,
    required String apellidoPaterno,
    required String? apellidoMaterno,
    required String correo,
  }) async {
    if (!demoMode) {
      final updated = await _repository.update(id,
          nombre: nombre,
          apellidoPaterno: apellidoPaterno,
          apellidoMaterno: apellidoMaterno,
          correo: correo);
      await load();
      return updated;
    }
    final updated = await _repository.updateDemo(
      id,
      nombre: nombre,
      apellidoPaterno: apellidoPaterno,
      apellidoMaterno: apellidoMaterno,
      correo: correo,
    );
    loadDemo();
    return updated;
  }

  Future<UsuarioModel> changeRoleDemo(String id, String roleId) async {
    if (!demoMode) {
      final updated = await _repository.changeRole(id, roleId);
      await load();
      return updated;
    }
    final updated = await _repository.changeRoleDemo(id, roleId);
    loadDemo();
    return updated;
  }

  Future<UsuarioModel> changeStatusDemo(String id, bool active) async {
    if (!demoMode) {
      final updated = await _repository.changeStatus(id, active);
      await load();
      return updated;
    }
    final updated = await _repository.changeStatusDemo(id, active);
    loadDemo();
    return updated;
  }

  Future<void> deleteDemo(String id) async {
    if (!demoMode) {
      await _repository.delete(id);
      await load();
      return;
    }
    await _repository.deleteDemo(id);
    loadDemo();
  }
}
