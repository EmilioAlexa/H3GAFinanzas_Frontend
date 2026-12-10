import 'package:decimal/decimal.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/theme/app_theme.dart';
import '../../../../core/utils/money_formatter.dart';
import '../../../../core/utils/numeric_input.dart';
import '../../../../core/widgets/app_dialog.dart';
import '../../../../core/widgets/app_state_panel.dart';
import '../../../auth/auth.dart';
import '../../controllers/contratos_controller.dart';
import '../../models/contract_followup_model.dart';
import '../../repositories/contratos_repository.dart';
import 'contract_apd_modalities_dialog.dart';
import 'contract_providers_dialog.dart';

final contractFollowupProvider = FutureProvider.autoDispose
    .family<Map<String, dynamic>, String>(
        (ref, id) => ref.watch(contratosRepositoryProvider).followup(id));

class ContractFollowupDialog extends ConsumerStatefulWidget {
  const ContractFollowupDialog(
      {required this.contractId, required this.role, super.key});
  final String contractId;
  final UserRole role;
  @override
  ConsumerState<ContractFollowupDialog> createState() =>
      _ContractFollowupDialogState();
}

class _ContractFollowupDialogState
    extends ConsumerState<ContractFollowupDialog> {
  final form = GlobalKey<FormState>();
  final draft = ContractFollowupDraft();
  Map<String, dynamic>? current;
  final providerCache = <int, Map<String, dynamic>>{};
  final modalityCache = <int, Map<String, dynamic>>{};
  bool saving = false;
  String? error;
  bool get administrative => widget.role != UserRole.asesor;
  @override
  void dispose() {
    draft.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(contractFollowupProvider(widget.contractId));
    final data = current ?? state.valueOrNull;
    if (data != null) {
      draft.initialize(data);
      for (final row in data['proveedores'] as List? ?? <dynamic>[]) {
        final provider = Map<String, dynamic>.from(row as Map);
        providerCache[provider['id'] as int] = provider;
      }
      for (final row in data['modalidades_apd'] as List? ?? <dynamic>[]) {
        final modality = Map<String, dynamic>.from(row as Map);
        modalityCache[modality['id'] as int] = modality;
      }
    }
    return AppDialog(
      title: data == null
          ? 'Seguimiento del contrato'
          : 'Seguimiento ${data['modalidad']}',
      description: data?['folio'] as String?,
      maxWidth: 760,
      actions: [
        TextButton(
            onPressed: saving ? null : () => Navigator.pop(context),
            child: const Text('Cerrar')),
        if (data != null &&
            administrative &&
            (data['campos_editables'] as List).isNotEmpty)
          FilledButton(
              onPressed: saving ? null : _save,
              child: Text(saving ? 'Guardando…' : 'Guardar seguimiento')),
      ],
      child: data == null
          ? state.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => AppStatePanel(
                  icon: Icons.cloud_off_outlined,
                  title: 'No se pudo cargar el seguimiento',
                  message: contractFollowupError(e),
                  action: TextButton(
                      onPressed: () => ref.invalidate(
                          contractFollowupProvider(widget.contractId)),
                      child: const Text('Reintentar'))),
              data: (_) => const SizedBox.shrink(),
            )
          : Form(
              key: form,
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _conditions(data),
                    if (data['motivo_bloqueo'] != null) ...[
                      Text(data['motivo_bloqueo'] as String),
                      const SizedBox(height: AppTheme.space4)
                    ],
                    if (data['modalidad'] == 'APD') ...[
                      _readOnly(
                          'Tipo de venta',
                          (data['tipo_venta_actual'] as Map?)?['nombre']
                              ?.toString()),
                      if (administrative)
                        Wrap(
                            spacing: AppTheme.space2,
                            runSpacing: AppTheme.space2,
                            children: [
                              TextButton.icon(
                                  onPressed: saving ? null : _manageProviders,
                                  icon: const Icon(Icons.business_outlined),
                                  label: const Text('Gestionar proveedores')),
                              TextButton.icon(
                                  onPressed: saving ? null : _manageModalities,
                                  icon: const Icon(Icons.category_outlined),
                                  label: const Text('Gestionar modalidades')),
                            ]),
                      const SizedBox(height: AppTheme.space4),
                    ],
                    LayoutBuilder(builder: (context, constraints) {
                      final width = constraints.maxWidth < 600
                          ? constraints.maxWidth
                          : (constraints.maxWidth - AppTheme.space4) / 2;
                      return Wrap(
                          spacing: AppTheme.space4,
                          runSpacing: AppTheme.space4,
                          children: [
                            for (final field
                                in followupFields[data['modalidad']] ??
                                    <FollowupField>[])
                              if (field.key != 'monto_recurso_cliente' ||
                                  (data['valores'] as Map)[field.key] != null)
                                SizedBox(
                                    width: field.kind == FollowupFieldKind.text
                                        ? constraints.maxWidth
                                        : width,
                                    child: _field(field, data)),
                          ]);
                    }),
                    const SizedBox(height: AppTheme.space4),
                    if (data['modalidad'] == 'APD') ...[
                      _resources(data),
                      const SizedBox(height: AppTheme.space4),
                    ],
                    const Text(
                        'El seguimiento no registra pagos ni crea obligaciones. Consulta los cobros y abonos en sus apartados.'),
                    Wrap(
                        spacing: AppTheme.space2,
                        runSpacing: AppTheme.space2,
                        children: [
                          TextButton.icon(
                              onPressed: saving
                                  ? null
                                  : () => _navigate('/pagos-programados'),
                              icon: const Icon(Icons.event_note_outlined),
                              label: const Text('Ver programaciones')),
                          TextButton.icon(
                              onPressed:
                                  saving ? null : () => _navigate('/pagos'),
                              icon: const Icon(Icons.payments_outlined),
                              label: const Text('Ver pagos')),
                        ]),
                    if (draft.dirty) ...[
                      const SizedBox(height: AppTheme.space4),
                      TextFormField(
                          key: const Key('followup-reason'),
                          controller: draft.reason,
                          enabled: !saving,
                          maxLength: 1000,
                          decoration: const InputDecoration(
                              labelText: 'Motivo de actualización'),
                          validator: (v) => v == null || v.trim().isEmpty
                              ? 'Indica el motivo de actualización.'
                              : null),
                    ],
                    if (error != null) ...[
                      const SizedBox(height: AppTheme.space3),
                      Text(error!,
                          style: TextStyle(
                              color: Theme.of(context).colorScheme.error))
                    ],
                  ])),
    );
  }

  Widget _conditions(Map<String, dynamic> data) {
    final c = Map<String, dynamic>.from(data['condiciones'] as Map);
    final code = data['modalidad'];
    String? date(dynamic v) => v == null
        ? null
        : MoneyFormatter.formatDate(DateTime.parse(v as String));
    String? money(dynamic v) =>
        v == null ? null : MoneyFormatter.format(Decimal.parse(v as String));
    final period = c['plazo_indefinido'] == true
        ? 'Indefinido'
        : c['periodo_contrato']?.toString() ??
            (c['cantidad_meses'] == null
                ? null
                : '${c['cantidad_meses']} meses');
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('Condiciones del contrato',
          style: Theme.of(context).textTheme.titleMedium),
      const SizedBox(height: AppTheme.space3),
      _readOnly('Fecha contractual', date(c['fecha_contrato'])),
      if (['M40', 'M40R'].contains(code))
        _readOnly('Salario diario', money(c['salario_diario'])),
      if (['M10', 'M40'].contains(code)) ...[
        _readOnly('Monto mensual', money(c['monto_mensual'])),
        _readOnly('Período contratado', period),
        _readOnly(
            'Término contractual estimado', date(c['fecha_termino_estimada'])),
      ],
      const Divider(height: AppTheme.space6),
    ]);
  }

  Widget _readOnly(String label, String? value, {String? note}) => Padding(
      padding: const EdgeInsets.only(bottom: AppTheme.space3),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, style: Theme.of(context).textTheme.bodySmall),
        SelectableText(value ?? 'No registrado'),
        if (note != null)
          Text(note, style: Theme.of(context).textTheme.bodySmall),
      ]));
  Widget _field(FollowupField f, Map<String, dynamic> data) {
    final enabled =
        administrative && (data['campos_editables'] as List).contains(f.key);
    if (!enabled) {
      final v = (data['valores'] as Map)[f.key];
      String? display = v?.toString();
      if (v != null && f.kind == FollowupFieldKind.money) {
        display = MoneyFormatter.format(Decimal.parse(v as String));
      }
      if (v != null && f.kind == FollowupFieldKind.date) {
        display = MoneyFormatter.formatDate(DateTime.parse(v as String));
      }
      if (v != null && f.kind == FollowupFieldKind.percent) display = '$v%';
      if (f.kind == FollowupFieldKind.provider) {
        display = (data['proveedor_actual'] as Map?)?['nombre']?.toString();
      }
      if (f.kind == FollowupFieldKind.modality) {
        final modality = data['modalidad_apd_actual'] as Map?;
        display = modality == null
            ? null
            : '${modality['nombre']}${modality['activo'] == true ? '' : ' (inactiva)'}';
      }
      return _readOnly(f.label, display,
          note: (data['bloqueos'] as Map?)?[f.key] as String?);
    }
    if (f.kind == FollowupFieldKind.modality) {
      final options = <int, Map<String, dynamic>>{
        for (final m in data['modalidades_apd'] as List? ?? <dynamic>[])
          (m as Map)['id'] as int: Map<String, dynamic>.from(m)
      };
      if (draft.apdModality != null &&
          !options.containsKey(draft.apdModality) &&
          modalityCache.containsKey(draft.apdModality)) {
        options[draft.apdModality!] = modalityCache[draft.apdModality]!;
      }
      return DropdownButtonFormField<int>(
          key: ValueKey(
              'followup-modality-${data['version']}-${options.keys.join(',')}'),
          initialValue: draft.apdModality,
          isExpanded: true,
          decoration: InputDecoration(labelText: f.label),
          items: [
            const DropdownMenuItem<int>(
                value: null, child: Text('No registrado')),
            for (final m in options.values)
              DropdownMenuItem(
                  value: m['id'] as int,
                  enabled: m['activo'] == true ||
                      m['id'] == draft.initial['modalidad_apd_id'],
                  child: Text(
                      '${m['nombre']}${m['activo'] == true ? '' : ' (inactiva)'}',
                      maxLines: 2)),
          ],
          onChanged:
              saving ? null : (v) => setState(() => draft.apdModality = v));
    }
    if (f.kind == FollowupFieldKind.provider) {
      final options = <int, Map<String, dynamic>>{
        for (final p in data['proveedores'] as List)
          (p as Map)['id'] as int: Map<String, dynamic>.from(p)
      };
      if (draft.provider != null &&
          !options.containsKey(draft.provider) &&
          providerCache.containsKey(draft.provider)) {
        options[draft.provider!] = providerCache[draft.provider]!;
      }
      return DropdownButtonFormField<int>(
          key: ValueKey(
              'followup-provider-${data['version']}-${options.keys.join(',')}'),
          initialValue: draft.provider,
          isExpanded: true,
          decoration: InputDecoration(labelText: f.label),
          items: [
            const DropdownMenuItem<int>(
                value: null, child: Text('No registrado')),
            for (final p in options.values)
              DropdownMenuItem(
                  value: p['id'] as int,
                  enabled: p['activo'] == true ||
                      p['id'] == draft.initial['proveedor_id'],
                  child: Text(
                      '${p['nombre']}${p['activo'] == true ? '' : ' (inactivo)'}',
                      maxLines: 2)),
          ],
          onChanged: saving ? null : (v) => setState(() => draft.provider = v));
    }
    final controller = draft.controllers[f.key]!;
    if (f.kind == FollowupFieldKind.date) {
      return TextFormField(
          key: ValueKey('followup-${f.key}'),
          controller: controller,
          enabled: !saving,
          readOnly: true,
          decoration: InputDecoration(
              labelText: f.label,
              hintText: 'No registrado',
              suffixIcon: Row(mainAxisSize: MainAxisSize.min, children: [
                if (controller.text.isNotEmpty)
                  IconButton(
                      tooltip: 'Quitar fecha',
                      onPressed:
                          saving ? null : () => setState(controller.clear),
                      icon: const Icon(Icons.clear)),
                const Padding(
                    padding: EdgeInsets.only(right: 12),
                    child: Icon(Icons.calendar_month_outlined)),
              ])),
          onTap: () async {
            final current =
                DateTime.tryParse(controller.text) ?? DateTime.now();
            final date = await showDatePicker(
                context: context,
                initialDate: current,
                firstDate: DateTime(current.year < 1900 ? current.year : 1900),
                lastDate:
                    DateTime(current.year > 2100 ? current.year + 1 : 2100));
            if (date != null && mounted) {
              setState(() => controller.text =
                  '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}');
            }
          });
    }
    final integer = f.kind == FollowupFieldKind.integer;
    final percent = f.kind == FollowupFieldKind.percent;
    final text = f.kind == FollowupFieldKind.text;
    return TextFormField(
        key: ValueKey('followup-${f.key}'),
        inputFormatters: text
            ? null
            : [
                NumericInput(
                    integerDigits: integer
                        ? 5
                        : percent
                            ? 3
                            : 10,
                    fractionDigits: integer ? 0 : 2),
              ],
        controller: controller,
        enabled: !saving,
        minLines: f.kind == FollowupFieldKind.text ? 3 : 1,
        maxLines: f.kind == FollowupFieldKind.text ? 4 : 1,
        maxLength: f.kind == FollowupFieldKind.text ? 4000 : null,
        keyboardType: text
            ? TextInputType.multiline
            : TextInputType.numberWithOptions(decimal: !integer),
        decoration: InputDecoration(
            labelText: f.label,
            hintText: 'No registrado',
            prefixText: f.kind == FollowupFieldKind.money ? '\$' : null,
            suffixText: f.kind == FollowupFieldKind.percent ? '%' : null),
        onChanged: (_) => setState(() {}),
        validator: (v) {
          final raw = v?.trim() ?? '';
          if (raw.isEmpty || f.kind == FollowupFieldKind.text) return null;
          if (f.kind == FollowupFieldKind.integer) {
            final n = int.tryParse(raw);
            return RegExp(r'^\d{1,5}$').hasMatch(raw) && n != null && n <= 32767
                ? null
                : 'Indica un entero entre 0 y 32767.';
          }
          final pattern = percent
              ? r'^\d{1,3}(?:\.\d{1,2})?$'
              : r'^\d{1,10}(?:\.\d{1,2})?$';
          if (!RegExp(pattern).hasMatch(raw)) {
            if (percent) {
              return 'Indica un porcentaje entre 0 y 100 con hasta dos decimales.';
            }
            return 'Indica un importe no negativo con hasta dos decimales.';
          }
          if (f.kind == FollowupFieldKind.percent &&
              Decimal.parse(raw) > Decimal.fromInt(100)) {
            return 'El porcentaje debe estar entre 0 y 100.';
          }
          return null;
        });
  }

  Widget _resources(Map<String, dynamic> data) {
    final resources = data['recursos_por_programacion'] as List? ?? <dynamic>[];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('Recursos registrados en Programaciones',
          style: Theme.of(context).textTheme.titleMedium),
      const SizedBox(height: AppTheme.space3),
      if (resources.isEmpty) const Text('No registrado'),
      for (final resource in resources)
        Tooltip(
            message: (resource as Map)['programacion_id'] as String,
            child: _readOnly(
                'Programación ${resource['numero_pago']}',
                resource['monto_recibido_beneficiario_apd'] == null
                    ? null
                    : MoneyFormatter.format(Decimal.parse(
                        resource['monto_recibido_beneficiario_apd']
                            .toString())))),
      const Text(
          'Importes por programación, sin total único. No representan ingresos de H3GA.'),
    ]);
  }

  Future<void> _manageModalities() async {
    final changed = await showDialog<bool>(
        context: context, builder: (_) => const ContractApdModalitiesDialog());
    if (changed == true && mounted) {
      try {
        final data = await ref
            .read(contratosRepositoryProvider)
            .followup(widget.contractId);
        if (mounted) setState(() => current = data);
      } catch (e) {
        if (mounted) setState(() => error = contractFollowupError(e));
      }
    }
  }

  Future<void> _save() async {
    if (!form.currentState!.validate()) return;
    if (!draft.dirty) {
      Navigator.pop(context);
      return;
    }
    setState(() {
      saving = true;
      error = null;
    });
    try {
      final result = await ref
          .read(contratosRepositoryProvider)
          .updateFollowup(widget.contractId, draft.payload());
      if (!mounted) return;
      current = result;
      draft.initialize(result, force: true);
      ref.invalidate(contratoDetailProvider(widget.contractId));
      ref.invalidate(contratosControllerProvider(widget.role));
      setState(() {});
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Seguimiento guardado.')));
    } catch (e) {
      if (!mounted) return;
      if (e is DioException && e.response != null) {
        draft.reject();
        current = null;
        ref.invalidate(contractFollowupProvider(widget.contractId));
      }
      setState(() => error = contractFollowupError(e));
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<void> _manageProviders() async {
    final changed = await showDialog<bool>(
        context: context, builder: (_) => const ContractProvidersDialog());
    if (changed == true && mounted) {
      try {
        final data = await ref
            .read(contratosRepositoryProvider)
            .followup(widget.contractId);
        if (mounted) setState(() => current = data);
      } catch (e) {
        if (mounted) {
          setState(() => error = contractFollowupError(e));
        }
      }
    }
  }

  void _navigate(String location) {
    final router = GoRouter.of(context);
    Navigator.pop(context);
    router.go(location);
  }
}
