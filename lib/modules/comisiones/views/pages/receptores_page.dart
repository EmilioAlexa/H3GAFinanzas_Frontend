import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/theme/app_theme.dart';
import '../../../../core/network/api_error_model.dart';
import '../../../../core/widgets/app_back_button.dart';
import '../../../../core/widgets/app_badge.dart';
import '../../../../core/widgets/app_notice.dart';
import '../../../../core/widgets/app_page_header.dart';
import '../../../../core/widgets/app_state_panel.dart';
import '../../../auth/auth.dart';
import '../../../clientes/models/cliente_model.dart';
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
                child: LayoutBuilder(builder: (context, constraints) {
                  final actions =
                      _receiverActions(context, ref, session.role, receiver);
                  final description = Text(
                    '${receiver.concept} · ${receiver.role ?? (receiver.external ? 'Externo' : 'Usuario')}',
                  );
                  return ListTile(
                    leading: Icon(receiver.external
                        ? Icons.business_outlined
                        : Icons.person_outline),
                    title: Text(receiver.name),
                    subtitle: constraints.maxWidth < 480
                        ? Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [description, actions])
                        : description,
                    trailing: constraints.maxWidth < 480 ? null : actions,
                  );
                }),
              ),
          ],
        );
      },
    );
  }

  Widget _receiverActions(BuildContext context, WidgetRef ref, UserRole role,
          DispersionReceiverModel receiver) =>
      Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          AppBadge(
              label: receiver.active ? 'Activo' : 'Inactivo',
              tone: receiver.active
                  ? AppBadgeTone.success
                  : AppBadgeTone.neutral),
          if (receiver.active) ...[
            IconButton(
                tooltip: 'Editar ${receiver.name}',
                icon: const Icon(Icons.edit_outlined),
                onPressed: () =>
                    _showCreate(context, ref, role, receiver: receiver)),
            IconButton(
                tooltip: 'Desactivar ${receiver.name}',
                color: AppTheme.danger,
                icon: const Icon(Icons.person_off_outlined),
                onPressed: () => _confirmAction(
                    context, role, receiver, _ReceiverAction.deactivate)),
          ] else ...[
            IconButton(
                tooltip: 'Reactivar ${receiver.name}',
                icon: const Icon(Icons.person_add_alt_1),
                onPressed: () => _confirmAction(
                    context, role, receiver, _ReceiverAction.reactivate)),
            IconButton(
                tooltip: 'Eliminar definitivamente ${receiver.name}',
                color: AppTheme.danger,
                icon: const Icon(Icons.delete_outline),
                onPressed: () => _confirmAction(
                    context, role, receiver, _ReceiverAction.delete)),
          ],
        ],
      );

  Future<void> _confirmAction(BuildContext context, UserRole role,
      DispersionReceiverModel receiver, _ReceiverAction action) async {
    final success = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) =>
          _ReceiverActionDialog(role: role, receiver: receiver, action: action),
    );
    if (success == true && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(switch (action) {
        _ReceiverAction.deactivate => 'Receptor desactivado.',
        _ReceiverAction.reactivate => 'Receptor reactivado.',
        _ReceiverAction.delete => 'Receptor eliminado definitivamente.',
      })));
    }
  }

  Future<void> _showCreate(
    BuildContext context,
    WidgetRef ref,
    UserRole role, {
    DispersionReceiverModel? receiver,
  }) async {
    final created = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) =>
          _CreateReceiverDialog(role: role, receiver: receiver),
    );
    if (created == true && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text(receiver == null
                ? 'Receptor agregado.'
                : 'Receptor actualizado.')),
      );
    }
  }
}

class _CreateReceiverDialog extends ConsumerStatefulWidget {
  const _CreateReceiverDialog({required this.role, this.receiver});
  final UserRole role;
  final DispersionReceiverModel? receiver;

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
  AsyncValue<List<ClienteAsesor>>? _advisorCatalog;

  @override
  void initState() {
    super.initState();
    _conceptId = widget.receiver?.conceptId;
    _name.text = widget.receiver?.name ?? '';
  }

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
    final selectingAdvisor = selectedConcept?.name == 'Asesor';
    final advisorCatalog = selectingAdvisor ? _advisorCatalog : null;
    final users = advisorCatalog?.valueOrNull ?? const <ClienteAsesor>[];
    final creatableConcepts = controller.concepts
        .where((item) =>
            item.name == 'Asesor' ||
            const {'Director', 'Gerente', 'Bróker', 'Broker', 'Otro'}
                .contains(item.name))
        .toList(growable: false);
    final editing = widget.receiver != null;
    final linked = editing && !widget.receiver!.external;
    return PopScope(
        canPop: !_saving,
        child: AlertDialog(
          title: Text(editing ? 'Editar receptor' : 'Agregar receptor'),
          scrollable: true,
          content: SizedBox(
            width: 420,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              if (editing)
                TextFormField(
                    initialValue: widget.receiver!.concept,
                    readOnly: true,
                    decoration: const InputDecoration(labelText: 'Concepto'))
              else
                DropdownButtonFormField<int>(
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Concepto'),
                  items: creatableConcepts
                      .map((item) => DropdownMenuItem(
                          value: item.id, child: Text(item.name)))
                      .toList(),
                  onChanged: _saving
                      ? null
                      : (value) {
                          setState(() {
                            _conceptId = value;
                            _userId = null;
                            _error = null;
                          });
                          if (_advisorCatalog == null &&
                              creatableConcepts.any(
                                  (c) => c.id == value && c.name == 'Asesor')) {
                            _loadAdvisors();
                          }
                        },
                ),
              const SizedBox(height: AppTheme.space3),
              if (editing ||
                  (selectedConcept != null && selectedConcept.name != 'Asesor'))
                TextField(
                  controller: _name,
                  readOnly: _saving || linked,
                  onChanged: (_) => setState(() {}),
                  maxLength: 150,
                  decoration: InputDecoration(
                      labelText:
                          linked ? 'Usuario vinculado' : 'Nombre externo'),
                )
              else
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  decoration:
                      const InputDecoration(labelText: 'Usuario activo'),
                  items: users
                      .map((user) => DropdownMenuItem(
                            value: user.id,
                            child: Text('${user.nombre} · Asesor'),
                          ))
                      .toList(),
                  onChanged: _saving || users.isEmpty
                      ? null
                      : (value) => setState(() {
                            _userId = value;
                            _error = null;
                          }),
                ),
              if (linked)
                const Text(
                    'El nombre se obtiene del directorio. No se puede cambiar el usuario vinculado.'),
              if (advisorCatalog?.isLoading == true)
                const Text('Cargando asesores activos…'),
              if (advisorCatalog?.hasError == true) ...[
                const Text('No se pudieron cargar los asesores activos.'),
                TextButton(
                    onPressed: _loadAdvisors, child: const Text('Reintentar')),
              ],
              if (advisorCatalog?.hasValue == true && users.isEmpty)
                const Text('No hay asesores activos disponibles.'),
              if (_error != null) ...[
                const SizedBox(height: AppTheme.space2),
                Text(_error!,
                    style:
                        TextStyle(color: Theme.of(context).colorScheme.error)),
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
              child: Text(editing ? 'Guardar' : 'Agregar'),
            ),
          ],
        ));
  }

  Future<void> _loadAdvisors() async {
    setState(() => _advisorCatalog = const AsyncLoading());
    final controller =
        ref.read(comisionesControllerProvider(widget.role).notifier);
    final result = await AsyncValue.guard(controller.loadEligibleAdvisorUsers);
    if (mounted) setState(() => _advisorCatalog = result);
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
        .where((item) => item.id == _conceptId)
        .firstOrNull;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final controller =
          ref.read(comisionesControllerProvider(widget.role).notifier);
      if (widget.receiver case final receiver?) {
        await controller.editReceiver(receiver.id, _name.text.trim());
      } else {
        await controller.createReceiverDemo(
            conceptId: _conceptId!,
            userId: concept?.name == 'Asesor' ? _userId : null,
            externalName: concept?.name == 'Asesor' ? null : _name.text.trim());
      }
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = _receiverSaveError(error);
        });
      }
    }
  }

  bool _canSave(CommissionConceptModel? concept) => widget.receiver != null
      ? widget.receiver!.external &&
          _name.text.trim().isNotEmpty &&
          _name.text.trim() != widget.receiver!.name &&
          _name.text.trim().length <= 150
      : concept != null &&
          (concept.name == 'Asesor'
              ? _userId != null
              : _name.text.trim().isNotEmpty);
}

String _receiverSaveError(Object error) {
  if (error is DioException &&
      (error.response?.statusCode == 400 ||
          error.response?.statusCode == 404 ||
          error.response?.statusCode == 409)) {
    final body = error.response?.data;
    final message = body is Map ? body['message'] : null;
    if (message is String && message.isNotEmpty) return message;
    if (message is List) {
      return 'Revisa los datos del receptor antes de guardar.';
    }
  }
  if (error is StateError) return error.message.toString();
  return ApiErrorModel.fromObject(error).message;
}

enum _ReceiverAction { deactivate, reactivate, delete }

class _ReceiverActionDialog extends ConsumerStatefulWidget {
  const _ReceiverActionDialog(
      {required this.role, required this.receiver, required this.action});
  final UserRole role;
  final DispersionReceiverModel receiver;
  final _ReceiverAction action;
  @override
  ConsumerState<_ReceiverActionDialog> createState() =>
      _ReceiverActionDialogState();
}

class _ReceiverActionDialogState extends ConsumerState<_ReceiverActionDialog> {
  bool _saving = false;
  String? _error;
  String get _label => switch (widget.action) {
        _ReceiverAction.deactivate => 'Desactivar',
        _ReceiverAction.reactivate => 'Reactivar',
        _ReceiverAction.delete => 'Eliminar definitivamente',
      };

  @override
  Widget build(BuildContext context) => PopScope(
      canPop: !_saving,
      child: AlertDialog(
        scrollable: true,
        title: Text('$_label receptor'),
        content: SizedBox(
            width: 420,
            child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(switch (widget.action) {
                    _ReceiverAction.deactivate =>
                      '¿Desactivar a ${widget.receiver.name}? No se permite si está asignado a una configuración activa.',
                    _ReceiverAction.reactivate =>
                      '¿Reactivar a ${widget.receiver.name}? Se conservará su identidad y no se reactivarán asignaciones anteriores.',
                    _ReceiverAction.delete =>
                      '¿Eliminar definitivamente a ${widget.receiver.name}? Esta operación es irreversible. Solo se permite si no tiene ninguna comisión, configuración ni otra referencia asociada.',
                  }),
                  if (_error != null) ...[
                    const SizedBox(height: AppTheme.space2),
                    Text(_error!,
                        style: TextStyle(
                            color: Theme.of(context).colorScheme.error)),
                  ],
                ])),
        actions: [
          TextButton(
              onPressed: _saving ? null : () => Navigator.pop(context, false),
              child: const Text('Cancelar')),
          FilledButton(
              onPressed: _saving ? null : _submit,
              style: widget.action == _ReceiverAction.reactivate
                  ? null
                  : FilledButton.styleFrom(backgroundColor: AppTheme.danger),
              child: Text(_label)),
        ],
      ));

  Future<void> _submit() async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    final controller =
        ref.read(comisionesControllerProvider(widget.role).notifier);
    try {
      switch (widget.action) {
        case _ReceiverAction.deactivate:
          await controller.deactivateReceiverDemo(widget.receiver.id);
        case _ReceiverAction.reactivate:
          await controller.reactivateReceiver(widget.receiver.id);
        case _ReceiverAction.delete:
          await controller.deleteReceiver(widget.receiver.id);
      }
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = _receiverSaveError(error);
        });
      }
    }
  }
}
