import 'package:flutter_test/flutter_test.dart';
import 'package:h3ga_finanzas/modules/auth/models/user_role_model.dart';
import 'package:h3ga_finanzas/modules/comisiones/repositories/comisiones_repository.dart';

void main() {
  for (final role in [
    UserRole.administrador,
    UserRole.administradorFinanciero
  ]) {
    test('demo lifecycle preserves UUID and financial fixtures for $role',
        () async {
      final repository = ComisionesRepository();
      final before = repository.loadPayments(role, demoMode: true)!;
      final concept = repository.concepts.firstWhere((c) => c.name == 'Bróker');
      final receiver = repository.createReceiverDemo(
          conceptId: concept.id,
          userId: null,
          externalName: 'Destinatario sintético',
          role: role);
      await repository.editReceiver(receiver.id, 'Nombre corregido', role,
          demoMode: true);
      expect(
          repository
              .activeReceiversFor(concept.id)
              .singleWhere((r) => r.id == receiver.id)
              .name,
          'Nombre corregido');
      await expectLater(
          repository.deleteReceiver(receiver.id, role, demoMode: true),
          throwsStateError);
      repository.deactivateReceiverDemo(receiver.id, role);
      await repository.reactivateReceiver(receiver.id, role, demoMode: true);
      expect(
          repository
              .activeReceiversFor(concept.id)
              .any((r) => r.id == receiver.id),
          isTrue);
      repository.deactivateReceiverDemo(receiver.id, role);
      await repository.deleteReceiver(receiver.id, role, demoMode: true);
      expect(
          repository
              .loadReceivers(role, demoMode: true)!
              .any((r) => r.id == receiver.id),
          isFalse);
      expect(repository.loadPayments(role, demoMode: true), before);
      await expectLater(
          repository.deleteReceiver(receiver.id, role, demoMode: true),
          throwsStateError);
    });
  }

  test('demo advisor cannot use any receiver lifecycle operation', () async {
    final repository = ComisionesRepository();
    await expectLater(
        repository.editReceiver('id', 'Nombre', UserRole.asesor,
            demoMode: true),
        throwsStateError);
    await expectLater(
        repository.reactivateReceiver('id', UserRole.asesor, demoMode: true),
        throwsStateError);
    await expectLater(
        repository.deleteReceiver('id', UserRole.asesor, demoMode: true),
        throwsStateError);
  });

  test('demo references block editing/deleting and unsafe reactivation',
      () async {
    final repository = ComisionesRepository();
    const role = UserRole.administrador;
    final payment = repository.loadPayments(role, demoMode: true)!.first;
    final receiverId = payment.configuration
        .firstWhere((line) => line.receiverId.isNotEmpty)
        .receiverId;
    await expectLater(
        repository.editReceiver(receiverId, 'No debe cambiar', role,
            demoMode: true),
        throwsStateError);
    repository.deactivateReceiverDemo(receiverId, role);
    await expectLater(
        repository.deleteReceiver(receiverId, role, demoMode: true),
        throwsStateError);
    await expectLater(
        repository.reactivateReceiver(receiverId, role, demoMode: true),
        throwsStateError);
    expect(repository.loadPayments(role, demoMode: true)!.first, same(payment));
  });
}
