import 'package:decimal/decimal.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../../app/config/env.dart';
import '../../../../app/theme/app_theme.dart';
import '../../../../core/network/api_error_model.dart';
import '../../../../core/platform/file_platform_factory.dart';
import '../../../../core/platform/selected_file.dart';
import '../../../../core/utils/money_formatter.dart';
import '../../../../core/utils/numeric_input.dart';
import '../../../../core/widgets/app_back_button.dart';
import '../../../../core/widgets/app_page_header.dart';
import '../../../../core/widgets/app_searchable_select.dart';
import '../../../../core/widgets/app_state_panel.dart';
import '../../../auth/auth.dart';
import '../../controllers/contrato_options_controller.dart';
import '../../controllers/contratos_controller.dart';
import '../../fixtures/contratos_demo_fixtures.dart';
import '../../models/contract_document_model.dart';
import '../../models/contrato_model.dart';
import '../../models/servicio_model.dart';
import '../../repositories/contratos_repository.dart';
import '../presentation/contractual_calendar.dart';
import '../widgets/contract_edit_fields.dart';
import '../widgets/contract_period_field.dart';

const _demoClients = <({String id, String name})>[
  (id: 'demo-client-1', name: 'Elena Robles Vargas'),
  (id: 'demo-client-2', name: 'Carlos Mendoza Ruiz'),
  (id: 'demo-client-3', name: 'Sofía Ramírez León'),
  (id: 'demo-client-4', name: 'Javier Torres Luna'),
  (id: 'demo-client-5', name: 'María Salgado Pérez'),
];

const _demoAdvisors = <({String id, String name})>[
  (id: 'demo-advisor-1', name: 'Daniela Cruz'),
  (id: 'demo-advisor-2', name: 'Jorge Silva'),
  (id: 'demo-advisor-3', name: 'Mónica Ruiz'),
];

class ContratoFormPage extends ConsumerStatefulWidget {
  const ContratoFormPage({this.contratoId, super.key});

  final String? contratoId;

  @override
  ConsumerState<ContratoFormPage> createState() => _ContratoFormPageState();
}

class _ContratoFormPageState extends ConsumerState<ContratoFormPage> {
  final _formKey = GlobalKey<FormState>();

  final _folioController = TextEditingController();

  final _observationsController = TextEditingController();

  final _dailySalaryController = TextEditingController();

  final _monthlyAmountController = TextEditingController();

  final List<SelectedFile> _documents = [];

  List<ContractPerson> _clients = AppEnv.demoMode ? _demoClients : [];

  List<ContractPerson> _advisors = AppEnv.demoMode ? _demoAdvisors : [];

  List<ServicioModel> _services =
      AppEnv.demoMode ? ContratosDemoFixtures.services : [];

  bool _optionsAvailable = false;

  bool _saving = false;
  bool _documentsReady = false;
  bool _idempotencyReady = false;
  Map<String, dynamic>? _pendingContract;
  String? _pendingActorId;

  String? _selectedClientId = AppEnv.demoMode ? _demoClients.first.id : null;

  int? _selectedServiceId = AppEnv.demoMode ? 40 : null;

  String? _selectedAdvisorId = AppEnv.demoMode ? _demoAdvisors.first.id : null;

  String _saleType = 'Cambaceo';
  int? _saleTypeId;
  List<({int id, String name})> _saleTypes = [];
  String get _effectiveScheme => AppEnv.demoMode
      ? _paymentScheme
      : switch (_selectedService?.clave) {
          'apd' || 'm40-retroactiva' => 'Pago \u00fanico',
          'm10' || 'm40' => 'Mensual',
          null => 'Selecciona servicio',
          _ => 'Sin esquema autorizado',
        };
  String _paymentScheme = 'Mensual';

  String _contractPeriod = '12 meses';

  DateTime? _selectedDate;

  DateTime? _estimatedEndDate;
  bool _manualEndDate = false;

  bool get _hasContractualTerm =>
      ['m10', 'm40'].contains(_selectedService?.clave);

  DateTime? get _minimumEndDate => _hasContractualTerm
      ? contractualMinimumEnd(_selectedDate ?? DateTime.now(), _contractPeriod)
      : null;

  void _syncEstimatedTerm() {
    if (!_hasContractualTerm) {
      _estimatedEndDate = null;
      _manualEndDate = false;
      return;
    }
    final minimum = _minimumEndDate;
    if (minimum == null) {
      if (!_manualEndDate ||
          (_estimatedEndDate != null &&
              contractualDayBefore(
                  _estimatedEndDate!, _selectedDate ?? DateTime.now()))) {
        _estimatedEndDate = null;
        _manualEndDate = false;
      }
    } else if (!_manualEndDate ||
        _estimatedEndDate == null ||
        contractualDayBefore(_estimatedEndDate!, minimum)) {
      _estimatedEndDate = minimum;
      _manualEndDate = false;
    }
  }

  String? _fileError;
  bool _creationUnconfirmed = false;

  String? _initializedContractId;
  ContractEditSession? _editSession;

  @override
  void dispose() {
    _editSession?.dispose();
    _folioController.dispose();

    _observationsController.dispose();

    _dailySalaryController.dispose();

    _monthlyAmountController.dispose();

    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authControllerProvider);

    return auth.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, stackTrace) => const AppStatePanel(
        icon: Icons.lock_outline,
        title: 'No se pudo cargar la sesión',
        message: 'Vuelve a iniciar sesión para continuar.',
      ),
      data: (session) {
        if (session == null) {
          return const AppStatePanel(
            icon: Icons.lock_outline,
            title: 'Inicia sesión para continuar',
            message: 'El formulario requiere una sesión activa.',
          );
        }

        final options = !AppEnv.demoMode && widget.contratoId == null
            ? ref.watch(contratoOptionsProvider(session.role))
            : null;
        if (options != null) {
          final data = options.valueOrNull;

          if (data != null) {
            _clients = data.clients;

            _advisors = data.advisors;

            _services = data.services;

            _saleTypes = data.saleTypes;
            _documentsReady = data.documentsReady;
            _idempotencyReady = data.idempotencyReady;
            if (!_saleTypes.any((e) => e.id == _saleTypeId)) _saleTypeId = null;

            if (!_clients.any((e) => e.id == _selectedClientId)) {
              _selectedClientId = null;
            }

            if (!_advisors.any((e) => e.id == _selectedAdvisorId)) {
              _selectedAdvisorId = null;
            }

            if (!_services.any((e) => e.id == _selectedServiceId)) {
              _selectedServiceId = null;
            }
          }

          _optionsAvailable = !options.isLoading &&
              !options.hasError &&
              data != null &&
              data.advisorMessage == null;
          ref.listen(contratoOptionsProvider(session.role), (_, next) {
            if (next.hasError) {
              ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                content: Text(ApiErrorModel.fromObject(next.error!).message),
              ));
            }
          });
        }

        final AsyncValue<List<ContratoModel>?> state =
            widget.contratoId != null && !AppEnv.demoMode
                ? ref
                    .watch(contratoDetailProvider(widget.contratoId!))
                    .whenData((value) => [value])
                : ref.watch(contratosControllerProvider(session.role));

        return state.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (error, stackTrace) => AppStatePanel(
            icon: Icons.cloud_off_outlined,
            title: 'No se pudo cargar el formulario',
            message: 'Inténtalo de nuevo.',
            action: TextButton.icon(
              onPressed: () {
                if (!AppEnv.demoMode && widget.contratoId != null) {
                  ref.invalidate(contratoDetailProvider(widget.contratoId!));
                } else {
                  ref
                      .read(contratosControllerProvider(session.role).notifier)
                      .load();
                }
              },
              icon: const Icon(Icons.refresh),
              label: const Text('Reintentar'),
            ),
          ),
          data: (contracts) {
            if (contracts == null) {
              return const AppStatePanel(
                icon: Icons.edit_note_outlined,
                title: 'Formulario no disponible',
                message: 'No fue posible cargar la información del contrato.',
              );
            }

            final existing = widget.contratoId == null
                ? null
                : contracts
                    .where((item) => item.id == widget.contratoId)
                    .firstOrNull;

            if (widget.contratoId != null && existing == null) {
              return const AppStatePanel(
                icon: Icons.lock_outline,
                title: 'Contrato no disponible',
                message: '',
              );
            }

            if (existing != null) _initializeEdit(existing);

            return _form(context, session, existing, options);
          },
        );
      },
    );
  }

  void _initializeEdit(ContratoModel contract) {
    if (_initializedContractId == contract.id) return;

    _initializedContractId = contract.id;

    _folioController.text = contract.folio;

    _observationsController.text = contract.observaciones ?? '';
    _editSession?.dispose();
    _editSession =
        ContractEditSession(contract, observations: _observationsController);

    _selectedClientId = contract.clienteId;

    _selectedServiceId = contract.servicioId;

    _selectedAdvisorId = contract.asesorId;

    _selectedDate = contract.fechaContrato;
  }

  Widget _form(
    BuildContext context,
    AuthSessionModel session,
    ContratoModel? existing,
    AsyncValue<ContractOptions>? options,
  ) {
    final editing = existing != null;

    final canEdit = !editing ||
        session.role != UserRole.asesor ||
        (AppEnv.demoMode
            ? existing.assignedToCurrentAdvisor
            : existing.asesorId == session.id);

    if (!canEdit) {
      return const AppStatePanel(
        icon: Icons.lock_outline,
        title: 'No tienes permiso para editar este contrato',
        message:
            'El asesor solo puede actualizar contratos que tiene asignados.',
      );
    }

    final selectedDate = _selectedDate ?? DateTime.now();

    final isAdvisor = session.role == UserRole.asesor;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(AppTheme.space6),
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AppBackButton(
              label: 'Contratos',
              onPressed: () => context.go(
                editing ? '/contratos/${existing.id}' : '/contratos',
              ),
            ),
            AppPageHeader(
              eyebrow: editing ? 'Edición' : null,
              title: editing ? 'Editar contrato' : 'Crear contrato',
              description: editing
                  ? 'Actualiza las observaciones del contrato.'
                  : 'Captura las condiciones generales y específicas del servicio.',
            ),
            const SizedBox(height: AppTheme.space5),
            LayoutBuilder(
              builder: (context, constraints) {
                final wide = constraints.maxWidth >= 980;

                final main = ExcludeFocus(
                  excluding: _saving || _creationUnconfirmed,
                  child: AbsorbPointer(
                    absorbing: _saving || _creationUnconfirmed,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: editing
                          ? [
                              _sectionCard(
                                number: '1',
                                title: 'Edición contractual',
                                description:
                                    'Revisa los campos disponibles antes de guardar.',
                                child: ContractEditFields(
                                    session: _editSession!,
                                    role: session.role,
                                    minLines: 5,
                                    maxLines: 8,
                                    hintText:
                                        'Agrega condiciones o acuerdos relevantes...'),
                              ),
                            ]
                          : [
                              _clientServiceSection(
                                session,
                                isAdvisor: isAdvisor,
                                options: options,
                              ),
                              const SizedBox(height: AppTheme.space4),
                              _generalDataSection(selectedDate),
                              const SizedBox(height: AppTheme.space4),
                              _serviceConditionsSection(),
                              const SizedBox(height: AppTheme.space4),
                              AbsorbPointer(
                                  absorbing:
                                      !AppEnv.demoMode && !_documentsReady,
                                  child: _documentationSection()),
                            ],
                    ),
                  ),
                );

                final summary = _summaryCard(
                  context,
                  session,
                  existing,
                  selectedDate,
                );

                if (!wide) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      main,
                      const SizedBox(height: AppTheme.space4),
                      summary,
                    ],
                  );
                }

                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: main),
                    const SizedBox(width: AppTheme.space4),
                    SizedBox(width: 300, child: summary),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _clientServiceSection(
    AuthSessionModel session, {
    required bool isAdvisor,
    required AsyncValue<ContractOptions>? options,
  }) =>
      _sectionCard(
        number: '1',
        title: 'Cliente y servicio',
        description:
            'Selecciona el cliente, responsable y tipo de contratación.',
        child: _fieldGrid(
          columns: 3,
          fields: [
            _ContractGridItem(
              AppSearchableSelect(
                decoration: const InputDecoration(labelText: 'Cliente'),
                value: _selectedClientId,
                options: [
                  for (final client in _clients)
                    (id: client.id, label: client.name),
                ],
                loading: options?.isLoading == true,
                errorMessage: options?.hasError == true
                    ? ApiErrorModel.fromObject(options!.error!).message
                    : null,
                onRetry: options == null
                    ? null
                    : () =>
                        ref.invalidate(contratoOptionsProvider(session.role)),
                onChanged: _saving
                    ? null
                    : (value) => setState(() => _selectedClientId = value),
                validator: (value) =>
                    value == null ? 'Selecciona Cliente.' : null,
              ),
            ),
            _ContractGridItem(
              isAdvisor
                  ? TextFormField(
                      key: ValueKey(session.name),
                      initialValue: session.name,
                      readOnly: true,
                      decoration: const InputDecoration(labelText: 'Asesor'),
                    )
                  : _dropdown<String>(
                      label: 'Asesor',
                      value: _selectedAdvisorId,
                      values: _advisors
                          .map((item) => (item.id, item.name))
                          .toList(),
                      onChanged: (value) =>
                          setState(() => _selectedAdvisorId = value),
                    ),
            ),
            _ContractGridItem(
              _dropdown<int>(
                label: 'Tipo de servicio',
                value: _selectedServiceId,
                values:
                    _services.map((item) => (item.id, item.nombre)).toList(),
                onChanged: (value) => setState(() {
                  if (value == _selectedServiceId) return;
                  _selectedServiceId = value;
                  _saleTypeId = null;
                  _saleType = 'Cambaceo';
                  _contractPeriod = '12 meses';
                  _dailySalaryController.clear();
                  _monthlyAmountController.clear();
                  _estimatedEndDate = null;
                  _manualEndDate = false;
                  _syncEstimatedTerm();
                }),
              ),
            ),
          ],
        ),
      );

  Widget _generalDataSection(DateTime selectedDate) => _sectionCard(
        number: '2',
        title: 'Datos generales',
        description: 'Define plazo y condiciones de pago del acuerdo.',
        child: _fieldGrid(
          columns: 2,
          fields: [
            _ContractGridItem(_dateField(
              label: 'Fecha de inicio',
              value: selectedDate,
              onChanged: (value) => setState(() {
                _selectedDate = value;
                _syncEstimatedTerm();
              }),
            )),
            _ContractGridItem(
              !AppEnv.demoMode
                  ? TextFormField(
                      key: ValueKey(_effectiveScheme),
                      initialValue: _effectiveScheme,
                      readOnly: true,
                      decoration:
                          const InputDecoration(labelText: 'Esquema de pago'))
                  : _dropdown<String>(
                      label: 'Esquema de pago',
                      value: _paymentScheme,
                      values: const [
                        ('Mensual', 'Mensual'),
                        ('Trimestral', 'Trimestral'),
                        ('Anual', 'Anual'),
                        ('Único', 'Único'),
                      ],
                      onChanged: (value) => setState(
                          () => _paymentScheme = value ?? _paymentScheme),
                    ),
            ),
            _ContractGridItem(
              TextFormField(
                controller: _folioController,
                readOnly: !AppEnv.demoMode,
                maxLength: 50,
                decoration: const InputDecoration(
                  labelText: 'Folio preliminar',
                  hintText: 'Se asignará al crear',
                  counterText: '',
                ),
              ),
            ),
            _ContractGridItem(
              TextFormField(
                controller: _observationsController,
                decoration: const InputDecoration(
                  labelText: 'Observaciones',
                  hintText: 'Agrega condiciones o acuerdos relevantes...',
                ),
              ),
            ),
          ],
        ),
      );

  Widget _saleTypeField() => AppEnv.demoMode
      ? _dropdown<String>(
          label: 'Tipo de venta',
          value: _saleType,
          values: const [('Cambaceo', 'Cambaceo'), ('Marketing', 'Marketing')],
          onChanged: (value) => setState(() => _saleType = value ?? _saleType),
        )
      : DropdownButtonFormField<int>(
          initialValue: _saleTypeId,
          key: ValueKey(
              "$_selectedServiceId-${_saleTypes.map((e) => e.id).join(',')}"),
          decoration: const InputDecoration(labelText: 'Tipo de venta'),
          items: [
            for (final type in _saleTypes)
              DropdownMenuItem(value: type.id, child: Text(type.name))
          ],
          onChanged: (value) => setState(() => _saleTypeId = value),
        );

  Widget _serviceConditionsSection() {
    final service = _selectedService?.nombre ?? 'del servicio';
    final isApd = _selectedService?.clave == 'apd';
    final hasSalary =
        ['m40', 'm40-retroactiva'].contains(_selectedService?.clave);
    return _sectionCard(
      number: '3',
      title: 'Condiciones de $service',
      description: 'Información específica para este tipo de servicio.',
      trailing: _serviceBadge(service),
      child: _fieldGrid(
        columns: 2,
        fields: [
          if (isApd) _ContractGridItem(_saleTypeField(), span: 2),
          if (hasSalary)
            _ContractGridItem(TextFormField(
              controller: _dailySalaryController,
              inputFormatters: [NumericInput(integerDigits: 8)],
              onChanged: (_) => setState(() {}),
              validator: (value) => _optionalMoney(value, integerDigits: 8),
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                labelText: 'Salario diario de cotización',
                prefixText: '\$',
              ),
            )),
          if (_hasContractualTerm) ...[
            _ContractGridItem(ContractPeriodField(
              key: ValueKey(_selectedServiceId),
              period: _contractPeriod,
              start: _selectedDate ?? DateTime.now(),
              onChanged: (value) => setState(() {
                _contractPeriod = value;
                if (value == 'Indefinido' || _minimumEndDate == null) {
                  _manualEndDate = false;
                }
                _syncEstimatedTerm();
              }),
            )),
            _ContractGridItem(_dateField(
              label: 'Fecha de término estimada',
              value: _estimatedEndDate,
              onChanged: (value) => setState(() {
                _estimatedEndDate = value;
                _manualEndDate = value != null;
              }),
            )),
            _ContractGridItem(TextFormField(
              controller: _monthlyAmountController,
              inputFormatters: [NumericInput(integerDigits: 10)],
              validator: (value) => _optionalMoney(value, integerDigits: 10),
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                  labelText: 'Monto mensual', prefixText: '\$'),
            )),
          ],
        ],
      ),
    );
  }

  String? _optionalMoney(String? value, {required int integerDigits}) {
    final amount = value?.trim() ?? '';
    if (amount.isEmpty) return null;
    if (!RegExp(r'^\d+(?:\.\d{1,2})?$').hasMatch(amount)) {
      return 'Captura un importe no negativo con hasta dos decimales.';
    }
    return amount.split('.').first.replaceFirst(RegExp(r'^0+'), '').length >
            integerDigits
        ? 'El importe supera el rango permitido.'
        : null;
  }

  Widget _documentationSection() => _sectionCard(
        number: '4',
        title: 'Documentación',
        description: AppEnv.demoMode
            ? 'Adjunta el contrato firmado y sus anexos.'
            : _documentsReady
                ? 'Archivos privados asociados al contrato despues de crearlo.'
                : 'Pendiente de instalar esquema de documentos contractuales.',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            InkWell(
              onTap: AppEnv.demoMode || _documentsReady ? _pickDocument : null,
              borderRadius: BorderRadius.circular(AppTheme.radiusField),
              child: Container(
                constraints: const BoxConstraints(minHeight: 145),
                padding: const EdgeInsets.all(AppTheme.space5),
                decoration: BoxDecoration(
                  color: AppTheme.canvas,
                  border: Border.all(color: AppTheme.lineStrong),
                  borderRadius: BorderRadius.circular(AppTheme.radiusField),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const CircleAvatar(
                      backgroundColor: AppTheme.secondaryTint,
                      foregroundColor: AppTheme.secondaryDark,
                      child: Icon(Icons.arrow_upward_rounded),
                    ),
                    const SizedBox(height: AppTheme.space2),
                    const Text(
                      'Arrastra los documentos aquí o selecciónalos',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: AppTheme.space1),
                    const Text(
                      'PDF, JPG o PNG · Máximo 10 MiB por archivo',
                      style: TextStyle(color: AppTheme.muted, fontSize: 11),
                    ),
                    const SizedBox(height: AppTheme.space3),
                    OutlinedButton(
                      onPressed: AppEnv.demoMode || _documentsReady
                          ? _pickDocument
                          : null,
                      child: const Text('Seleccionar archivos'),
                    ),
                  ],
                ),
              ),
            ),
            if (_fileError != null)
              Padding(
                padding: const EdgeInsets.only(top: AppTheme.space2),
                child: Text(
                  _fileError!,
                  style: const TextStyle(color: AppTheme.danger),
                ),
              ),
            for (final file in _documents)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.description_outlined),
                title: Text(file.name,
                    maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle:
                    Text('${(file.bytes.lengthInBytes / 1024).ceil()} KB'),
                trailing: IconButton(
                  tooltip: 'Quitar archivo',
                  icon: const Icon(Icons.close),
                  onPressed: () => setState(() => _documents.remove(file)),
                ),
              ),
          ],
        ),
      );

  Widget _summaryCard(
    BuildContext context,
    AuthSessionModel session,
    ContratoModel? existing,
    DateTime selectedDate,
  ) {
    final editing = existing != null;
    final saving = _saving || (_editSession?.saving ?? false);

    final clientName = _selectedClient?.name ?? existing?.clienteNombre ?? '—';

    final serviceName =
        _selectedService?.nombre ?? existing?.servicioNombre ?? '—';

    final advisorName = session.role == UserRole.asesor
        ? session.name
        : _selectedAdvisor?.name ?? existing?.asesorNombre ?? '—';

    return Container(
      padding: const EdgeInsets.all(AppTheme.space4),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        border: Border.all(color: AppTheme.line),
        borderRadius: BorderRadius.circular(AppTheme.radius),
        boxShadow: AppTheme.elevation,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Resumen del contrato',
              style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: AppTheme.space4),
          _summaryLine('Cliente', clientName),
          _summaryLine('Servicio', serviceName),
          _summaryLine('Asesor', advisorName),
          if (!editing) ...[
            if (_hasContractualTerm) ...[
              _summaryLine('Monto mensual',
                  _summaryAmount(_monthlyAmountController, 10)),
              _summaryLine(
                  'Término estimado',
                  _estimatedEndDate == null
                      ? 'Sin fecha registrada'
                      : DateFormat('dd/MM/yyyy').format(_estimatedEndDate!)),
            ],
            if (['m40', 'm40-retroactiva'].contains(_selectedService?.clave))
              _summaryLine(
                  'Salario diario', _summaryAmount(_dailySalaryController, 8)),
            _summaryLine('Esquema', _effectiveScheme),
            _summaryLine(
                'Tipo de venta',
                AppEnv.demoMode
                    ? _saleType
                    : _selectedService?.clave != 'apd'
                        ? 'No aplica'
                        : _saleTypes
                                .where((e) => e.id == _saleTypeId)
                                .firstOrNull
                                ?.name ??
                            'Sin registrar'),
            _summaryLine(
              'Fecha de inicio',
              DateFormat('dd/MM/yyyy', 'es_MX').format(selectedDate),
            ),
          ],
          const SizedBox(height: AppTheme.space3),
          if (editing)
            Container(
              padding: const EdgeInsets.all(AppTheme.space3),
              decoration: BoxDecoration(
                color: AppTheme.warningBackground,
                borderRadius: BorderRadius.circular(AppTheme.radiusField),
                border: Border.all(
                    color: AppTheme.warningBase.withValues(alpha: .35)),
              ),
              child: const Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.warning_amber_rounded,
                      size: 18, color: AppTheme.warning),
                  SizedBox(width: AppTheme.space2),
                  Expanded(
                    child: Text(
                      'Los cambios de condiciones y estado requieren autorización y quedan en el historial.',
                      style: TextStyle(color: AppTheme.warning, fontSize: 11),
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: AppTheme.space4),
          FilledButton(
            onPressed: saving ||
                    (_creationUnconfirmed && _pendingContract == null) ||
                    (!AppEnv.demoMode &&
                        !editing &&
                        _pendingContract == null &&
                        (!_optionsAvailable ||
                            _services.isEmpty ||
                            _clients.isEmpty))
                ? null
                : () => _save(session, existing),
            child: Text(editing
                ? 'Guardar cambios'
                : _creationUnconfirmed && _pendingContract != null
                    ? 'Recuperar alta'
                    : 'Crear contrato'),
          ),
          TextButton(
            onPressed: saving
                ? null
                : () => context
                    .go(editing ? '/contratos/${existing.id}' : '/contratos'),
            child:
                Text(_creationUnconfirmed ? 'Consultar contratos' : 'Cancelar'),
          ),
        ],
      ),
    );
  }

  String _summaryAmount(TextEditingController controller, int digits) {
    final raw = controller.text.trim();
    if (raw.isEmpty) return 'Sin importe capturado';
    if (_optionalMoney(raw, integerDigits: digits) != null) {
      return 'Revisa el importe';
    }
    return MoneyFormatter.format(Decimal.parse(raw));
  }

  Widget _summaryLine(String label, String value) => Padding(
        padding: const EdgeInsets.only(bottom: AppTheme.space3),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Text(label,
                  style: const TextStyle(color: AppTheme.muted, fontSize: 12)),
            ),
            const SizedBox(width: AppTheme.space2),
            Flexible(
              child: Text(value,
                  textAlign: TextAlign.end,
                  style: const TextStyle(
                      fontWeight: FontWeight.w700, fontSize: 12)),
            ),
          ],
        ),
      );

  Widget _sectionCard({
    required String number,
    required String title,
    required String description,
    required Widget child,
    Widget? trailing,
  }) =>
      Container(
        padding: const EdgeInsets.all(AppTheme.space5),
        decoration: BoxDecoration(
          color: AppTheme.surface,
          border: Border.all(color: AppTheme.line),
          borderRadius: BorderRadius.circular(AppTheme.radius),
          boxShadow: AppTheme.elevation,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                CircleAvatar(
                  radius: 14,
                  backgroundColor: AppTheme.accentSoft,
                  foregroundColor: AppTheme.primary,
                  child: Text(number,
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                ),
                const SizedBox(width: AppTheme.space3),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title,
                          style: const TextStyle(fontWeight: FontWeight.w700)),
                      const SizedBox(height: AppTheme.space1),
                      Text(description,
                          style: const TextStyle(
                              color: AppTheme.muted, fontSize: 11)),
                    ],
                  ),
                ),
                if (trailing != null) trailing,
              ],
            ),
            const SizedBox(height: AppTheme.space4),
            child,
          ],
        ),
      );

  Widget _serviceBadge(String label) => Container(
        padding: const EdgeInsets.symmetric(
          horizontal: AppTheme.space3,
          vertical: AppTheme.space2,
        ),
        decoration: BoxDecoration(
          color: AppTheme.infoBackground,
          borderRadius: BorderRadius.circular(AppTheme.radiusPill),
        ),
        child: Text(
          '• $label',
          style: const TextStyle(
            color: AppTheme.info,
            fontSize: 11,
            fontWeight: FontWeight.w700,
          ),
        ),
      );

  Widget _fieldGrid({
    required int columns,
    required List<_ContractGridItem> fields,
  }) =>
      LayoutBuilder(
        builder: (context, constraints) {
          final actualColumns = constraints.maxWidth < 680 ? 1 : columns;

          final gap = AppTheme.space4;

          final cellWidth = (constraints.maxWidth - gap * (actualColumns - 1)) /
              actualColumns;

          return Wrap(
            spacing: gap,
            runSpacing: AppTheme.space3,
            children: [
              for (final field in fields)
                SizedBox(
                  width: actualColumns == 1
                      ? constraints.maxWidth
                      : cellWidth *
                              (field.span > actualColumns
                                  ? actualColumns
                                  : field.span) +
                          gap *
                              ((field.span > actualColumns
                                      ? actualColumns
                                      : field.span) -
                                  1),
                  child: field.child,
                ),
            ],
          );
        },
      );

  Widget _dropdown<T>({
    required String label,
    required T? value,
    required List<(T, String)> values,
    required ValueChanged<T?> onChanged,
  }) =>
      DropdownButtonFormField<T>(
        initialValue: value,
        isExpanded: true,
        decoration: InputDecoration(labelText: label),
        items: [
          for (final item in values)
            DropdownMenuItem<T>(value: item.$1, child: Text(item.$2)),
        ],
        validator: (selected) => selected == null ? 'Selecciona $label.' : null,
        onChanged: !AppEnv.demoMode &&
                (['Tipo de venta', 'Esquema de pago'].contains(label) ||
                    (label == 'Periodo contratado' &&
                        !['m10', 'm40'].contains(_selectedService?.clave)))
            ? null
            : onChanged,
      );

  Widget _dateField({
    required String label,
    required DateTime? value,
    required ValueChanged<DateTime?> onChanged,
  }) =>
      InkWell(
        onTap: !AppEnv.demoMode &&
                label == 'Fecha de término estimada' &&
                !_hasContractualTerm
            ? null
            : () async {
                final picked = await showDatePicker(
                  context: context,
                  initialDate: value ??
                      (!AppEnv.demoMode && label == 'Fecha de término estimada'
                          ? _minimumEndDate ?? _selectedDate ?? DateTime.now()
                          : DateTime.now()),
                  firstDate:
                      !AppEnv.demoMode && label == 'Fecha de término estimada'
                          ? _minimumEndDate ?? _selectedDate ?? DateTime.now()
                          : DateTime(2000),
                  lastDate: DateTime((_minimumEndDate?.year ?? 0) >= 2100
                      ? _minimumEndDate!.year + 1
                      : 2100),
                );

                if (picked != null && mounted) onChanged(picked);
              },
        child: InputDecorator(
          decoration: InputDecoration(labelText: label),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  value == null
                      ? !AppEnv.demoMode &&
                              label == 'Fecha de término estimada' &&
                              !_hasContractualTerm
                          ? 'No aplica'
                          : 'Selecciona una fecha'
                      : DateFormat('dd/MM/yyyy', 'es_MX').format(value),
                  style: TextStyle(
                    color: value == null ? AppTheme.faint : AppTheme.ink,
                  ),
                ),
              ),
              const Icon(Icons.calendar_month_outlined),
            ],
          ),
        ),
      );

  String _creationError(Object error) {
    if (error is DioException && error.response?.statusCode == 409) {
      final data = error.response?.data;
      if (data is Map &&
          const {
            'CLIENTE_CON_CONTRATO_ACTIVO',
            'CONTRATO_ANTERIOR_SIN_CIERRE',
            'CONTRATO_ANTERIOR_CON_PENDIENTES',
          }.contains(data['codigo']) &&
          data['message'] is String) {
        return data['message'] as String;
      }
    }
    return ApiErrorModel.fromObject(error).message;
  }

  Future<void> _pickDocument() async {
    final file = await createFilePlatform().chooseFile(allowPng: true);

    if (!mounted || file == null) return;

    if (!AppEnv.demoMode) {
      try {
        contractFileMime(file);
      } catch (error) {
        setState(() => _fileError = error.toString());
        return;
      }
    }
    final extension = file.name.split('.').last.toLowerCase();

    final validExtension = {'pdf', 'jpg', 'jpeg', 'png'}.contains(extension);

    final validSize = file.bytes.lengthInBytes <= 10 * 1024 * 1024;

    setState(() {
      if (!validExtension) {
        _fileError = 'Solo se permiten archivos PDF, JPG o PNG.';
      } else if (!validSize) {
        _fileError = 'El archivo no puede superar 10 MiB.';
      } else {
        _fileError = null;

        _documents.add(file);
      }
    });
  }

  Future<void> _save(
    AuthSessionModel session,
    ContratoModel? existing,
  ) async {
    if (_saving ||
        (_creationUnconfirmed && _pendingContract == null) ||
        (_pendingContract == null &&
            !(_formKey.currentState?.validate() ?? false))) {
      return;
    }
    if (_pendingContract != null && _pendingActorId != session.id) return;
    if (existing != null) {
      setState(() => _saving = true);
      try {
        final saved = await _editSession!.save(context, ref, session.role);
        if (saved && mounted) context.go('/contratos/${existing.id}');
      } finally {
        if (mounted) setState(() => _saving = false);
      }
      return;
    }

    if (!AppEnv.demoMode) {
      setState(() => _saving = true);

      try {
        final controller =
            ref.read(contratosControllerProvider(session.role).notifier);

        final payload = _pendingContract ??
            <String, dynamic>{
              if (_idempotencyReady) 'solicitud_id': newContractRequestId(),
              'cliente_id': _selectedClientId,
              'servicio_id': _selectedServiceId,
              if (session.role != UserRole.asesor)
                'asesor_id': _selectedAdvisorId,
              'fecha_contrato': DateFormat('yyyy-MM-dd')
                  .format(_selectedDate ?? DateTime.now()),
              if (_selectedService?.clave == 'apd' && _saleTypeId != null)
                'tipo_venta_id': _saleTypeId,
              'observaciones': _nullable(_observationsController.text),
              if (['m40', 'm40-retroactiva']
                      .contains(_selectedService?.clave) &&
                  _dailySalaryController.text.trim().isNotEmpty)
                'salario_diario': _dailySalaryController.text.trim(),
              if (['m10', 'm40'].contains(_selectedService?.clave)) ...{
                if (_contractPeriod != 'Indefinido' &&
                    int.tryParse(_contractPeriod.split(' ').first) != null)
                  'cantidad_pagos': int.parse(_contractPeriod.split(' ').first),
              },
              if (['apd', 'm40-retroactiva'].contains(_selectedService?.clave))
                'cantidad_pagos': 1,
              if (['m10', 'm40'].contains(_selectedService?.clave)) ...{
                if (_monthlyAmountController.text.trim().isNotEmpty)
                  'monto_mensual': _monthlyAmountController.text.trim(),
                'periodo_contrato': _contractPeriod,
                'plazo_indefinido': _contractPeriod == 'Indefinido',
                if (_estimatedEndDate != null)
                  'fecha_termino_estimada':
                      DateFormat('yyyy-MM-dd').format(_estimatedEndDate!),
              },
            };
        if (payload.containsKey('solicitud_id')) {
          _pendingContract = payload;
          _pendingActorId = session.id;
        }
        final contract = await controller.create(payload);

        if (!mounted) return;
        if (_documents.isNotEmpty) {
          final repository = ref.read(contratosRepositoryProvider);
          repository.retainPendingDocuments(contract.id,
              [for (final file in _documents) PendingContractDocument(file)]);
          try {
            await repository.retryDocuments(contract.id);
          } catch (_) {
            if (mounted) {
              ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                  content: Text(
                      'Contrato creado. Hay documentos pendientes; reintenta desde el detalle.')));
            }
          }
        }
        if (!mounted) return;
        ref.invalidate(contratoDetailProvider(contract.id));

        context.go('/contratos/${contract.id}');
      } catch (error) {
        if (mounted) {
          final status =
              error is DioException ? error.response?.statusCode : null;
          _creationUnconfirmed = error is FormatException ||
              error is TypeError ||
              error is DioException &&
                  (status == null || status == 408 || status >= 500);
          if (!_creationUnconfirmed) {
            _pendingContract = null;
            _pendingActorId = null;
          }
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
              content: Text(_creationUnconfirmed
                  ? _pendingContract == null
                      ? 'No se pudo confirmar el alta. Consulta Contratos antes de volver a registrarlo.'
                      : 'No se pudo confirmar el alta. Recupera la misma solicitud para continuar.'
                  : _creationError(error))));
        }
      } finally {
        if (mounted) setState(() => _saving = false);
      }

      return;
    }

    final controller =
        ref.read(contratosControllerProvider(session.role).notifier);

    final client = _selectedClient;

    final service = _selectedService;

    if (client == null || service == null) return;

    final advisor = session.role == UserRole.asesor ? null : _selectedAdvisor;

    final contract = controller.createDemo(
      clienteId: client.id,
      clienteNombre: client.name,
      servicioId: service.id,
      folio: _folioController.text.trim().isEmpty
          ? 'Sin folio (demo)'
          : _folioController.text.trim(),
      fechaContrato: _selectedDate ?? DateTime.now(),
      estadoContratoId: 1,
      estadoNombre: 'Activo',
      cantidadPagos: _paymentCount,
      observaciones: _nullable(_observationsController.text),
      currentUserId: session.id,
      currentUserName: session.name,
      advisorId: advisor?.id,
      advisorName: advisor?.name,
      documentos: List.unmodifiable(_documents),
      periodoContrato: _hasContractualTerm ? _contractPeriod : null,
      fechaTerminoEstimada: _estimatedEndDate,
      plazoIndefinido:
          _hasContractualTerm ? _contractPeriod == 'Indefinido' : null,
    );

    context.go('/contratos/${contract.id}');
  }

  int get _paymentCount => switch (_paymentScheme) {
        'Trimestral' => 4,
        'Anual' || 'Único' => 1,
        _ => 12,
      };

  ({String id, String name})? get _selectedClient {
    for (final client in _clients) {
      if (client.id == _selectedClientId) return client;
    }

    return null;
  }

  ({String id, String name})? get _selectedAdvisor {
    for (final advisor in _advisors) {
      if (advisor.id == _selectedAdvisorId) return advisor;
    }

    return null;
  }

  ServicioModel? get _selectedService {
    for (final service in _services) {
      if (service.id == _selectedServiceId) return service;
    }

    return null;
  }

  String? _nullable(String value) => value.trim().isEmpty ? null : value.trim();
}

class _ContractGridItem {
  const _ContractGridItem(this.child, {this.span = 1});

  final Widget child;

  final int span;
}
