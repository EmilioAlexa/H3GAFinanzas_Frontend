import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/theme/app_theme.dart';
import '../../../../core/widgets/app_back_button.dart';
import '../../../../core/widgets/app_badge.dart';
import '../../../../core/widgets/app_notice.dart';
import '../../../../core/widgets/app_page_header.dart';
import '../../../../core/widgets/app_state_panel.dart';
import '../../../auth/auth.dart';
import '../../controllers/comisiones_controller.dart';
import '../../models/commission_concept_model.dart';
import '../../models/dispersion_receiver_model.dart';

class ReceptoresPage extends ConsumerWidget {
  const ReceptoresPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(authControllerProvider).valueOrNull;
    if (session == null || session.role == UserRole.asesor) {
      return const AppStatePanel(
        icon: Icons.lock_outline,
        title: 'Acceso restringido',
        message: 'Solo los perfiles administrativos gestionan receptores.',
      );
    }
    final async = ref.watch(comisionesControllerProvider(session.role));
    return async.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, stack) => AppStatePanel(
        icon: Icons.cloud_off_outlined,
        title: 'No se pudieron cargar los receptores',
        message: 'Inténtalo de nuevo.',
        action: TextButton(
          onPressed: () => ref
              .read(comisionesControllerProvider(session.role).notifier)
              .load(),
          child: const Text('Reintentar'),
        ),
      ),
      data: (state) {
        if (state == null) {
          return const AppStatePanel(
            icon: Icons.link_off,
            title: 'Receptores no disponibles',
            message: 'Se conectará en la etapa de integración de comisiones.',
          );
        }
        return ListView(
          padding: const EdgeInsets.all(AppTheme.space6),
          children: [
            AppBackButton(
              label: 'Volver a Comisiones',
              onPressed: () => context.go('/comisiones'),
            ),
            AppPageHeader(
              title: 'Receptores de dispersión',
              description: 'Personas disponibles para recibir dispersiones.',
              actions: [
                FilledButton.icon(
                  onPressed: () => _showCreate(context, ref, session.role),
                  icon: const Icon(Icons.person_add_alt_1),
                  label: const Text('Agregar receptor'),
                ),
              ],
            ),
            const AppNotice(
              text: 'Las personas internas se eligen del catálogo de usuarios. '
                  'Solo el receptor externo usa nombre libre.',
            ),
            const SizedBox(height: AppTheme.space4),
            for (final receiver in state.receivers)
              Card(
                child: ListTile(
                  leading: Icon(receiver.external
                      ? Icons.business_outlined
                      : Icons.person_outline),
                  title: Text(receiver.name),
                  subtitle: Text(
                    '${receiver.concept} · ${receiver.role ?? (receiver.external ? 'Externo' : 'Usuario')}',
                  ),
                  trailing: Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      AppBadge(
                        label: receiver.active ? 'Activo' : 'Inactivo',
                        tone: receiver.active
                            ? AppBadgeTone.success
                            : AppBadgeTone.neutral,
                      ),
                      if (receiver.active)
                        IconButton(
                          tooltip: 'Desactivar ${receiver.name}',
                          color: AppTheme.danger,
                          icon: const Icon(Icons.person_off_outlined),
                          onPressed: () => _deactivate(
                            context,
                            ref,
                            session.role,
                            receiver,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  Future<void> _deactivate(
    BuildContext context,
    WidgetRef ref,
    UserRole role,
    DispersionReceiverModel receiver,
  ) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Desactivar receptor'),
        content: Text('¿Esta seguro de desactivar a ${receiver.name}?\n'
            'No se podrá desactivar si tiene dispersiones enlazadas.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            style: FilledButton.styleFrom(backgroundColor: AppTheme.danger),
            child: const Text('Desactivar'),
          ),
        ],
      ),
    );
    if (confirm != true) return;
    try {
      await ref
          .read(comisionesControllerProvider(role).notifier)
          .deactivateReceiverDemo(receiver.id);
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(error.toString())),
        );
      }
    }
  }

  Future<void> _showCreate(
    BuildContext context,
    WidgetRef ref,
    UserRole role,
  ) async {
    final created = await showDialog<bool>(
      context: context,
      builder: (context) => _CreateReceiverDialog(role: role),
    );
    if (created == true && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Receptor agregado.')),
      );
    }
  }
}

class _CreateReceiverDialog extends ConsumerStatefulWidget {
  const _CreateReceiverDialog({required this.role});
  final UserRole role;

  @override
  ConsumerState<_CreateReceiverDialog> createState() =>
      _CreateReceiverDialogState();
}

class _CreateReceiverDialogState extends ConsumerState<_CreateReceiverDialog> {
  int? _conceptId;
  String? _userId;
  final _name = TextEditingController();
  String? _error;
  bool _saving = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final concept = ref
        .read(comisionesControllerProvider(widget.role).notifier)
        .concepts
        .where((item) => item.id == _conceptId);
    final selectedConcept = concept.isEmpty ? null : concept.first;
    final controller =
        ref.read(comisionesControllerProvider(widget.role).notifier);
    final users = selectedConcept?.name == 'Asesor'
        ? controller.eligibleAdvisorUsers
        : <DispersionReceiverModel>[];
    final creatableConcepts = controller.concepts
        .where((item) =>
            item.name == 'Asesor' ||
            const {'Director', 'Gerente', 'Bróker', 'Broker', 'Otro'}
                .contains(item.name))
        .toList(growable: false);
    return AlertDialog(
      title: const Text('Agregar receptor'),
      content: SizedBox(
        width: 420,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          DropdownButtonFormField<int>(
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Concepto'),
            items: creatableConcepts
                .map((item) =>
                    DropdownMenuItem(value: item.id, child: Text(item.name)))
                .toList(),
            onChanged: (value) => setState(() {
              _conceptId = value;
              _userId = null;
              _error = null;
            }),
          ),
          const SizedBox(height: AppTheme.space3),
          if (selectedConcept != null && selectedConcept.name != 'Asesor')
            TextField(
              controller: _name,
              onChanged: (_) => setState(() {}),
              maxLength: 150,
              decoration: const InputDecoration(labelText: 'Nombre externo'),
            )
          else
            DropdownButtonFormField<String>(
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Usuario activo'),
              items: users
                  .where((item) => item.userId != null)
                  .map((item) => DropdownMenuItem(
                        value: item.userId,
                        child: Text('${item.name} · ${item.role ?? 'Usuario'}'),
                      ))
                  .toList(),
              onChanged: (value) => setState(() => _userId = value),
            ),
          if (_error != null) ...[
            const SizedBox(height: AppTheme.space2),
            Text(_error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ],
        ]),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context, false),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: !_saving && _canSave(selectedConcept) ? _save : null,
          child: const Text('Agregar'),
        ),
      ],
    );
  }

  Future<void> _save() async {
    if (_saving) return;
    if (_conceptId == null) {
      setState(() => _error = 'Selecciona un concepto.');
      return;
    }
    final concept = ref
        .read(comisionesControllerProvider(widget.role).notifier)
        .concepts
        .firstWhere((item) => item.id == _conceptId);
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref
          .read(comisionesControllerProvider(widget.role).notifier)
          .createReceiverDemo(
            conceptId: _conceptId!,
            userId: concept.name == 'Asesor' ? _userId : null,
            externalName: concept.name == 'Asesor' ? null : _name.text.trim(),
          );
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = error.toString();
        });
      }
    }
  }

  bool _canSave(CommissionConceptModel? concept) =>
      concept != null &&
      (concept.name == 'Asesor'
          ? _userId != null
          : _name.text.trim().isNotEmpty);
}
