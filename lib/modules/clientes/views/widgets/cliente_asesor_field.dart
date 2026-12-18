import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/cliente_model.dart';
import '../../repositories/clientes_repository.dart';

final _activeAdvisorsProvider = FutureProvider.autoDispose<List<ClienteAsesor>>(
  (ref) => ref.watch(clientesRepositoryProvider).loadActiveAdvisors(),
);

class ClienteAsesorField extends ConsumerWidget {
  const ClienteAsesorField({
    required this.initialId,
    required this.currentName,
    required this.onChanged,
    this.blocked = false,
    this.contractsUnknown = false,
    this.busy = false,
    this.label = 'Asesor',
    super.key,
  });

  final String? initialId;
  final String? currentName;
  final ValueChanged<String?> onChanged;
  final bool blocked;
  final bool contractsUnknown;
  final bool busy;
  final String label;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final advisors =
        blocked || contractsUnknown ? null : ref.watch(_activeAdvisorsProvider);
    if (!blocked && !contractsUnknown) {
      ref.listen(_activeAdvisorsProvider, (previous, next) {
        if (next.hasError && previous?.hasError != true && context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
                content: Text('No se pudieron cargar los asesores.')),
          );
        }
      });
    }
    final enabled = !busy && advisors?.hasValue == true;
    final options = <String, String>{
      '': 'Sin asesor asignado',
      for (final advisor in advisors?.valueOrNull ?? const <ClienteAsesor>[])
        advisor.id: advisor.nombre,
    };
    if (initialId case final id?) {
      options.putIfAbsent(id, () => currentName ?? 'Asesor actual');
    }
    final help = blocked
        ? 'El asesor no puede modificarse porque este cliente ya tiene contratos asociados'
        : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        DropdownButtonFormField<String>(
          initialValue: initialId ?? '',
          isExpanded: true,
          decoration: InputDecoration(
              labelText: label, helperText: help, helperMaxLines: 3),
          items: [
            for (final option in options.entries)
              DropdownMenuItem(
                value: option.key,
                child: Text(option.value, overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: enabled
              ? (id) => onChanged(id == null || id.isEmpty ? null : id)
              : null,
        ),
      ],
    );
  }
}
