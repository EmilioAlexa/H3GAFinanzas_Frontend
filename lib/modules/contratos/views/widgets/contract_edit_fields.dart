import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../app/config/env.dart';
import '../../../../app/theme/app_theme.dart';
import '../../../../core/network/api_error_model.dart';
import '../../../../core/widgets/app_dialog.dart';
import '../../../auth/auth.dart';
import '../../controllers/contratos_controller.dart';
import '../../models/contract_state_change.dart';
import '../../models/contrato_model.dart';
import '../../repositories/contratos_repository.dart';
import 'contract_correction_fields.dart';

final contractStateAvailabilityProvider = FutureProvider.autoDispose
    .family<bool, String>((ref, id) =>
        ref.watch(contratosRepositoryProvider).stateChangeAvailable(id));

/// Shared edit state and submission rules for the existing modal and route.
class ContractEditSession extends ChangeNotifier {
  ContractEditSession(ContratoModel contract,
      {TextEditingController? observations})
      : contractId = contract.id,
        currentState = contract.estadoNombre,
        targetState = contract.estadoNombre,
        observations = observations ??
            TextEditingController(text: contract.observaciones ?? ''),
        _ownsObservations = observations == null,
        _savedObservations = contract.observaciones?.trim() {
    if (_savedObservations?.isEmpty == true) {
      _savedObservations = null;
    }
  }
  final String contractId;
  final TextEditingController observations;
  final reason = TextEditingController();
  final correction = ContractCorrectionDraft();
  final bool _ownsObservations;
  String? _savedObservations;
  String currentState;
  String targetState;
  bool saving = false;
  bool _disposed = false;
  ContractStateChange? _operation;

  void selectState(String? value) {
    if (value == null || value == targetState) return;
    targetState = value;
    reason.clear();
    notifyListeners();
  }

  String? _normalized(String value) =>
      value.trim().isEmpty ? null : value.trim();

  Future<bool> save(BuildContext context, WidgetRef ref, UserRole role) async {
    if (saving) return false;
    final changing = targetState != currentState;
    if (changing && (AppEnv.demoMode || role == UserRole.asesor)) return false;
    saving = true;
    notifyListeners();
    final container = ProviderScope.containerOf(context, listen: false);
    final controller = ref.read(contratosControllerProvider(role).notifier);
    var stateSaved = false;
    var conditionsSaved = false;
    final correcting = correction.dirty;
    var correctingNow = false;
    try {
      if (changing) {
        final confirmed = await showDialog<bool>(
            context: context,
            builder: (dialogContext) => AppDialog(
                  title: 'Confirmar cambio de estado',
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(dialogContext, false),
                        child: const Text('Volver')),
                    FilledButton(
                        onPressed: () => Navigator.pop(dialogContext, true),
                        child: const Text('Confirmar cambio')),
                  ],
                  child: Text(
                      '${targetState == 'Finalizado' ? 'Confirma que el servicio ha concluido. ' : ''}'
                      'El contrato pasará de $currentState a $targetState. No podrá reabrirse desde esta edición. '
                      'Esto no cobra ni cancela obligaciones, pagos o comisiones. El contrato dejará de formar parte de la cartera activa de la tarjeta de saldo.'),
                ));
        if (confirmed != true || !context.mounted) return false;
      }
      if (correcting) {
        correctingNow = true;
        final options = await controller.correctConditions(
            contractId, correction.payload());
        conditionsSaved = true;
        if (options != null) correction.initialize(options, force: true);
        container.invalidate(contractCorrectionOptionsProvider(contractId));
        container.invalidate(contratoDetailProvider(contractId));
        correctingNow = false;
      }
      if (changing) {
        final motive =
            targetState == 'Cancelado' ? _normalized(reason.text) : null;
        if (_operation?.state != targetState || _operation?.reason != motive) {
          _operation = ContractStateChange(state: targetState, reason: motive);
        }
        final updated = await controller.changeState(contractId, _operation!);
        currentState = updated.estadoNombre;
        targetState = updated.estadoNombre;
        stateSaved = true;
        container.invalidate(contratoDetailProvider(contractId));
        container.invalidate(contractStateAvailabilityProvider(contractId));
      }
      final notes = _normalized(observations.text);
      if (notes != _savedObservations) {
        await controller.updateObservations(contractId, notes);
        _savedObservations = notes;
        container.invalidate(contratoDetailProvider(contractId));
      }
      return true;
    } catch (error) {
      if (correctingNow && error is DioException && error.response != null) {
        correction.reject();
        container.invalidate(contractCorrectionOptionsProvider(contractId));
      }
      if (context.mounted) {
        var message = ApiErrorModel.fromObject(error).message;
        if (error is DioException && error.response?.data is Map) {
          final backend = (error.response!.data as Map)['message'];
          if (backend is String && backend.isNotEmpty) message = backend;
        }
        if (conditionsSaved && !stateSaved) {
          message =
              'Se guardaron las condiciones, pero no se completaron los demás cambios. $message';
        }
        if (stateSaved) {
          message =
              'El estado cambió a $currentState, pero no se guardaron las observaciones. $message';
        }
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(message)));
      }
      return false;
    } finally {
      saving = false;
      if (!_disposed) notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    if (_ownsObservations) observations.dispose();
    reason.dispose();
    correction.dispose();
    super.dispose();
  }
}

class ContractEditFields extends ConsumerWidget {
  const ContractEditFields(
      {required this.session,
      required this.role,
      this.minLines = 4,
      this.maxLines = 7,
      this.hintText,
      super.key});
  final ContractEditSession session;
  final UserRole role;
  final int minLines, maxLines;
  final String? hintText;
  @override
  Widget build(BuildContext context, WidgetRef ref) => ListenableBuilder(
        listenable: session,
        builder: (context, _) {
          final administrative = role != UserRole.asesor && !AppEnv.demoMode;
          final active = session.currentState == 'Activo';
          final availability = administrative && active
              ? ref.watch(contractStateAvailabilityProvider(session.contractId))
              : null;
          return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (!AppEnv.demoMode) ...[
                  Text('Estado actual: ${session.currentState}',
                      style: Theme.of(context).textTheme.titleSmall),
                  const SizedBox(height: 12),
                  if (administrative && active) ...[
                    DropdownButtonFormField<String>(
                      key: const Key('contract-edit-state'),
                      initialValue: session.targetState,
                      isExpanded: true,
                      decoration: InputDecoration(
                          labelText: 'Estado contractual',
                          helperText: availability?.valueOrNull == true
                              ? null
                              : 'El cambio de estado aún no está disponible.'),
                      items: [
                        for (final name in [
                          'Activo',
                          'Finalizado',
                          'Cancelado'
                        ])
                          DropdownMenuItem(value: name, child: Text(name))
                      ],
                      onChanged:
                          availability?.valueOrNull == true && !session.saving
                              ? session.selectState
                              : null,
                    ),
                    if (session.targetState == 'Cancelado') ...[
                      const SizedBox(height: 12),
                      TextFormField(
                          controller: session.reason,
                          enabled: !session.saving,
                          maxLength: 1000,
                          decoration: const InputDecoration(
                              labelText: 'Motivo de cancelación',
                              errorMaxLines: 2),
                          validator: (value) =>
                              value == null || value.trim().isEmpty
                                  ? 'Indica el motivo de cancelación.'
                                  : null),
                    ],
                    const SizedBox(height: 16),
                  ],
                ],
                if (administrative)
                  ContractCorrectionFields(
                      id: session.contractId,
                      draft: session.correction,
                      saving: session.saving),
                if (administrative) const Divider(height: AppTheme.space5),
                TextFormField(
                    controller: session.observations,
                    enabled: !session.saving,
                    minLines: minLines,
                    maxLines: maxLines,
                    decoration: InputDecoration(
                        labelText: 'Observaciones', hintText: hintText)),
              ]);
        },
      );
}

class ContractEditDialog extends ConsumerStatefulWidget {
  const ContractEditDialog(
      {required this.contract, required this.role, super.key});
  final ContratoModel contract;
  final UserRole role;
  @override
  ConsumerState<ContractEditDialog> createState() => _ContractEditDialogState();
}

class _ContractEditDialogState extends ConsumerState<ContractEditDialog> {
  final form = GlobalKey<FormState>();
  late final session = ContractEditSession(widget.contract);
  @override
  void dispose() {
    session.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: session,
      builder: (context, _) => AppDialog(
            title: 'Editar contrato',
            description: 'Solo los campos autorizados del contrato.',
            actions: [
              TextButton(
                  onPressed:
                      session.saving ? null : () => Navigator.pop(context),
                  child: const Text('Cancelar')),
              FilledButton(
                  onPressed: session.saving
                      ? null
                      : () async {
                          if (!form.currentState!.validate()) return;
                          final saved =
                              await session.save(context, ref, widget.role);
                          if (saved && context.mounted) Navigator.pop(context);
                        },
                  child: const Text('Guardar')),
            ],
            child: Form(
                key: form,
                child: ContractEditFields(session: session, role: widget.role)),
          ));
}
