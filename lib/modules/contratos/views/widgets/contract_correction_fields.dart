import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/theme/app_theme.dart';
import '../../../../core/utils/numeric_input.dart';
import '../../models/contract_state_change.dart';
import '../../repositories/contratos_repository.dart';
import '../presentation/contractual_calendar.dart';

final contractCorrectionOptionsProvider = FutureProvider.autoDispose
    .family<Map<String, dynamic>?, String>((ref, id) =>
        ref.watch(contratosRepositoryProvider).correctionOptions(id));

class ContractCorrectionDraft extends ChangeNotifier {
  Map<String, dynamic>? snapshot;
  Map<String, Object?> initial = {};
  final salary = TextEditingController(),
      monthly = TextEditingController(),
      reason = TextEditingController();
  String? period, start, end;
  bool? indefinite;
  int? sale;
  bool manualEnd = false;
  Map<String, Object?>? _request;
  String? _fingerprint;
  void initialize(Map<String, dynamic> options, {bool force = false}) {
    if (snapshot != null &&
        !force &&
        (snapshot!['version'] == options['version'] || dirty)) {
      return;
    }
    snapshot = options;
    initial = Map<String, Object?>.from(options['valores'] as Map);
    salary.text = initial['salario_diario']?.toString() ?? '';
    monthly.text = initial['monto_mensual']?.toString() ?? '';
    period = initial['periodo_contrato'] as String?;
    start = initial['fecha_contrato'] as String?;
    end = initial['fecha_termino_estimada'] as String?;
    indefinite = initial['plazo_indefinido'] as bool?;
    sale = initial['tipo_venta_id'] as int?;
    reason.clear();
    final minimum = start == null
        ? null
        : contractualMinimumEnd(DateTime.parse(start!), period ?? '');
    manualEnd = end != null &&
        (minimum == null || DateTime.parse(end!).isAfter(minimum));
    _request = null;
    _fingerprint = null;
  }

  Map<String, Object?> get values => {
        ...initial,
        'salario_diario': _money(salary.text),
        'monto_mensual': _money(monthly.text),
        'periodo_contrato': period,
        'fecha_contrato': start,
        'fecha_termino_estimada': end,
        'plazo_indefinido': indefinite,
        'tipo_venta_id': sale
      };
  Map<String, Object?> get changes =>
      Map.fromEntries(values.entries.where((e) => e.value != initial[e.key]));
  bool get dirty => snapshot != null && changes.isNotEmpty;
  void changed() => notifyListeners();
  void temporalChange() {
    if (start != null) {
      final minimum =
          contractualMinimumEnd(DateTime.parse(start!), period ?? '');
      if (minimum != null &&
          (!manualEnd ||
              end == null ||
              DateTime.parse(end!).isBefore(minimum))) {
        end = _date(minimum);
        manualEnd = false;
      } else if (period == 'Indefinido' && !manualEnd) {
        end = null;
      }
    }
    notifyListeners();
  }

  void setPeriod(String? value) {
    period = value;
    indefinite = value == 'Indefinido';
    manualEnd = false;
    end = null;
    temporalChange();
  }

  Map<String, Object?> payload() {
    final fingerprint =
        '${snapshot?['version']}|${changes.toString()}|${reason.text.trim()}';
    if (_request == null || _fingerprint != fingerprint) {
      _fingerprint = fingerprint;
      _request = {
        'solicitud_id': ContractStateChange(state: '', reason: null).requestId,
        'version': snapshot!['version'],
        'motivo': reason.text.trim(),
        ...Map.fromEntries(changes.entries
            .where((e) => e.key != 'fecha_termino_estimada' || e.value != null))
      };
    }
    return _request!;
  }

  void reject() {
    if (snapshot != null) {
      initialize(snapshot!, force: true);
      notifyListeners();
    }
  }

  @override
  void dispose() {
    salary.dispose();
    monthly.dispose();
    reason.dispose();
    super.dispose();
  }
}

String _date(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

String? _money(String value) {
  final text = value.trim();
  if (text.isEmpty) return null;
  if (!RegExp(r'^\d+(?:\.\d{1,2})?$').hasMatch(text)) return text;
  final parts = text.split('.');
  final integer = parts.first.replaceFirst(RegExp(r'^0+(?=\d)'), '');
  return '$integer.${(parts.length == 1 ? '' : parts.last).padRight(2, '0')}';
}

class ContractCorrectionFields extends ConsumerWidget {
  const ContractCorrectionFields(
      {required this.id, required this.draft, required this.saving, super.key});
  final String id;
  final ContractCorrectionDraft draft;
  final bool saving;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final options = ref.watch(contractCorrectionOptionsProvider(id));
    if (options.hasError) {
      return const Text(
          'No se pudieron cargar las condiciones. Puedes editar observaciones.');
    }
    final data = options.valueOrNull;
    if (data == null) return const SizedBox.shrink();
    draft.initialize(data);
    return ListenableBuilder(
        listenable: draft,
        builder: (context, _) {
          final code = data['modalidad'];
          final term = ['M10', 'M40'].contains(code);
          final allowed =
              Set<String>.from(data['campos_editables'] as List? ?? []);
          bool enabled(String field) => !saving && allowed.contains(field);
          Widget amount(String key, String label,
                  TextEditingController controller, int digits) =>
              TextFormField(
                  key: ValueKey('correction-$key'),
                  controller: controller,
                  inputFormatters: [NumericInput(integerDigits: digits)],
                  enabled: enabled(key),
                  decoration: InputDecoration(
                      labelText: label, prefixText: '\$', errorMaxLines: 2),
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  onChanged: (_) => draft.changed(),
                  validator: (value) {
                    if (!draft.changes.containsKey(key)) return null;
                    final raw = value?.trim() ?? '';
                    return RegExp(r'^\d+(?:\.\d{1,2})?$').hasMatch(raw) &&
                            raw.split('.').first.length <= digits
                        ? null
                        : 'Indica un importe no negativo con hasta dos decimales.';
                  });
          Widget dateField(String key, String label, String? value) =>
              TextFormField(
                  key: ValueKey('correction-$key-$value'),
                  initialValue: value ?? '',
                  readOnly: true,
                  enabled: enabled(key),
                  decoration: InputDecoration(
                      labelText: label,
                      suffixIcon: const Icon(Icons.calendar_month_outlined),
                      helperText: key == 'fecha_contrato' && !enabled(key)
                          ? data['motivo_bloqueo'] as String?
                          : null,
                      helperMaxLines: 3),
                  onTap: () async {
                    final start = draft.start == null
                        ? DateTime.now()
                        : DateTime.parse(draft.start!);
                    final minimum = key == 'fecha_termino_estimada'
                        ? contractualMinimumEnd(start, draft.period ?? '') ??
                            start
                        : DateTime(2000);
                    final current =
                        value == null ? minimum : DateTime.parse(value);
                    final picked = await showDatePicker(
                        context: context,
                        initialDate:
                            current.isBefore(minimum) ? minimum : current,
                        firstDate: minimum,
                        lastDate: DateTime(
                            minimum.year >= 2100 ? minimum.year + 100 : 2100));
                    if (picked != null) {
                      if (key == 'fecha_contrato') {
                        draft.start = _date(picked);
                        draft.temporalChange();
                      } else {
                        draft.end = _date(picked);
                        draft.manualEnd = true;
                        draft.changed();
                      }
                    }
                  });
          final fields = [
            dateField(
                'fecha_contrato', 'Fecha de inicio contractual', draft.start),
            if (['M40', 'M40R'].contains(code))
              amount('salario_diario', 'Salario diario de cotización',
                  draft.salary, 8),
            if (term) ...[
              amount('monto_mensual', 'Monto mensual', draft.monthly, 10),
              DropdownButtonFormField<String>(
                  key: const Key('correction-period'),
                  initialValue: draft.period,
                  isExpanded: true,
                  decoration:
                      const InputDecoration(labelText: 'Periodo contratado'),
                  items: {
                    '6 meses',
                    '12 meses',
                    '24 meses',
                    'Indefinido',
                    if (draft.period != null) draft.period!
                  }
                      .map((p) => DropdownMenuItem(value: p, child: Text(p)))
                      .toList(),
                  onChanged:
                      enabled('periodo_contrato') ? draft.setPeriod : null),
              dateField('fecha_termino_estimada', 'Fecha de término estimada',
                  draft.end),
            ],
          ];
          return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                LayoutBuilder(builder: (context, constraints) {
                  const gap = AppTheme.space3;
                  final width = constraints.maxWidth >= 580
                      ? (constraints.maxWidth - gap) / 2
                      : constraints.maxWidth;
                  return Wrap(spacing: gap, runSpacing: gap, children: [
                    for (final field in fields)
                      SizedBox(width: width, child: field),
                  ]);
                }),
                const SizedBox(height: AppTheme.space3),
                if (code == 'APD') ...[
                  DropdownButtonFormField<int>(
                      key: const Key('correction-sale'),
                      initialValue: draft.sale,
                      isExpanded: true,
                      decoration:
                          const InputDecoration(labelText: 'Tipo de venta'),
                      items: [
                        for (final sale in data['tipos_venta'] as List? ?? [])
                          DropdownMenuItem(
                              value: (sale as Map)['id'] as int,
                              child: Text(sale['nombre'] as String))
                      ],
                      onChanged: enabled('tipo_venta_id')
                          ? (v) {
                              draft.sale = v;
                              draft.changed();
                            }
                          : null),
                  const SizedBox(height: 12),
                ],
                if (draft.dirty) ...[
                  TextFormField(
                      key: const Key('correction-reason'),
                      controller: draft.reason,
                      maxLength: 1000,
                      enabled: !saving,
                      decoration: const InputDecoration(
                          labelText: 'Motivo de corrección'),
                      validator: (v) => v == null || v.trim().isEmpty
                          ? 'Indica el motivo de corrección.'
                          : null),
                  const SizedBox(height: 12),
                ],
              ]);
        });
  }
}
