import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/config/env.dart';
import '../../../core/network/finanzas_api.dart';
import '../models/prenomina_model.dart';
import '../repositories/prenomina_repository.dart';

final prenominaRepositoryProvider = Provider<PrenominaRepository>(
    (ref) => PrenominaRepository(api: ref.watch(finanzasApiProvider)));

final prenominaControllerProvider = StateNotifierProvider<PrenominaController,
    AsyncValue<List<PrenominaModel>?>>(
  (ref) => PrenominaController(
    ref.watch(prenominaRepositoryProvider),
    demoMode: AppEnv.demoMode,
  ),
);

class PrenominaController
    extends StateNotifier<AsyncValue<List<PrenominaModel>?>> {
  PrenominaController(this._repository, {required this.demoMode})
      : super(const AsyncLoading()) {
    unawaited(load());
  }

  final PrenominaRepository _repository;
  final bool demoMode;

  Future<void> load() async {
    state = const AsyncLoading();
    try {
      state = AsyncData(
          demoMode ? _repository.listDemo() : await _repository.loadReal());
    } catch (error, stackTrace) {
      state = AsyncError(error, stackTrace);
    }
  }

  List<PrenominaModel> forCut(String cutId) =>
      _repository.recipientsForCut(cutId);

  PrenominaModel? find(String id) => demoMode ? _repository.findDemo(id) : null;

  void generateDemo(String cutId) {
    if (!demoMode) {
      throw StateError('La generación demo no está habilitada.');
    }
    _repository.generateDemo(cutId);
    state = AsyncData(_repository.listDemo());
  }

  Future<void> generate(String cutId, String? observations) async {
    if (demoMode) throw StateError('La generación real no está habilitada en modo demo.');
    await _repository.generate(cutId, observations);
    await _reloadAfterMutation();
  }

  Future<void> markGenerated(String payrollId) async {
    if (demoMode) throw StateError('La transición real no está habilitada en modo demo.');
    await _repository.markGenerated(payrollId);
    await _reloadAfterMutation();
  }

  Future<void> cancel(String payrollId) async {
    if (demoMode) throw StateError('La transición real no está habilitada en modo demo.');
    await _repository.cancel(payrollId);
    await _reloadAfterMutation();
  }

  Future<void> reactivate(String payrollId) async {
    if (demoMode) throw StateError('La transición real no está habilitada en modo demo.');
    await _repository.reactivate(payrollId);
    await _reloadAfterMutation();
  }

  Future<void> updateObservations(
    String payrollId, {
    required String? observations,
    required String? expectedObservations,
  }) async {
    if (demoMode) throw StateError('La edición real no está habilitada en modo demo.');
    await _repository.updateObservations(
      payrollId,
      observations: observations,
      expectedObservations: expectedObservations,
    );
    await _reloadAfterMutation();
  }

  Future<void> _reloadAfterMutation() async {
    await load();
    final error = state.hasError ? state.error : null;
    if (error != null) throw error;
  }
}
