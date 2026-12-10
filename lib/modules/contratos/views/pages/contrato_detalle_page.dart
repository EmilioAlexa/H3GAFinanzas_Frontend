import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:pdfrx/pdfrx.dart';

import '../../../../app/config/env.dart';
import '../../../../app/theme/app_theme.dart';
import '../../../../core/demo/demo_evidence_assets.dart';
import '../../../../core/network/api_error_model.dart';
import '../../../../core/platform/selected_file.dart';
import '../../../../core/utils/money_formatter.dart';
import '../../../../core/widgets/app_back_button.dart';
import '../../../../core/widgets/app_badge.dart';
import '../../../../core/widgets/app_dialog.dart';
import '../../../../core/widgets/app_page_header.dart';
import '../../../../core/widgets/app_state_panel.dart';
import '../../../auth/auth.dart';
import '../../../pagos/fixtures/pagos_demo_fixtures.dart';
import '../../../pagos/models/pago_model.dart';
import '../../controllers/contratos_controller.dart';
import '../../models/contrato_model.dart';
import '../presentation/contractual_calendar.dart';
import '../widgets/contract_detail_activity.dart';
import '../widgets/contract_documents_panel.dart';
import '../widgets/contract_edit_fields.dart';
import '../widgets/contract_followup_dialog.dart';

class ContratoDetallePage extends ConsumerWidget {
  const ContratoDetallePage({required this.contratoId, super.key});

  final String contratoId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authControllerProvider);

    return auth.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, stackTrace) => const AppStatePanel(
        icon: Icons.lock_outline,
        title: 'No se pudo cargar la sesión',
        message: 'Vuelve a iniciar sesión para consultar el contrato.',
      ),
      data: (session) {
        if (session == null) {
          return const AppStatePanel(
            icon: Icons.lock_outline,
            title: 'Inicia sesión para continuar',
            message: 'El detalle requiere una sesión activa.',
          );
        }

        final AsyncValue<List<ContratoModel>?> state = AppEnv.demoMode
            ? ref.watch(contratosControllerProvider(session.role))
            : ref
                .watch(contratoDetailProvider(contratoId))
                .whenData((value) => [value]);

        return state.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (error, stackTrace) => AppStatePanel(
            icon: Icons.cloud_off_outlined,
            title: 'No se pudo cargar el contrato',
            message: ApiErrorModel.fromObject(error).message,
            action: TextButton.icon(
              onPressed: () {
                if (!AppEnv.demoMode) {
                  ref.invalidate(contratoDetailProvider(contratoId));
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
                icon: Icons.description_outlined,
                title: 'Detalle no disponible',
                message: 'No fue posible consultar el contrato.',
              );
            }

            final contract =
                contracts.where((item) => item.id == contratoId).firstOrNull;

            if (contract == null) {
              return const AppStatePanel(
                icon: Icons.search_off_outlined,
                title: 'Contrato no disponible',
                message: '',
              );
            }

            return _content(context, ref, contract, session.role);
          },
        );
      },
    );
  }

  Widget _content(
    BuildContext context,
    WidgetRef ref,
    ContratoModel contract,
    UserRole role,
  ) {
    final canEdit = role != UserRole.asesor ||
        !AppEnv.demoMode ||
        contract.assignedToCurrentAdvisor;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(AppTheme.space6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppBackButton(
            label: 'Contratos',
            onPressed: () => context.go('/contratos'),
          ),
          AppPageHeader(
            eyebrow: 'Contrato ${contract.folio}',
            title: contract.servicioNombre,
            description:
                '${contract.clienteNombre} · Creado el ${_date(contract.creadoEn)}',
            actions: [
              if (!AppEnv.demoMode &&
                  {'APD', 'M10', 'M40', 'M40R'}
                      .contains(contract.codigoServicio))
                OutlinedButton.icon(
                  onPressed: () => showDialog<void>(
                      context: context,
                      builder: (_) => ContractFollowupDialog(
                          contractId: contract.id, role: role)),
                  icon: const Icon(Icons.assignment_outlined),
                  label: const Text('Seguimiento'),
                ),
              if (canEdit)
                OutlinedButton.icon(
                  onPressed: () =>
                      _showEditDialog(context, ref, role, contract),
                  icon: const Icon(Icons.edit_outlined),
                  label: const Text('Editar'),
                ),
              OutlinedButton.icon(
                onPressed: () {
                  if (!AppEnv.demoMode) {
                    showDialog<void>(
                        context: context,
                        builder: (_) =>
                            ContractPaymentsDialog(id: contract.id));
                    return;
                  }
                  final payment = (AppEnv.demoMode
                          ? PagosDemoFixtures.payments
                          : <PagoModel>[])
                      .where((item) => item.contratoId == contract.id)
                      .firstOrNull;

                  context
                      .go(payment == null ? '/pagos' : '/pagos/${payment.id}');
                },
                icon: const Icon(Icons.credit_card_outlined),
                label: const Text('Ver pagos'),
              ),
            ],
          ),
          LayoutBuilder(
            builder: (context, constraints) {
              final compact = constraints.maxWidth < 1000;

              return Wrap(
                spacing: AppTheme.space4,
                runSpacing: AppTheme.space4,
                crossAxisAlignment: WrapCrossAlignment.start,
                children: [
                  SizedBox(
                    width: compact
                        ? constraints.maxWidth
                        : constraints.maxWidth - 336,
                    child: _infoCard(context, contract),
                  ),
                  SizedBox(
                    width: compact ? constraints.maxWidth : 320,
                    child: _observationsCard(context, contract),
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: AppTheme.space4),
          _economicSummary(context, contract),
          const SizedBox(height: AppTheme.space4),
          AppEnv.demoMode
              ? _paymentCalendar(context, contract)
              : _card(
                  child: ContractScheduleSection(
                      id: contract.id, code: contract.codigoServicio)),
          const SizedBox(height: AppTheme.space4),
          _documentsActivity(context, contract),
          if ((AppEnv.demoMode && contract.servicioId == 50) ||
              (!AppEnv.demoMode && contract.codigoServicio == 'APD')) ...[
            const SizedBox(height: AppTheme.space4),
            AppEnv.demoMode
                ? _penaltiesCard(context, ref, role, contract, canEdit)
                : _card(
                    child: ContractScheduleSection(
                        id: contract.id,
                        code: contract.codigoServicio,
                        penalties: true,
                        role: role)),
          ],
        ],
      ),
    );
  }

  Widget _infoCard(BuildContext context, ContratoModel contract) => _card(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Información del contrato',
                style: Theme.of(context).textTheme.titleLarge),
            const Divider(height: AppTheme.space6),
            Wrap(
              spacing: AppTheme.space8,
              runSpacing: AppTheme.space5,
              children: [
                _field('Cliente', contract.clienteNombre),
                _field('Asesor', contract.asesorNombre),
                _field('Servicio', contract.servicioNombre),
                _field('Folio', contract.folio),
                _field('Fecha de contrato', _date(contract.fechaContrato)),
                _field('Estado contractual', contract.estadoNombre),
                _field('Cantidad de pagos',
                    contract.cantidadPagos?.toString() ?? 'No especificada'),
              ],
            ),
            const SizedBox(height: AppTheme.space4),
            Align(
              alignment: Alignment.centerLeft,
              child: AppBadge(
                label: contract.estadoNombre,
                tone: _tone(contract.estadoNombre),
              ),
            ),
          ],
        ),
      );

  Widget _observationsCard(BuildContext context, ContratoModel contract) =>
      _card(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Observaciones',
                style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: AppTheme.space3),
            Text(contract.observaciones?.trim().isNotEmpty == true
                ? contract.observaciones!
                : 'Sin observaciones registradas.'),
            const SizedBox(height: AppTheme.space4),
            Text('Creado el ${_date(contract.creadoEn)}',
                style: Theme.of(context).textTheme.bodySmall),
          ],
        ),
      );

  Widget _economicSummary(BuildContext context, ContratoModel contract) {
    if (!AppEnv.demoMode) return _realEconomicSummary(context, contract);
    final payments =
        (AppEnv.demoMode ? PagosDemoFixtures.payments : <PagoModel>[])
            .where((item) => item.contratoId == contract.id)
            .toList();

    final monthly = contract.montoMensual == null
        ? payments.firstOrNull?.monto ?? Decimal.zero
        : Decimal.parse(contract.montoMensual!);

    final count =
        contract.cantidadPagos ?? payments.firstOrNull?.cantidadPagos ?? 1;

    final total = contract.totalPagar == null
        ? monthly * Decimal.fromInt(count)
        : Decimal.parse(contract.totalPagar!);

    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Resumen económico',
              style: Theme.of(context).textTheme.titleLarge),
          const Divider(height: AppTheme.space6),
          Wrap(
            spacing: AppTheme.space8,
            runSpacing: AppTheme.space4,
            children: [
              _field(
                  AppEnv.demoMode ? 'Total a pagar' : 'Monto total pactado',
                  AppEnv.demoMode
                      ? MoneyFormatter.format(total)
                      : contract.montoTotalPactado == null
                          ? 'No registrado'
                          : MoneyFormatter.format(
                              Decimal.parse(contract.montoTotalPactado!))),
              _field(
                  'Monto mensual',
                  AppEnv.demoMode || contract.montoMensual != null
                      ? MoneyFormatter.format(monthly)
                      : contract.esquemaPago == 'Pago \u00fanico'
                          ? 'No aplica'
                          : 'Sin monto mensual registrado'),
              if (!AppEnv.demoMode) ...[
                _field(
                    'Esquema de pago', contract.esquemaPago ?? 'No disponible'),
                _field(
                    'Tipo de venta',
                    contract.codigoServicio != 'APD'
                        ? 'No aplica'
                        : contract.tipoVentaNombre ?? 'Sin registrar'),
                if (contract.salarioDiario != null)
                  _field(
                      'Salario diario',
                      MoneyFormatter.format(
                          Decimal.parse(contract.salarioDiario!))),
                _field('Plazo', _termType(contract)),
                if (!{'APD', 'M40R'}.contains(contract.codigoServicio))
                  _field(
                      'Periodo contratado',
                      contract.periodoContrato ??
                          (contract.plazoIndefinido == true
                              ? 'Indefinido'
                              : 'No registrado')),
                _field('Fecha de término estimada', _termDate(contract)),
              ],
              // _field(
              //     'Saldo pendiente',
              //     AppEnv.demoMode
              //         ? MoneyFormatter.format(balance)
              //         : 'Pendiente de integración'),
            ],
          ),
        ],
      ),
    );
  }

  Widget _realEconomicSummary(BuildContext context, ContratoModel contract) {
    final recurring = {'M10', 'M40'}.contains(contract.codigoServicio);
    return _card(
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('Resumen económico', style: Theme.of(context).textTheme.titleLarge),
      const Divider(height: AppTheme.space6),
      Wrap(spacing: AppTheme.space8, runSpacing: AppTheme.space4, children: [
        if (contract.montoTotalPactado != null)
          _field(
              'Monto total pactado',
              MoneyFormatter.format(
                  Decimal.parse(contract.montoTotalPactado!))),
        if (contract.codigoServicio == 'APD')
          _field('Tipo de venta', contract.tipoVentaNombre ?? 'Sin registrar'),
        if (recurring)
          _field(
              'Monto mensual',
              contract.montoMensual == null
                  ? 'No registrado'
                  : MoneyFormatter.format(
                      Decimal.parse(contract.montoMensual!))),
        if (contract.salarioDiario != null &&
            {'M40', 'M40R'}.contains(contract.codigoServicio))
          _field('Salario diario',
              MoneyFormatter.format(Decimal.parse(contract.salarioDiario!))),
        if (recurring) ...[
          _field('Plazo', _termType(contract)),
          _field(
              'Periodo contratado',
              contract.plazoIndefinido == true
                  ? 'Indefinido'
                  : contract.periodoContrato ?? 'No registrado'),
          _field('Fecha de término estimada', _termDate(contract)),
        ],
      ]),
      if (!recurring)
        const Text(
            'Consulta las condiciones y el avance del servicio en Seguimiento.'),
    ]));
  }

  String _termType(ContratoModel contract) {
    if ({'APD', 'M40R'}.contains(contract.codigoServicio)) return 'No aplica';
    if (contract.plazoIndefinido == true ||
        (contract.plazoIndefinido == null &&
            contract.periodoContrato == 'Indefinido')) {
      return 'Indefinido';
    }
    if (contract.plazoIndefinido == false ||
        contractualMinimumEnd(
                contract.fechaContrato, contract.periodoContrato ?? '') !=
            null) {
      return 'Definido';
    }
    return 'No determinado';
  }

  String _termDate(ContratoModel contract) {
    if ({'APD', 'M40R'}.contains(contract.codigoServicio)) return 'No aplica';
    final start = contract.inicioSeguimientoM40 ?? contract.fechaContrato;
    final indefinite = _termType(contract) == 'Indefinido';
    final minimum = indefinite
        ? start
        : contractualMinimumEnd(start, contract.periodoContrato ?? '');
    final explicit = contract.fechaTerminoEstimada;
    if (explicit != null &&
        minimum != null &&
        !contractualDayBefore(explicit, minimum)) {
      return _date(explicit);
    }
    if (explicit == null &&
        !indefinite &&
        contract.codigoServicio == 'M40' &&
        contract.fechaTermino != null &&
        minimum != null &&
        !contractualDayBefore(contract.fechaTermino!, minimum)) {
      return _date(contract.fechaTermino!);
    }
    return 'No determinado';
  }

  Widget _paymentCalendar(BuildContext context, ContratoModel contract) {
    final payments =
        (AppEnv.demoMode ? PagosDemoFixtures.payments : <PagoModel>[])
            .where((item) => item.contratoId == contract.id)
            .toList();

    final count = contract.cantidadPagos ??
        payments.map((item) => item.cantidadPagos ?? 0).fold<int>(
              0,
              (maximum, value) => maximum > value ? maximum : value,
            );

    if (count == 0) {
      return _card(
          child: const Text(AppEnv.demoMode
              ? 'No hay mensualidades configuradas.'
              : 'Sin cobros programados'));
    }

    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Calendario de mensualidades',
              style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: AppTheme.space2),
          const Text('Consulta qué pagos están cubiertos y cuáles faltan.'),
          const Divider(height: AppTheme.space6),
          Wrap(
            spacing: AppTheme.space3,
            runSpacing: AppTheme.space3,
            children: [
              for (var number = 1; number <= count; number++)
                _paymentCalendarItem(context, number, payments),
            ],
          ),
        ],
      ),
    );
  }

  Widget _paymentCalendarItem(
    BuildContext context,
    int number,
    List<PagoModel> payments,
  ) {
    final payment =
        payments.where((item) => item.numeroPago == number).firstOrNull;

    final state = payment?.estado ?? 'Pendiente';

    final tone = state == 'Validado'
        ? AppBadgeTone.success
        : state.startsWith('Pendiente')
            ? AppBadgeTone.warning
            : AppBadgeTone.info;

    return SizedBox(
      width: 148,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Mensualidad $number',
              style: const TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: AppTheme.space1),
          AppBadge(label: state, tone: tone),
          if (payment != null)
            Text(MoneyFormatter.format(payment.monto),
                style: Theme.of(context).textTheme.bodySmall),
        ],
      ),
    );
  }

  Widget _documentsActivity(
    BuildContext context,
    ContratoModel contract,
  ) {
    final payments =
        (AppEnv.demoMode ? PagosDemoFixtures.payments : <PagoModel>[])
            .where((payment) => payment.contratoId == contract.id)
            .toList();

    final signedDocument = contract.documentos.firstOrNull;

    return _card(
      child: Material(
        color: AppTheme.surface,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Documentos y actividad',
                style: Theme.of(context).textTheme.titleLarge),
            const Divider(height: AppTheme.space6),
            if (!AppEnv.demoMode)
              ContractDocumentsPanel(
                  contractId: contract.id, ready: contract.documentsReady)
            else
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.description_outlined,
                    color: AppTheme.secondaryDark),
                title: const Text('Contrato firmado'),
                trailing: AppBadge(
                  label: signedDocument == null
                      ? 'PDF'
                      : _fileExtension(signedDocument.name).toUpperCase(),
                  tone: AppBadgeTone.info,
                ),
                onTap: () => _showSignedDocument(
                  context,
                  contract,
                  signedDocument,
                  demoAsset:
                      signedDocument == null ? DemoEvidenceAssets.pdf : null,
                ),
              ),
            const Divider(height: 1),
            if (!AppEnv.demoMode)
              ContractPaymentsRow(id: contract.id)
            else
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.credit_card_outlined,
                    color: AppTheme.secondaryDark),
                title: const Text('Pagos realizados'),
                trailing: AppEnv.demoMode
                    ? Text('${payments.length}',
                        style: const TextStyle(fontWeight: FontWeight.w700))
                    : null,
              ),
            const Divider(height: 1),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.history, color: AppTheme.secondaryDark),
              title: const Text('Historial de cambios'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => _showContractHistory(context, contract),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showSignedDocument(
    BuildContext context,
    ContratoModel contract,
    SelectedFile? file, {
    String? demoAsset,
  }) async {
    if (file == null && AppEnv.demoMode && demoAsset != null) {
      try {
        final bytes = await DemoEvidenceAssets.load(demoAsset);
        if (!context.mounted) return;
        file = SelectedFile(name: demoAsset.split('/').last, bytes: bytes);
      } catch (_) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('No se pudo cargar el documento de ejemplo.'),
            ),
          );
        }
        return;
      }
    }
    if (file == null) {
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AppDialog(
          title: 'Vista previa del contrato',
          description: 'Contrato ${contract.folio}',
          icon: Icons.check_circle_outline,
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cerrar'),
            ),
          ],
          child: const Text(
            'No se encontró ningún contrato firmado o no se tiene adjuntado ningún archivo.',
          ),
        ),
      );

      return;
    }

    final document = file;
    final isPdf = document.name.toLowerCase().endsWith('.pdf');

    await showDialog<void>(
      context: context,
      builder: (_) => Dialog(
        child: SizedBox(
          width: 760,
          height: 620,
          child: isPdf
              ? PdfViewer.data(
                  document.bytes,
                  sourceName: document.name,
                  params: const PdfViewerParams(),
                )
              : InteractiveViewer(
                  child: Image.memory(document.bytes, fit: BoxFit.contain),
                ),
        ),
      ),
    );
  }

  Future<void> _showContractHistory(
    BuildContext context,
    ContratoModel contract,
  ) async {
    if (!AppEnv.demoMode) {
      await showDialog<void>(
          context: context,
          builder: (_) => ContractHistoryDialog(id: contract.id));
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AppDialog(
        title: 'Historial de cambios',
        description: 'Contrato ${contract.folio}',
        icon: Icons.history,
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cerrar'),
          ),
        ],
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _historyItem('Contrato creado', _date(contract.creadoEn)),
            _historyItem('Estado actual', contract.estadoNombre),
            _historyItem(
              'Documentación',
              contract.documentos.isEmpty
                  ? (AppEnv.demoMode
                      ? 'Contrato y pagar? de ejemplo disponibles'
                      : 'Sin contrato firmado adjunto')
                  : '${contract.documentos.length} archivo(s) adjunto(s)',
            ),
          ],
        ),
      ),
    );
  }

  Widget _historyItem(String title, String detail) => Padding(
        padding: const EdgeInsets.only(bottom: AppTheme.space3),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Padding(
              padding: EdgeInsets.only(top: 5),
              child: Icon(Icons.circle, size: 8, color: AppTheme.secondaryDark),
            ),
            const SizedBox(width: AppTheme.space2),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                  const SizedBox(height: AppTheme.space1),
                  Text(detail, style: const TextStyle(color: AppTheme.muted)),
                ],
              ),
            ),
          ],
        ),
      );

  String _fileExtension(String name) =>
      name.contains('.') ? name.split('.').last : 'Archivo';

  Widget _penaltiesCard(
    BuildContext context,
    WidgetRef ref,
    UserRole role,
    ContratoModel contract,
    bool canEdit,
  ) {
    final penalties = ref
        .read(contratosControllerProvider(role).notifier)
        .penaltiesFor(contract.id);

    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: AppTheme.space3,
            runSpacing: AppTheme.space2,
            children: [
              Text('Penalizaciones',
                  style: Theme.of(context).textTheme.titleLarge),
              FilledButton.icon(
                onPressed: AppEnv.demoMode && canEdit
                    ? () => _showPenaltyDialog(context, ref, role, contract)
                    : null,
                icon: const Icon(Icons.add),
                label: const Text('Registrar penalización'),
              ),
            ],
          ),
          const Divider(height: AppTheme.space6),
          if (penalties.isEmpty)
            const Text(AppEnv.demoMode
                ? 'No hay penalizaciones asignadas a este contrato.'
                : 'Sin penalizaciones registradas')
          else
            for (final penalty in penalties)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(penalty.concepto,
                    style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text(
                    '${_date(penalty.fecha)}${penalty.observaciones == null ? '' : ' Â· ${penalty.observaciones}'}'),
                trailing: Wrap(
                  spacing: AppTheme.space2,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    AppBadge(label: penalty.estado, tone: AppBadgeTone.warning),
                    Text(MoneyFormatter.format(penalty.monto),
                        style: const TextStyle(fontWeight: FontWeight.w700)),
                  ],
                ),
              ),
        ],
      ),
    );
  }

  Future<void> _showEditDialog(
    BuildContext context,
    WidgetRef ref,
    UserRole role,
    ContratoModel contract,
  ) async {
    await showDialog<void>(
        context: context,
        builder: (_) => ContractEditDialog(contract: contract, role: role));
  }

  Future<void> _showPenaltyDialog(
    BuildContext context,
    WidgetRef ref,
    UserRole role,
    ContratoModel contract,
  ) async {
    var concept = '';

    var amount = '';

    var observations = '';

    final key = GlobalKey<FormState>();

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AppDialog(
        title: 'Registrar penalización',
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () {
              if (!key.currentState!.validate()) return;

              key.currentState!.save();

              ref
                  .read(contratosControllerProvider(role).notifier)
                  .createPenaltyDemo(
                    contractId: contract.id,
                    concepto: concept,
                    monto: _parseDecimal(amount)!,
                    fecha: DateTime.now(),
                    estado: 'Pendiente',
                    observaciones: observations.isEmpty ? null : observations,
                  );

              Navigator.pop(dialogContext);
            },
            child: const Text('Guardar'),
          ),
        ],
        child: Form(
          key: key,
          child: Column(
            children: [
              TextFormField(
                decoration:
                    const InputDecoration(labelText: 'Concepto o motivo *'),
                validator: _required,
                onSaved: (value) => concept = value?.trim() ?? '',
              ),
              const SizedBox(height: AppTheme.space3),
              TextFormField(
                decoration: const InputDecoration(labelText: 'Monto *'),
                keyboardType: TextInputType.number,
                validator: (value) => _parseDecimal(value?.trim() ?? '') == null
                    ? 'Escribe un monto vÃ¡lido'
                    : null,
                onSaved: (value) => amount = value?.trim() ?? '',
              ),
              const SizedBox(height: AppTheme.space3),
              TextFormField(
                maxLines: 3,
                decoration: const InputDecoration(labelText: 'Observaciones'),
                onSaved: (value) => observations = value?.trim() ?? '',
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _card({required Widget child}) => Container(
        padding: const EdgeInsets.all(AppTheme.space5),
        decoration: BoxDecoration(
          color: AppTheme.surface,
          border: Border.all(color: AppTheme.line),
          borderRadius: BorderRadius.circular(AppTheme.radius),
          boxShadow: AppTheme.elevation,
        ),
        child: Material(color: AppTheme.surface, child: child),
      );

  Widget _field(String label, String value) => SizedBox(
        width: 240,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: const TextStyle(color: AppTheme.muted)),
            const SizedBox(height: AppTheme.space1),
            Text(value, style: const TextStyle(fontWeight: FontWeight.w600)),
          ],
        ),
      );

  AppBadgeTone _tone(String status) => switch (status) {
        'Activo' => AppBadgeTone.success,
        'En proceso' || 'Pago pendiente' => AppBadgeTone.warning,
        'Pausado' => AppBadgeTone.danger,
        _ => AppBadgeTone.neutral,
      };

  Decimal? _parseDecimal(String value) {
    try {
      return Decimal.parse(value);
    } on FormatException {
      return null;
    }
  }

  String? _required(String? value) =>
      value == null || value.trim().isEmpty ? 'Campo obligatorio' : null;

  String _date(DateTime date) => '${date.day.toString().padLeft(2, '0')}/'
      '${date.month.toString().padLeft(2, '0')}/${date.year}';
}
