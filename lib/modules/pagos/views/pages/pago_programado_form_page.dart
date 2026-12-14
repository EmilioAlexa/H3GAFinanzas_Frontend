import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/config/env.dart';
import '../../../../app/theme/app_theme.dart';
import '../../../../core/utils/money_formatter.dart';
import '../../../../core/utils/numeric_input.dart';
import '../../../../core/widgets/app_notice.dart';
import '../../../../core/widgets/app_page_header.dart';
import '../../../../core/widgets/app_searchable_select.dart';
import '../../../../core/widgets/app_state_panel.dart';
import '../../../auth/auth.dart';
import '../../../contratos/contratos.dart';
import '../../controllers/pago_options_controller.dart';
import '../../controllers/pagos_controller.dart';
import '../../models/pago_programado_model.dart';
import '../../models/payment_api_error.dart';

class PagoProgramadoFormPage extends ConsumerStatefulWidget {
  const PagoProgramadoFormPage({super.key});
  @override
  ConsumerState<PagoProgramadoFormPage> createState() =>
      _PagoProgramadoFormPageState();
}

class _PagoProgramadoFormPageState
    extends ConsumerState<PagoProgramadoFormPage> {
  final _formKey = GlobalKey<FormState>();
  final _number = TextEditingController(text: '1');
  final _amount = TextEditingController();
  String? _contractId;
  int? _chargeTypeId;
  String? _classification;
  final _penaltyReason = TextEditingController();
  final _duplicateReason = TextEditingController();
  final _beneficiaryAmount = TextEditingController();
  bool _saving = false;
  DateTime? _expected;
  DateTime? _due;
  DateTime? _period;
  bool _useSuggestedNumber = true;
  int _numberRequest = 0;
  AsyncValue<List<PagoProgramadoModel>>? _existingSchedules;

  @override
  void dispose() {
    _number.dispose();
    _amount.dispose();
    _penaltyReason.dispose();
    _duplicateReason.dispose();
    _beneficiaryAmount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(authControllerProvider).valueOrNull;
    if (session == null) {
      return const AppStatePanel(
          icon: Icons.lock_outline,
          title: 'Inicia sesión para continuar',
          message: 'La programación requiere sesión activa.');
    }
    final optionsState =
        AppEnv.demoMode ? null : ref.watch(pagoOptionsProvider(session.role));
    final options = optionsState?.valueOrNull;
    final contracts = AppEnv.demoMode
        ? ContratosDemoFixtures.contracts
            .where((item) =>
                session.role != UserRole.asesor ||
                item.assignedToCurrentAdvisor)
            .toList()
        : options?.contracts
                .where((contract) => contract.estadoNombre == 'Activo')
                .toList() ??
            <ContratoModel>[];
    final selectedContract =
        contracts.where((e) => e.id == _contractId).firstOrNull;
    final isApd = selectedContract?.codigoServicio == 'APD' ||
        (AppEnv.demoMode &&
            selectedContract?.servicioNombre.toLowerCase() == 'apd');
    final chargeTypes = (options?.chargeTypes ?? <PagoOption>[])
        .where((type) => isApd || !_isPenalty(type))
        .toList();
    final chargeType =
        chargeTypes.where((type) => type.id == _chargeTypeId).firstOrNull;
    final isPenalty = chargeType != null && _isPenalty(chargeType);
    final canSave = !_saving &&
        (AppEnv.demoMode || options != null && contracts.isNotEmpty);
    final form = Form(
      key: _formKey,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const AppPageHeader(
            eyebrow: 'Cobro esperado',
            title: 'Programar pago',
            description: 'Agrega un cobro esperado a un contrato.'),
        const AppNotice(
            text:
                'Programa un cobro esperado. Los abonos se registran en Pagos recibidos.'),
        const SizedBox(height: AppTheme.space4),
        _section(context, 'Datos del cobro', [
          AppSearchableSelect(
              value: selectedContract?.id,
              decoration: const InputDecoration(labelText: 'Contrato *'),
              options: [
                for (final c in contracts)
                  (id: c.id, label: '${c.folio} · ${c.clienteNombre}'),
              ],
              loading: optionsState?.isLoading == true,
              errorMessage: optionsState?.hasError == true
                  ? paymentApiMessage(optionsState!.error!)
                  : null,
              onRetry: optionsState == null
                  ? null
                  : () => ref.invalidate(pagoOptionsProvider(session.role)),
              onChanged: _saving
                  ? null
                  : (value) {
                      if (value == _contractId) return;
                      setState(() {
                        _contractId = value;
                        final changed =
                            contracts.where((c) => c.id == value).firstOrNull;
                        if (changed?.codigoServicio != 'APD' &&
                            (options?.chargeTypes.any((type) =>
                                    type.id == _chargeTypeId &&
                                    _isPenalty(type)) ??
                                false)) {
                          _chargeTypeId = null;
                          _penaltyReason.clear();
                        }
                        _classification = null;
                        _beneficiaryAmount.clear();
                      });
                      _loadExistingNumbers(value, session.role,
                          newContract: true);
                    },
              validator: (value) =>
                  selectedContract == null ? 'Selecciona un contrato.' : null),
          if (selectedContract != null)
            Padding(
                padding: const EdgeInsets.only(top: AppTheme.space2),
                child: Text(selectedContract.servicioNombre,
                    style: Theme.of(context).textTheme.bodySmall)),
          if (selectedContract != null) _scheduleNumbers(session.role),
          const SizedBox(height: AppTheme.space3),
          _fields([
            TextFormField(
                controller: _number,
                onChanged: (_) => _useSuggestedNumber = false,
                inputFormatters: [
                  NumericInput(integerDigits: 5, fractionDigits: 0)
                ],
                decoration: const InputDecoration(
                    labelText: 'Número de pago *', errorMaxLines: 2),
                keyboardType: TextInputType.number,
                validator: (value) {
                  final number = int.tryParse(value ?? '');
                  return number == null || number < 1 || number > 32767
                      ? 'Ingresa un número entre 1 y 32767.'
                      : null;
                }),
            TextFormField(
                controller: _amount,
                inputFormatters: [NumericInput(integerDigits: 10)],
                decoration: InputDecoration(
                  labelText: isPenalty
                      ? 'Monto esperado *'
                      : 'Monto esperado (opcional)',
                  errorMaxLines: 3,
                  prefixText: '\$',
                ),
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                validator: (value) {
                  final text = value?.trim() ?? '';
                  if (text.isEmpty) {
                    return isPenalty ? 'Indica el monto.' : null;
                  }
                  if (!RegExp(r'^\d{1,10}(\.\d{1,2})?$').hasMatch(text)) {
                    return 'Ingresa hasta 10 enteros y 2 decimales.';
                  }
                  return Decimal.parse(text) > Decimal.zero
                      ? null
                      : 'El monto esperado debe ser mayor que cero.';
                }),
            if (!AppEnv.demoMode)
              DropdownButtonFormField<int>(
                  initialValue: chargeType?.id,
                  key: ValueKey('tipo-${chargeType?.id}'),
                  isExpanded: true,
                  decoration: const InputDecoration(
                      labelText: 'Tipo de cobro (opcional)'),
                  items: [
                    const DropdownMenuItem<int>(
                        value: null, child: Text('Sin tipo específico')),
                    for (final type in chargeTypes)
                      DropdownMenuItem(value: type.id, child: Text(type.name))
                  ],
                  onChanged: (value) => setState(() {
                        _chargeTypeId = value;
                        _penaltyReason.clear();
                      })),
          ], maxColumns: AppEnv.demoMode ? 2 : 3),
          const SizedBox(height: AppTheme.space3),
          _fields([
            _datePicker(isPenalty ? 'Fecha esperada *' : 'Fecha esperada',
                _expected, (date) => setState(() => _expected = date)),
            _datePicker(
                AppEnv.demoMode
                    ? 'Fecha de vencimiento'
                    : 'Fecha de vencimiento *',
                _due,
                (date) => setState(() => _due = date)),
            _datePicker('Período (opcional)', _period,
                (date) => setState(() => _period = date)),
          ], maxColumns: 3),
          if (!AppEnv.demoMode) ...[
            const SizedBox(height: AppTheme.space3),
            if (isPenalty)
              TextFormField(
                  controller: _penaltyReason,
                  maxLength: 1000,
                  decoration: const InputDecoration(
                      labelText: 'Motivo de penalización *'),
                  validator: (value) => value == null || value.trim().isEmpty
                      ? 'Indica el motivo.'
                      : null),
            const SizedBox(height: AppTheme.space3),
            TextFormField(
                controller: _duplicateReason,
                minLines: 2,
                maxLines: 3,
                maxLength: 1000,
                decoration: const InputDecoration(
                    labelText: 'Justificación de duplicado (si corresponde)')),
          ],
        ]),
        if (isApd && !AppEnv.demoMode) ...[
          const SizedBox(height: AppTheme.space4),
          _section(context, 'Datos APD', [
            _fields([
              DropdownButtonFormField<String>(
                  initialValue: _classification,
                  key: ValueKey(_classification),
                  isExpanded: true,
                  decoration: const InputDecoration(
                      labelText: 'Clasificación APD (opcional)'),
                  items: const [
                    DropdownMenuItem<String>(
                        value: null, child: Text('Sin clasificación')),
                    DropdownMenuItem(value: 'TOPADO', child: Text('Topado')),
                    DropdownMenuItem(
                        value: 'NO_TOPADO', child: Text('No topado'))
                  ],
                  onChanged: (value) =>
                      setState(() => _classification = value)),
              TextFormField(
                  controller: _beneficiaryAmount,
                  inputFormatters: [NumericInput(integerDigits: 10)],
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                      labelText: 'Importe recibido por el beneficiario',
                      helperText: 'Opcional'),
                  validator: (value) => value == null ||
                          value.trim().isEmpty ||
                          RegExp(r'^\d{1,10}(\.\d{1,2})?$')
                              .hasMatch(value.trim())
                      ? null
                      : 'Importe inválido.'),
            ]),
          ]),
        ],
        const SizedBox(height: AppTheme.space4),
        if (!AppEnv.demoMode) ...[
          if (optionsState?.isLoading == true) const Text('Cargando opciones…'),
          if (optionsState?.hasError == true)
            Text(paymentApiMessage(optionsState!.error!)),
          if (options?.chargeError != null)
            const Text(
                'No se pudieron consultar los tipos de cobro. Puedes reintentar la carga.'),
          if (contracts.isEmpty)
            const Text('Sin contratos activos disponibles.'),
          if (optionsState?.hasError == true || options?.chargeError != null)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: optionsState?.isLoading == true
                    ? null
                    : () => ref.invalidate(pagoOptionsProvider(session.role)),
                child: const Text('Reintentar opciones'),
              ),
            ),
        ],
        Builder(builder: (context) {
          final save = FilledButton.icon(
            onPressed: canSave
                ? () => _save(session.role, contracts, chargeType, isPenalty)
                : null,
            icon: const Icon(Icons.event_available),
            label: const Text('Guardar programación'),
          );
          final cancel = OutlinedButton(
            onPressed: _saving ? null : () => context.go('/pagos-programados'),
            child: const Text('Cancelar'),
          );
          return Wrap(
            alignment: WrapAlignment.end,
            spacing: AppTheme.space3,
            runSpacing: AppTheme.space2,
            children: [cancel, save],
          );
        }),
      ]),
    );
    return SingleChildScrollView(
      padding: const EdgeInsets.all(AppTheme.space6),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1320),
          child: form,
        ),
      ),
    );
  }

  Widget _fields(List<Widget> fields, {int maxColumns = 2}) =>
      LayoutBuilder(builder: (context, constraints) {
        final columns = constraints.maxWidth < 520
            ? 1
            : maxColumns == 3 && constraints.maxWidth >= 800
                ? 3
                : 2;
        final width =
            (constraints.maxWidth - (columns - 1) * AppTheme.space3) / columns;
        return Wrap(
          spacing: AppTheme.space3,
          runSpacing: AppTheme.space3,
          children: [
            for (final field in fields) SizedBox(width: width, child: field)
          ],
        );
      });

  bool _isPenalty(PagoOption type) =>
      type.name.trim().toLowerCase().replaceAll('ó', 'o') == 'penalizacion';

  Widget _datePicker(
      String label, DateTime? value, ValueChanged<DateTime?> onChanged) {
    return TextFormField(
      key: ValueKey((label, value)),
      initialValue: value == null ? '' : MoneyFormatter.formatDate(value),
      readOnly: true,
      enabled: !_saving,
      decoration: InputDecoration(
        labelText: label,
        floatingLabelBehavior: FloatingLabelBehavior.always,
        hintText: 'Sin fecha',
        suffixIcon: const Icon(Icons.calendar_month_outlined),
      ),
      onTap: () async {
        final date = await showDatePicker(
            context: context,
            initialDate: value ?? DateTime.now(),
            firstDate: DateTime(2000),
            lastDate: DateTime(2100));
        if (mounted && date != null) onChanged(date);
      },
    );
  }

  Widget _section(BuildContext context, String title, List<Widget> children) =>
      Container(
          padding: const EdgeInsets.all(AppTheme.space4),
          decoration: BoxDecoration(
              color: AppTheme.surface,
              border: Border.all(color: AppTheme.line),
              borderRadius: BorderRadius.circular(AppTheme.radius)),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(title, style: Theme.of(context).textTheme.titleMedium),
            const Divider(height: AppTheme.space5),
            ...children
          ]));

  Future<void> _loadExistingNumbers(String? id, UserRole role,
      {bool newContract = false}) async {
    final request = ++_numberRequest;
    if (newContract) {
      _useSuggestedNumber = true;
      _number.clear();
    }
    if (id == null) return;
    setState(() => _existingSchedules = const AsyncLoading());
    try {
      final repository = ref.read(pagosRepositoryProvider);
      final schedules = AppEnv.demoMode
          ? (repository.loadScheduled(role, demoMode: true) ?? [])
              .where((row) => row.contratoId == id)
              .toList()
          : await repository.scheduled(contractId: id);
      if (!mounted || request != _numberRequest) return;
      if (_useSuggestedNumber) {
        final used = schedules.map((row) => row.numeroPago).toSet();
        var suggested = 1;
        while (suggested <= 32767 && used.contains(suggested)) {
          suggested++;
        }
        _number.text = suggested <= 32767 ? '$suggested' : '';
      }
      setState(() => _existingSchedules = AsyncData(schedules));
    } catch (error, stack) {
      if (mounted && request == _numberRequest) {
        setState(() => _existingSchedules = AsyncError(error, stack));
      }
    }
  }

  Widget _scheduleNumbers(UserRole role) {
    final schedules = _existingSchedules;
    if (schedules == null || schedules.isLoading) {
      return const Text('Consultando números de pago registrados…');
    }
    if (schedules.hasError) {
      return Align(
        alignment: Alignment.centerLeft,
        child: TextButton(
          onPressed: () => _loadExistingNumbers(_contractId, role),
          child: const Text('No se consultaron los números. Reintentar'),
        ),
      );
    }
    final rows = schedules.requireValue.toList()
      ..sort((a, b) => a.numeroPago.compareTo(b.numeroPago));
    return Padding(
      padding: const EdgeInsets.only(top: AppTheme.space2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (rows.isNotEmpty)
            Material(
              type: MaterialType.transparency,
              child: ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: Text('Números registrados (${rows.length})'),
                subtitle: const Text(
                    'Para abonar a una obligación existente, usa Pagos recibidos.'),
                children: [
                  for (final row in rows)
                    ListTile(
                      dense: true,
                      title: Text('N.º ${row.numeroPago} · ${row.estado}'),
                      subtitle: Text([
                        if (row.tipoCobroNombre != null) row.tipoCobroNombre!,
                        if (row.saldoPendienteConfirmado case final balance?)
                          'Saldo ${MoneyFormatter.format(balance)}',
                        if (row.pagosRegistrados > 0)
                          '${row.pagosRegistrados} pagos vinculados',
                      ].join(' · ')),
                    ),
                ],
              ),
            ),
          const Text(
              'Número sugerido editable. Confirma que corresponda al nuevo cobro.'),
          ValueListenableBuilder(
            valueListenable: _number,
            builder: (context, value, _) => rows
                    .any((row) => row.numeroPago == int.tryParse(value.text))
                ? const Text(
                    'Este número ya está registrado. Para abonarlo, usa Pagos recibidos.')
                : const SizedBox.shrink(),
          ),
        ],
      ),
    );
  }

  Future<void> _save(UserRole role, List<ContratoModel> contracts,
      PagoOption? chargeType, bool isPenalty) async {
    if (!_formKey.currentState!.validate() || _saving) return;
    if (!AppEnv.demoMode && _due == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('La fecha de vencimiento es obligatoria.')));
      return;
    }
    if (isPenalty && _expected == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Indica la fecha esperada de la penalización.')));
      return;
    }
    final contract =
        contracts.where((item) => item.id == _contractId).firstOrNull;
    if (contract == null) return;
    final raw = _amount.text.trim();
    final amount = raw.isEmpty ? null : Decimal.parse(raw);
    if (!AppEnv.demoMode) {
      setState(() => _saving = true);
      try {
        String date(DateTime value) =>
            '${value.year.toString().padLeft(4, '0')}-${value.month.toString().padLeft(2, '0')}-${value.day.toString().padLeft(2, '0')}';
        await ref.read(pagosRepositoryProvider).createSchedule({
          'contrato_id': contract.id,
          'numero_pago': int.parse(_number.text),
          'fecha_vencimiento': date(_due!),
          if (chargeType != null) 'tipo_cobro_id': chargeType.id,
          if (_expected != null) 'fecha_esperada': date(_expected!),
          if (amount != null) 'monto_esperado': amount.toString(),
          if (_period != null) 'periodo': date(_period!),
          if (isPenalty && _penaltyReason.text.trim().isNotEmpty)
            'motivo_penalizacion': _penaltyReason.text.trim(),
          if (_duplicateReason.text.trim().isNotEmpty)
            'justificacion_duplicado': _duplicateReason.text.trim(),
          if (contract.codigoServicio == 'APD' && _classification != null)
            'clasificacion_tope_apd': _classification,
          if (contract.codigoServicio == 'APD' &&
              _beneficiaryAmount.text.trim().isNotEmpty)
            'monto_recibido_beneficiario_apd': _beneficiaryAmount.text.trim(),
        });
        if (!mounted) return;
        await ref.read(pagosControllerProvider(role).notifier).load();
        if (mounted) context.go('/pagos-programados');
      } catch (error) {
        if (mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(paymentApiMessage(error))));
        }
      } finally {
        if (mounted) setState(() => _saving = false);
      }
      return;
    }
    ref.read(pagosControllerProvider(role).notifier).createScheduled(
        contract: contract,
        number: int.parse(_number.text),
        amount: amount,
        expectedDate: _expected,
        dueDate: _due,
        period: _period);
    context.go('/pagos-programados');
  }
}
