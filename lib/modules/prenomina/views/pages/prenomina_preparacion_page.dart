import 'package:decimal/decimal.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/config/env.dart';
import '../../../../app/theme/app_theme.dart';
import '../../../../core/network/api_error_model.dart';
import '../../../../core/network/finanzas_api.dart';
import '../../../../core/utils/financial_date_format.dart';
import '../../../../core/utils/money_formatter.dart';
import '../../../../core/widgets/app_back_button.dart';
import '../../../../core/widgets/app_badge.dart';
import '../../../../core/widgets/app_metric_card.dart';
import '../../../../core/widgets/app_page_header.dart';
import '../../../../core/widgets/app_state_panel.dart';
import '../../../auth/controllers/auth_controller.dart';
import '../../../auth/models/user_role_model.dart';
import '../../controllers/prenomina_controller.dart';
import '../../fixtures/prenomina_demo_fixtures.dart';
import '../../models/prenomina_cut_model.dart';
import '../../models/prenomina_model.dart';
import '../../models/prenomina_movement_model.dart';
import '../prenomina_status.dart';

class PrenominaPreparacionPage extends ConsumerStatefulWidget {
  const PrenominaPreparacionPage({required this.cutId, super.key});

  final String cutId;

  @override
  ConsumerState<PrenominaPreparacionPage> createState() =>
      _PrenominaPreparacionPageState();
}

class _PrenominaPreparacionPageState
    extends ConsumerState<PrenominaPreparacionPage> {
  bool _generating = false;
  ({
    PrenominaCutModel cut,
    List<PrenominaModel> items,
    String? block,
    Map<String, dynamic> payroll
  })? _preview;
  int _loadSequence = 0;
  String? _loadError;
  @override
  void initState() {
    super.initState();
    if (!AppEnv.demoMode) _loadReal();
  }

  @override
  void didUpdateWidget(covariant PrenominaPreparacionPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!AppEnv.demoMode && oldWidget.cutId != widget.cutId) {
      _preview = null;
      _loadReal();
    }
  }

  Future<void> _loadReal() async {
    final sequence = ++_loadSequence;
    if (_loadError != null) setState(() => _loadError = null);
    final api = ref.read(finanzasApiProvider);
    try {
      final result = await api
          .detail('/finanzas/cortes/${widget.cutId}/prenomina/preparacion');
      if (!mounted || sequence != _loadSequence) return;
      final parsed = _parsePreview(result);
      if (!mounted || sequence != _loadSequence) return;
      setState(() {
        _preview = parsed;
      });
    } catch (error) {
      if (mounted && sequence == _loadSequence) {
        setState(() => _loadError = _preparationMessage(error));
      }
    }
  }

  String _preparationMessage(Object error) {
    if (error is FormatException || error is TypeError) {
      return 'La respuesta de prenómina está incompleta.';
    }
    if (error is DioException) {
      switch (error.response?.statusCode) {
        case 404:
          return 'No se encontró el corte. Vuelve al listado de prenómina.';
        case 400:
        case 409:
          final message = apiMap(error.response?.data)['message'];
          if (message is String && message.isNotEmpty) return message;
      }
    }
    return ApiErrorModel.fromObject(error).message;
  }

  ({
    PrenominaCutModel cut,
    List<PrenominaModel> items,
    String? block,
    Map<String, dynamic> payroll
  }) _parsePreview(Map<String, dynamic> preview) {
    final rawCut = apiMap(preview['corte']);
    final groups = preview['por_receptor'];
    final movements = preview['movimientos'];
    final operations = preview['comisiones_elegibles'];
    final payroll = apiMap(preview['prenomina']);
    if (rawCut.isEmpty ||
        groups is! List ||
        movements is! List ||
        operations is! int) {
      throw const FormatException('Vista previa de prenómina incompleta');
    }
    final cut = PrenominaCutModel(
      id: widget.cutId,
      name: apiText(rawCut['numero_corte']),
      period: FinancialDateFormat.cutPeriod(
          rawCut['fecha_inicio'], rawCut['fecha_fin']),
      status: apiText(rawCut['estado']),
      people: groups.length,
      operations: operations,
      total: Decimal.parse(apiText(preview['total_referencial'])),
      generated: payroll.isNotEmpty,
    );
    final byId = {
      for (final row in movements.map(apiMap)) apiText(row['comision_id']): row
    };
    final items = groups.map((raw) {
      final group = apiMap(raw);
      final memberIds = group['comision_ids'];
      if (memberIds is! List || memberIds.any((id) => !byId.containsKey(id))) {
        throw const FormatException('Partidas de prenómina incompletas');
      }
      return PrenominaModel(
        id: apiText(group['id']),
        cutId: cut.id,
        cutName: cut.name,
        period: cut.period,
        recipientId: apiText(group['receptor_cliente_id'] ??
            group['beneficiario_id'] ??
            group['receptor_dispersion_id']),
        recipient: apiText(group['receptor']),
        position: apiText(group['destino']),
        status:
            cut.generated ? apiText(payroll['estado']) : 'Pendiente de generar',
        backendTotal: Decimal.parse(apiText(group['monto_referencial'])),
        movements: memberIds.map((id) {
          final movement = byId[id]!;
          final payment = apiMap(movement['pago']);
          final contract = apiText(apiMap(payment['contratos'])['folio']);
          final receipt = payment['folio_recibo'] ?? payment['referencia_pago'];
          return PrenominaMovementModel(
            id: apiText(id),
            payment: apiText(payment['id']),
            receipt: receipt as String?,
            paidAt: payment['fecha_pago'] as String?,
            contract: contract,
            saleType: apiText(movement['concepto']),
            percentage: Decimal.parse(apiText(movement['porcentaje_aplicado'])),
            baseAmount: Decimal.parse(apiText(movement['monto_base'])),
            commissionAmount:
                Decimal.parse(apiText(movement['monto_referencial'])),
            commissionStatus: movement['estado_comision'] as String?,
            status: cut.generated ? 'Incluida' : 'Elegible',
          );
        }).toList(),
      );
    }).toList();
    return (
      cut: cut,
      items: items,
      block: preview['impedimento_generacion'] as String?,
      payroll: payroll
    );
  }

  final _observations = TextEditingController();

  @override
  void dispose() {
    _observations.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!AppEnv.demoMode && _loadError != null) {
      return AppStatePanel(
          icon: Icons.error_outline,
          title: 'No se pudo preparar',
          message: _loadError!,
          action: TextButton(
              onPressed: _loadReal, child: const Text('Reintentar')));
    }
    if (!AppEnv.demoMode && _preview == null) {
      return const Center(child: CircularProgressIndicator());
    }
    final cut = AppEnv.demoMode
        ? PrenominaDemoFixtures.cuts
            .where((cut) => cut.id == widget.cutId)
            .firstOrNull
        : _preview?.cut;
    if (cut == null) {
      return const AppStatePanel(
        icon: Icons.search_off_outlined,
        title: 'No se encontró el corte',
        message: 'Vuelve al listado de prenómina.',
      );
    }
    final state = AppEnv.demoMode
        ? ref.watch(prenominaControllerProvider)
        : const AsyncData<List<PrenominaModel>?>([]);
    return state.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, stack) => const AppStatePanel(
        icon: Icons.error_outline,
        title: 'No se pudo preparar la prenómina',
        message: 'Inténtalo de nuevo.',
      ),
      data: (allItems) {
        if (allItems == null) {
          return const AppStatePanel(
            icon: Icons.link_off_outlined,
            title: 'Preparación no disponible',
            message: 'No fue posible cargar la preparación de prenómina.',
          );
        }
        final items = AppEnv.demoMode
            ? ref.read(prenominaControllerProvider.notifier).forCut(cut.id)
            : _preview!.items;
        final generated = AppEnv.demoMode
            ? items.isNotEmpty &&
                items.every((item) => item.status == 'Preparada')
            : cut.generated;
        final total = AppEnv.demoMode
            ? items.fold(Decimal.zero, (sum, item) => sum + item.total)
            : cut.total;
        return SingleChildScrollView(
          padding: const EdgeInsets.all(AppTheme.space6),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            AppBackButton(
              label: 'Prenómina',
              onPressed: () => context.go('/prenomina'),
            ),
            AppPageHeader(
              eyebrow: 'Corte ${cut.name}',
              title: generated
                  ? 'Prenómina del corte'
                  : 'Preparación de prenómina',
              description: AppEnv.demoMode
                  ? cut.period
                  : '${cut.period} · Corte ${cut.status}',
            ),
            LayoutBuilder(builder: (context, constraints) {
              final cards = [
                AppMetricCard(
                  label: 'Receptores',
                  value:
                      '${items.map((item) => item.recipientId).where((id) => id.isNotEmpty).toSet().length}',
                  detail: 'Personas y receptores externos',
                  icon: Icons.people_outline,
                ),
                AppMetricCard(
                  label: generated
                      ? 'Movimientos incluidos'
                      : 'Movimientos elegibles',
                  value:
                      '${items.fold<int>(0, (sum, item) => sum + item.movements.length)}',
                  icon: Icons.receipt_long_outlined,
                  tone: AppMetricTone.info,
                ),
                AppMetricCard(
                  label: generated ? 'Total referencial' : 'Total estimado',
                  value: MoneyFormatter.format(total),
                  detail: 'MXN · Referencial',
                  icon: Icons.account_balance_wallet_outlined,
                  tone: AppMetricTone.accent,
                ),
              ];
              if (constraints.maxWidth < 600) {
                return Column(children: [
                  for (final card in cards) ...[
                    card,
                    const SizedBox(height: AppTheme.space3),
                  ],
                ]);
              }
              return IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var index = 0; index < cards.length; index++) ...[
                      Expanded(child: cards[index]),
                      if (index != cards.length - 1)
                        const SizedBox(width: AppTheme.space3),
                    ],
                  ],
                ),
              );
            }),
            const SizedBox(height: AppTheme.space4),
            _reviewPanel(items),
            const SizedBox(height: AppTheme.space4),
            if (generated && !AppEnv.demoMode) ...[
              _existingPayrollPanel(_preview!.payroll),
            ] else if (items.isNotEmpty &&
                (AppEnv.demoMode || _preview!.block == null))
              _generationPanel(generated),
          ]),
        );
      },
    );
  }

  Widget _reviewPanel(List<PrenominaModel> items) {
    final totals = <String, Decimal>{};
    for (final item in items.where((item) => item.recipientId.isNotEmpty)) {
      totals.update(item.recipientId, (amount) => amount + item.total,
          ifAbsent: () => item.total);
    }
    return Material(
      color: AppTheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTheme.radius),
        side: const BorderSide(color: AppTheme.line),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.all(AppTheme.space4),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Revisión de movimientos',
                style: Theme.of(context).textTheme.titleLarge),
            Text(items.isEmpty
                ? _preview?.block ??
                    'Este corte todavía no contiene movimientos elegibles para Prenómina.'
                : 'Consulta los receptores y los importes del corte.'),
          ]),
        ),
        for (final recipient in items)
          ExpansionTile(
            title: Text(recipient.recipient,
                style: const TextStyle(fontWeight: FontWeight.w700)),
            subtitle: Text([
              '${recipient.position} · ${recipient.movements.length} movimientos · ${MoneyFormatter.format(recipient.total)}',
              if (totals[recipient.recipientId] case final Decimal total
                  when !AppEnv.demoMode && total != recipient.total)
                'Total del receptor: ${MoneyFormatter.format(total)}',
            ].join('\n')),
            trailing: AppBadge(
              label: recipient.status,
              tone: prenominaTone(recipient.status),
            ),
            children: [
              for (final movement in recipient.movements)
                ListTile(
                  title: Text(movement.receipt?.isNotEmpty == true
                      ? movement.receipt!
                      : movement.contract.isNotEmpty
                          ? 'Contrato ${movement.contract}'
                          : 'Pago asociado'),
                  subtitle: Text(
                      '${movement.contract} · ${movement.saleType} · Base ${MoneyFormatter.format(movement.baseAmount)}'),
                  trailing: Text(
                      MoneyFormatter.format(movement.commissionAmount),
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                ),
            ],
          ),
      ]),
    );
  }

  Widget _existingPayrollPanel(Map<String, dynamic> payroll) {
    final status = apiText(payroll['estado']);
    final session = ref.watch(authControllerProvider).valueOrNull;
    final canManage = session?.role == UserRole.administrador ||
        session?.role == UserRole.administradorFinanciero;
    final id = apiText(payroll['id']);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: AppTheme.space3,
          runSpacing: AppTheme.space2,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            AppBadge(
              label: 'Prenómina: $status',
              tone: prenominaTone(status),
            ),
            AppBadge(
              label: 'Corte: ${_preview!.cut.status}',
              tone: AppBadgeTone.neutral,
            ),
            Text(
                'Generada: ${FinancialDateFormat.instant(payroll['creado_en'])}'),
          ],
        ),
        if (apiText(payroll['observaciones']).isNotEmpty) ...[
          const SizedBox(height: AppTheme.space2),
          Text('Observaciones: ${apiText(payroll['observaciones'])}'),
        ],
        if (canManage && id.isNotEmpty && status == 'En preparación') ...[
          const SizedBox(height: AppTheme.space3),
          Wrap(
            spacing: AppTheme.space2,
            runSpacing: AppTheme.space2,
            children: [
              OutlinedButton.icon(
                onPressed:
                    _generating ? null : () => _editObservations(payroll),
                icon: const Icon(Icons.edit_note_outlined),
                label: const Text('Editar observaciones'),
              ),
              FilledButton.icon(
                onPressed:
                    _generating ? null : () => _confirmGenerated(payroll),
                icon: const Icon(Icons.check_circle_outline),
                label: const Text('Marcar como Generada'),
              ),
              TextButton.icon(
                onPressed: _generating ? null : () => _cancel(payroll),
                icon: const Icon(Icons.cancel_outlined),
                label: const Text('Cancelar Prenómina'),
              ),
            ],
          ),
        ],
        if (canManage && id.isNotEmpty && status == 'Cancelada') ...[
          const SizedBox(height: AppTheme.space3),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              onPressed: _generating ? null : () => _reactivate(payroll),
              icon: const Icon(Icons.restore),
              label: const Text('Reactivar Prenómina'),
            ),
          ),
        ],
      ],
    );
  }

  Future<void> _confirmGenerated(Map<String, dynamic> payroll) async {
    if (await _confirmAction(
      'Marcar como Generada',
      'Se conservarán el mismo registro, corte, partidas e importes.',
    )) {
      await _performPayrollAction(
        () => ref.read(prenominaControllerProvider.notifier).markGenerated(
              apiText(payroll['id']),
            ),
      );
    }
  }

  Future<void> _cancel(Map<String, dynamic> payroll) async {
    if (await _confirmAction(
      'Cancelar Prenómina',
      'Se conservarán el mismo registro, corte, partidas e importes.',
    )) {
      await _performPayrollAction(
        () => ref.read(prenominaControllerProvider.notifier).cancel(
              apiText(payroll['id']),
            ),
      );
    }
  }

  Future<void> _reactivate(Map<String, dynamic> payroll) async {
    if (await _confirmAction(
      'Reactivar Prenómina',
      'Se reutilizará el mismo registro si el corte y las partidas siguen vinculados.',
    )) {
      await _performPayrollAction(
        () => ref.read(prenominaControllerProvider.notifier).reactivate(
              apiText(payroll['id']),
            ),
      );
    }
  }

  Future<void> _editObservations(Map<String, dynamic> payroll) async {
    final observations = TextEditingController(
      text: apiText(payroll['observaciones']),
    );
    final accepted = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Editar observaciones'),
        content: TextField(
          controller: observations,
          maxLength: 2000,
          maxLines: 4,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Guardar'),
          ),
        ],
      ),
    );
    if (accepted == true && mounted) {
      await _performPayrollAction(
        () => ref.read(prenominaControllerProvider.notifier).updateObservations(
              apiText(payroll['id']),
              observations: observations.text.trim().isEmpty
                  ? null
                  : observations.text.trim(),
              expectedObservations: payroll['observaciones'] as String?,
            ),
      );
    }
    observations.dispose();
  }

  Future<bool> _confirmAction(String title, String message) async =>
      await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(title),
          content: Text(message),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Confirmar'),
            ),
          ],
        ),
      ) ==
      true;

  Future<void> _performPayrollAction(Future<void> Function() action) async {
    if (_generating) return;
    setState(() => _generating = true);
    try {
      await action();
      if (!mounted) return;
      await _loadReal();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Prenómina actualizada.')),
      );
    } catch (error) {
      if (!mounted) return;
      final response = error is DioException ? error.response : null;
      final message =
          response == null ? null : apiMap(response.data)['message'];
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(message is String && message.isNotEmpty
              ? message
              : _preparationMessage(error)),
        ),
      );
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  Widget _generationPanel(bool generated) => Container(
        padding: const EdgeInsets.all(AppTheme.space4),
        decoration: BoxDecoration(
          color: AppTheme.surface,
          borderRadius: BorderRadius.circular(AppTheme.radius),
          border: Border.all(color: AppTheme.line),
        ),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Generar prenómina',
              style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: AppTheme.space2),
          const AppBadge(label: 'En preparación', tone: AppBadgeTone.info),
          const SizedBox(height: AppTheme.space3),
          TextField(
            controller: _observations,
            maxLength: 2000,
            maxLines: 3,
            enabled: !generated,
            decoration: const InputDecoration(
              labelText: 'Observaciones',
              hintText: 'Opcional · máximo 2,000 caracteres',
            ),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton.icon(
              onPressed: generated || _generating ? null : _confirmGeneration,
              icon: const Icon(Icons.playlist_add_check),
              label:
                  Text(generated ? 'Prenómina generada' : 'Generar prenómina'),
            ),
          ),
        ]),
      );

  Future<void> _confirmGeneration() async {
    if (_generating) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Generar prenómina'),
        content: const Text(
            '¿Confirmas generar la prenómina en estado En preparación?'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancelar')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Confirmar')),
        ],
      ),
    );
    if (confirmed != true || !mounted || _generating) return;
    setState(() => _generating = true);
    try {
      if (!AppEnv.demoMode) {
        await ref
            .read(finanzasApiProvider)
            .generatePayroll(widget.cutId, _observations.text);
        if (!mounted) return;
        ref.invalidate(prenominaControllerProvider);
        await _loadReal();
        if (!mounted) return;
      } else {
        ref
            .read(prenominaControllerProvider.notifier)
            .generateDemo(widget.cutId);
      }
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Prenómina generada.')),
      );
    } catch (error) {
      if (!mounted) return;
      final response = error is DioException ? error.response : null;
      if (!AppEnv.demoMode &&
          (response == null ||
              response.statusCode == 409 ||
              (response.statusCode ?? 0) >= 500)) {
        await _loadReal();
      }
      if (!mounted) return;
      final recovered = _preview?.cut.generated == true;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(recovered
            ? 'La prenómina del corte está disponible.'
            : _preparationMessage(error)),
      ));
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }
}
