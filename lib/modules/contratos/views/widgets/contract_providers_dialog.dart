import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../app/theme/app_theme.dart';
import '../../../../core/network/api_error_model.dart';
import '../../../../core/widgets/app_dialog.dart';
import '../../repositories/contratos_repository.dart';

class ContractProvidersDialog extends ConsumerStatefulWidget {
  const ContractProvidersDialog({super.key});
  @override
  ConsumerState<ContractProvidersDialog> createState() =>
      _ContractProvidersDialogState();
}

class _ContractProvidersDialogState
    extends ConsumerState<ContractProvidersDialog> {
  late Future<List<Map<String, dynamic>>> rows;
  bool changed = false;
  @override
  void initState() {
    super.initState();
    rows = ref.read(contratosRepositoryProvider).apdProviders();
  }

  @override
  Widget build(BuildContext context) => AppDialog(
      title: 'Proveedores APD',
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
                    label: const Text('Registrar proveedor'))),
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
                              .apdProviders()),
                          child: const Text('Reintentar'))
                    ]);
                  }
                  if (!state.hasData) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  if (state.data!.isEmpty) {
                    return const Text('No hay proveedores registrados.');
                  }
                  return Material(
                      type: MaterialType.transparency,
                      child: Column(children: [
                        for (final row in state.data!)
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(row['nombre'] as String),
                            subtitle: Text(
                                row['activo'] == true ? 'Activo' : 'Inactivo'),
                            trailing: IconButton(
                                tooltip: 'Editar proveedor',
                                onPressed: () => _edit(row),
                                icon: const Icon(Icons.edit_outlined)),
                          )
                      ]));
                }),
          ]));
  Future<void> _edit([Map<String, dynamic>? row]) async {
    final saved = await showDialog<bool>(
        context: context, builder: (_) => _ProviderForm(row: row));
    if (saved == true && mounted) {
      setState(() {
        changed = true;
        rows = ref.read(contratosRepositoryProvider).apdProviders();
      });
    }
  }
}

class _ProviderForm extends ConsumerStatefulWidget {
  const _ProviderForm({this.row});
  final Map<String, dynamic>? row;
  @override
  ConsumerState<_ProviderForm> createState() => _ProviderFormState();
}

class _ProviderFormState extends ConsumerState<_ProviderForm> {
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
      title: widget.row == null ? 'Registrar proveedor' : 'Editar proveedor',
      actions: [
        TextButton(
            onPressed: saving ? null : () => Navigator.pop(context),
            child: const Text('Cancelar')),
        FilledButton(
            onPressed: saving ? null : _save,
            child: const Text('Guardar proveedor')),
      ],
      child: Form(
          key: form,
          child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextFormField(
                    key: const Key('provider-name'),
                    controller: name,
                    enabled: !saving,
                    maxLength: 100,
                    decoration: const InputDecoration(
                        labelText: 'Nombre del proveedor'),
                    validator: (v) => v == null || v.trim().isEmpty
                        ? 'Indica el nombre del proveedor.'
                        : null),
                const SizedBox(height: AppTheme.space4),
                TextFormField(
                    key: const Key('provider-description'),
                    controller: description,
                    enabled: !saving,
                    maxLength: 4000,
                    minLines: 2,
                    maxLines: 4,
                    decoration:
                        const InputDecoration(labelText: 'Descripción')),
                SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Activo'),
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
        if (old == null || active != old['activo']) 'activo': active,
      };
      if (old != null && payload.length == 1) {
        Navigator.pop(context);
        return;
      }
      await ref
          .read(contratosRepositoryProvider)
          .saveApdProvider(payload, id: old?['id'] as int?);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => error = contractFollowupError(e));
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }
}

String contractFollowupError(Object error) {
  if (error is DioException &&
      [400, 404, 409, 503].contains(error.response?.statusCode)) {
    final data = error.response?.data;
    final message = data is Map ? data['message'] : null;
    if (message is String && message.isNotEmpty) return message;
    if (message is List) {
      return 'Revisa los datos del formulario antes de guardar.';
    }
  }
  return ApiErrorModel.fromObject(error).message;
}
