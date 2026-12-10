import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/theme/app_theme.dart';
import '../../../../core/widgets/app_dialog.dart';
import '../../repositories/contratos_repository.dart';
import 'contract_providers_dialog.dart' show contractFollowupError;

class ContractApdModalitiesDialog extends ConsumerStatefulWidget {
  const ContractApdModalitiesDialog({super.key});
  @override
  ConsumerState<ContractApdModalitiesDialog> createState() =>
      _ContractApdModalitiesDialogState();
}

class _ContractApdModalitiesDialogState
    extends ConsumerState<ContractApdModalitiesDialog> {
  late Future<List<Map<String, dynamic>>> rows;
  bool changed = false;
  @override
  void initState() {
    super.initState();
    rows = ref.read(contratosRepositoryProvider).apdModalities();
  }

  @override
  Widget build(BuildContext context) => AppDialog(
      title: 'Modalidades APD',
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context, changed),
            child: const Text('Cerrar')),
      ],
      child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Align(
                alignment: Alignment.centerLeft,
                child: FilledButton.icon(
                    onPressed: () => _edit(),
                    icon: const Icon(Icons.add),
                    label: const Text('Registrar modalidad'))),
            const SizedBox(height: AppTheme.space4),
            FutureBuilder<List<Map<String, dynamic>>>(
                future: rows,
                builder: (context, state) {
                  if (state.hasError) {
                    return Column(children: [
                      Text(contractFollowupError(state.error!)),
                      TextButton(
                          onPressed: () => setState(() => rows = ref
                              .read(contratosRepositoryProvider)
                              .apdModalities()),
                          child: const Text('Reintentar'))
                    ]);
                  }
                  if (!state.hasData) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  if (state.data!.isEmpty) {
                    return const Text('No hay modalidades registradas.');
                  }
                  return Material(
                      type: MaterialType.transparency,
                      child: Column(children: [
                        for (final row in state.data!)
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(row['nombre'] as String),
                            subtitle: Text(
                                row['activo'] == true ? 'Activa' : 'Inactiva'),
                            trailing: IconButton(
                                tooltip: 'Editar modalidad',
                                onPressed: () => _edit(row),
                                icon: const Icon(Icons.edit_outlined)),
                          )
                      ]));
                }),
          ]));
  Future<void> _edit([Map<String, dynamic>? row]) async {
    final saved = await showDialog<bool>(
        context: context, builder: (_) => _ModalityForm(row: row));
    if (saved == true && mounted) {
      setState(() {
        changed = true;
        rows = ref.read(contratosRepositoryProvider).apdModalities();
      });
    }
  }
}

class _ModalityForm extends ConsumerStatefulWidget {
  const _ModalityForm({this.row});
  final Map<String, dynamic>? row;
  @override
  ConsumerState<_ModalityForm> createState() => _ModalityFormState();
}

class _ModalityFormState extends ConsumerState<_ModalityForm> {
  final form = GlobalKey<FormState>();
  late final name =
      TextEditingController(text: widget.row?['nombre'] as String? ?? '');
  late final description =
      TextEditingController(text: widget.row?['descripcion'] as String? ?? '');
  late bool active = widget.row?['activo'] as bool? ?? true;
  bool saving = false;
  String? error;
  @override
  void dispose() {
    name.dispose();
    description.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AppDialog(
      title: widget.row == null ? 'Registrar modalidad' : 'Editar modalidad',
      actions: [
        TextButton(
            onPressed: saving ? null : () => Navigator.pop(context),
            child: const Text('Cancelar')),
        FilledButton(
            onPressed: saving ? null : _save,
            child: const Text('Guardar modalidad')),
      ],
      child: Form(
          key: form,
          child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextFormField(
                    key: const Key('modality-name'),
                    controller: name,
                    enabled: !saving && widget.row?['nombre_editable'] != false,
                    maxLength: 50,
                    decoration: const InputDecoration(
                        labelText: 'Nombre de la modalidad'),
                    validator: (v) => v == null || v.trim().isEmpty
                        ? 'Indica el nombre de la modalidad.'
                        : null),
                if (widget.row?['nombre_editable'] == false)
                  const Text('El nombre está protegido por su uso histórico.'),
                const SizedBox(height: AppTheme.space4),
                TextFormField(
                    key: const Key('modality-description'),
                    controller: description,
                    enabled: !saving,
                    maxLength: 4000,
                    minLines: 2,
                    maxLines: 4,
                    decoration:
                        const InputDecoration(labelText: 'Descripción')),
                if (widget.row != null)
                  SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Activa'),
                      value: active,
                      onChanged:
                          saving ? null : (v) => setState(() => active = v)),
                if (error != null)
                  Text(error!,
                      style: TextStyle(
                          color: Theme.of(context).colorScheme.error)),
              ])));
  Future<void> _save() async {
    if (!form.currentState!.validate()) return;
    setState(() {
      saving = true;
      error = null;
    });
    try {
      final old = widget.row;
      final payload = <String, Object?>{
        if (old != null) 'version': old['version'],
        if (old == null || name.text.trim() != old['nombre'])
          'nombre': name.text.trim(),
        if (old == null ||
            (description.text.trim().isEmpty
                    ? null
                    : description.text.trim()) !=
                old['descripcion'])
          'descripcion':
              description.text.trim().isEmpty ? null : description.text.trim(),
        if (old != null && active != old['activo']) 'activo': active,
      };
      if (old != null && payload.length == 1) {
        Navigator.pop(context);
        return;
      }
      await ref
          .read(contratosRepositoryProvider)
          .saveApdModality(payload, id: old?['id'] as int?);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => error = contractFollowupError(e));
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }
}
