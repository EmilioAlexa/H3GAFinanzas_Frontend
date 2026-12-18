import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/config/env.dart';
import '../../../../app/theme/app_theme.dart';
import '../../../../core/network/api_error_model.dart';
import '../../../../core/responsive/responsive.dart';
import '../../../../core/responsive/window_size_class.dart';
import '../../../../core/utils/dialog_lifecycle.dart';
import '../../../../core/widgets/app_badge.dart';
import '../../../../core/widgets/app_data_column.dart';
import '../../../../core/widgets/app_dialog.dart';
import '../../../../core/widgets/app_filter_button.dart';
import '../../../../core/widgets/app_filter_dropdown.dart';
import '../../../../core/widgets/app_page_header.dart';
import '../../../../core/widgets/app_responsive_collection.dart';
import '../../../../core/widgets/app_state_panel.dart';
import '../../../auth/auth.dart';
import '../../../contratos/fixtures/contratos_demo_fixtures.dart';
import '../../../pagos/fixtures/pagos_demo_fixtures.dart';
import '../../../usuarios/models/usuario_model.dart';
import '../../../usuarios/repositories/usuarios_repository.dart';
import '../../controllers/clientes_controller.dart';
import '../../models/cliente_model.dart';
import '../../repositories/clientes_repository.dart';
import '../widgets/cliente_asesor_field.dart';

class ClientesPage extends ConsumerStatefulWidget {
  const ClientesPage({super.key});

  @override
  ConsumerState<ClientesPage> createState() => _ClientesPageState();
}

enum _ClientAction { view, edit, toggleStatus, delete }

enum _ClientDialogMode { create, edit, view }

class _ClientesPageState extends ConsumerState<ClientesPage> {
  static const _pageSize = 5;
  final _searchController = TextEditingController();

  String _query = '';
  String _statusFilter = 'Todos los estados';
  String _serviceFilter = 'Todos los servicios';
  int _page = 1;
  bool? _filtersExpanded;
  List<String> _availableServices = const [];

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authControllerProvider);
    return auth.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, stackTrace) => const AppStatePanel(
        icon: Icons.person_off_outlined,
        title: 'No se pudo cargar la sesión',
        message: 'Vuelve a iniciar sesión para consultar los clientes.',
      ),
      data: (session) {
        if (session == null) {
          return const AppStatePanel(
            icon: Icons.lock_outline,
            title: 'Inicia sesión para continuar',
            message: 'Clientes requiere una sesión activa.',
          );
        }
        final state = ref.watch(clientesControllerProvider(session.role));
        return state.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (error, stackTrace) => AppStatePanel(
            icon: Icons.cloud_off_outlined,
            title: 'No se pudo cargar la lista',
            message: 'Inténtalo de nuevo.',
            action: TextButton.icon(
              onPressed: () => ref
                  .read(clientesControllerProvider(session.role).notifier)
                  .load(),
              icon: const Icon(Icons.refresh),
              label: const Text('Reintentar'),
            ),
          ),
          data: (clients) => clients == null
              ? const AppStatePanel(
                  icon: Icons.people_outline,
                  title: 'Sin clientes disponibles',
                  message: 'No fue posible consultar el directorio.',
                )
              : _content(context, clients, session.role),
        );
      },
    );
  }

  Widget _content(
    BuildContext context,
    List<ClienteModel> clients,
    UserRole role,
  ) =>
      LayoutBuilder(
        builder: (context, constraints) {
          final widthClass = Responsive.of(context);
          _availableServices = clients
              .expand((client) => client.servicios)
              .toSet()
              .toList()
            ..sort();
          if (!AppEnv.demoMode &&
              _serviceFilter != 'Todos los servicios' &&
              !_availableServices.contains(_serviceFilter)) {
            _serviceFilter = 'Todos los servicios';
          }
          final filtered = _filter(clients);
          final hasFilters = _query.trim().isNotEmpty ||
              _statusFilter != 'Todos los estados' ||
              _serviceFilter != 'Todos los servicios';
          final usingRealData = !AppEnv.demoMode;
          final visibleTotal =
              hasFilters || usingRealData ? filtered.length : 326;
          final pageCount =
              visibleTotal == 0 ? 1 : (visibleTotal / _pageSize).ceil();
          if (_page > pageCount) _page = pageCount;
          final start = (_page - 1) * _pageSize;
          final pageItems = hasFilters || usingRealData
              ? filtered.skip(start).take(_pageSize).toList()
              : filtered.isEmpty
                  ? <ClienteModel>[]
                  : List.generate(
                      _pageSize,
                      (index) => filtered[(start + index) % filtered.length],
                    );
          return SingleChildScrollView(
            padding: const EdgeInsets.all(AppTheme.space6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AppPageHeader(
                  eyebrow: 'Directorio',
                  title: 'Clientes',
                  description: 'Información compartida desde H3GA Ruta.',
                  actions: [
                    if (_canRegister(role))
                      FilledButton.icon(
                        onPressed: () => _showClientDialog(
                          context,
                          role,
                          mode: _ClientDialogMode.create,
                        ),
                        icon: const Icon(Icons.add),
                        label: const Text('Registrar cliente'),
                      ),
                  ],
                ),
                _summary(context, clients, usingRealData),
                const SizedBox(height: AppTheme.space4),
                _listPanel(
                  context,
                  role: role,
                  clients: pageItems,
                  filteredCount: visibleTotal,
                  totalCount:
                      hasFilters || usingRealData ? clients.length : 326,
                  page: _page,
                  pageCount: pageCount,
                  widthClass: widthClass,
                ),
              ],
            ),
          );
        },
      );

  List<ClienteModel> _filter(List<ClienteModel> clients) {
    final query = _query.trim().toLowerCase();
    return clients.where((client) {
      final matchesQuery = query.isEmpty ||
          '${client.nombre} ${client.apellidoPaterno} '
                  '${client.apellidoMaterno ?? ''} '
                  '${client.correoElectronico ?? ''}'
              .toLowerCase()
              .contains(query);
      final matchesStatus = _statusFilter == 'Todos los estados' ||
          _clientStatus(client) == _statusFilter;
      final matchesService = _serviceFilter == 'Todos los servicios' ||
          _clientServices(client).contains(_serviceFilter);
      return matchesQuery && matchesStatus && matchesService;
    }).toList();
  }

  Widget _summary(
      BuildContext context, List<ClienteModel> clients, bool usingRealData) {
    // The repository loads every authorized API page before local pagination.
    final completeStatus = clients.every((client) => client.pausado != null);
    final activeCount =
        clients.where((client) => client.pausado == false).length;
    return Wrap(
      spacing: AppTheme.space5,
      runSpacing: AppTheme.space2,
      children: [
        Text.rich(
          TextSpan(
            text: '${usingRealData ? clients.length : 326} ',
            style: const TextStyle(fontWeight: FontWeight.w700),
            children: const [TextSpan(text: 'clientes')],
          ),
        ),
        if (usingRealData)
          _summaryLabel(
            context,
            completeStatus ? '$activeCount activos' : 'Activos no disponibles',
            completeStatus ? AppTheme.successBase : AppTheme.muted,
          )
        else
          _summaryLabel(context, '284 activos', AppTheme.successBase),
        if (!usingRealData)
          _summaryLabel(context, '18 en seguimiento', AppTheme.warningBase),
      ],
    );
  }

  Widget _summaryLabel(BuildContext context, String label, Color color) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.circle, size: 9, color: color),
          const SizedBox(width: AppTheme.space2),
          Text(label, style: Theme.of(context).textTheme.bodyMedium),
        ],
      );

  Widget _listPanel(
    BuildContext context, {
    required UserRole role,
    required List<ClienteModel> clients,
    required int filteredCount,
    required int totalCount,
    required int page,
    required int pageCount,
    required WindowSizeClass widthClass,
  }) =>
      Container(
        padding: const EdgeInsets.all(AppTheme.space4),
        decoration: BoxDecoration(
          color: AppTheme.surface,
          borderRadius: BorderRadius.circular(AppTheme.radius),
          border: Border.all(color: AppTheme.line),
          boxShadow: AppTheme.elevation,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _filters(context, widthClass),
            const Divider(height: AppTheme.space6),
            if (filteredCount == 0)
              const AppStatePanel(
                icon: Icons.search_off_outlined,
                title: 'Sin clientes para mostrar',
                message: 'Prueba con otro nombre o limpia los filtros.',
              )
            else
              AppResponsiveCollection<ClienteModel>(
                rows: clients,
                columns: [
                  AppDataColumn<ClienteModel>(
                    label: 'Cliente',
                    flex: 3,
                    value: (client) => _personCell(context, client),
                  ),
                  AppDataColumn<ClienteModel>(
                    label: 'CURP / Teléfono',
                    flex: 3,
                    showOnMedium: false,
                    value: (client) => _contactCell(context, client),
                  ),
                  AppDataColumn<ClienteModel>(
                    label: 'Asesor',
                    flex: 2,
                    showOnMedium: false,
                    value: (client) => Text(
                      _clientAdvisor(client) ?? _missingAdvisor,
                    ),
                  ),
                  AppDataColumn<ClienteModel>(
                    label: 'Servicio',
                    flex: 2,
                    showOnMedium: false,
                    value: (client) => Text(
                      _clientServices(client).isEmpty
                          ? _missingService
                          : _clientServices(client).join(', '),
                    ),
                  ),
                  AppDataColumn<ClienteModel>(
                    label: 'Estado',
                    flex: 2,
                    value: (client) => _statusBadge(client),
                  ),
                  AppDataColumn<ClienteModel>(
                    label: '',
                    flex: 1,
                    value: (client) => _clientMenu(context, role, client),
                  ),
                ],
                compactCardBuilder: (context, client) => _clientCard(
                  context,
                  role,
                  client,
                ),
                onRowTap: (client) => _openClient(context, client),
                emptyTitle: 'Sin clientes para mostrar',
              ),
            const Divider(height: AppTheme.space6),
            _pagination(context, filteredCount, totalCount, page, pageCount),
          ],
        ),
      );

  Widget _filters(BuildContext context, WindowSizeClass widthClass) {
    final compact = widthClass == WindowSizeClass.compacto;
    final filtersVisible = _filtersExpanded ?? false;
    final search = TextField(
      key: const Key('clientes-search'),
      controller: _searchController,
      onChanged: (value) => setState(() {
        _query = value;
        _page = 1;
      }),
      decoration: const InputDecoration(
        hintText: 'Buscar por nombre, folio o CURP…',
        prefixIcon: Icon(Icons.search),
        isDense: true,
        contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      ),
    );
    final filterButton = AppFilterButton(
      expanded: filtersVisible,
      onPressed: () => setState(() => _filtersExpanded = !filtersVisible),
    );
    if (compact) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [
            Expanded(child: search),
            const SizedBox(width: AppTheme.space2),
            filterButton,
          ]),
          if (filtersVisible) ...[
            const SizedBox(height: AppTheme.space3),
            _filterDropdowns(context),
          ],
        ],
      );
    }
    return Wrap(
      alignment: WrapAlignment.start,
      spacing: 8,
      runSpacing: 12,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        SizedBox(width: 330, child: search),
        filterButton,
        if (filtersVisible) ...[
          SizedBox(width: 190, child: _statusDropdown()),
          SizedBox(width: 190, child: _serviceDropdown()),
        ],
      ],
    );
  }

  Widget _filterDropdowns(BuildContext context) => Column(
        children: [
          _statusDropdown(),
          const SizedBox(height: AppTheme.space2),
          _serviceDropdown(),
        ],
      );

  Widget _statusDropdown() => AppFilterDropdown<String>(
        value: _statusFilter,
        label: 'Estado',
        items: [
          const DropdownMenuItem(
            value: 'Todos los estados',
            child: Text('Todos los estados'),
          ),
          const DropdownMenuItem(value: 'Activo', child: Text('Activo')),
          if (AppEnv.demoMode)
            const DropdownMenuItem(
                value: 'Seguimiento', child: Text('Seguimiento')),
          const DropdownMenuItem(value: 'Pausado', child: Text('Pausado')),
        ],
        onChanged: (value) => setState(() {
          _statusFilter = value ?? 'Todos los estados';
          _page = 1;
        }),
      );

  Widget _serviceDropdown() => AppFilterDropdown<String>(
        value: _serviceFilter,
        label: 'Servicio',
        items: [
          const DropdownMenuItem(
            value: 'Todos los servicios',
            child: Text('Todos los servicios'),
          ),
          if (AppEnv.demoMode) ...const [
            DropdownMenuItem(
                value: 'Modalidad 10', child: Text('Modalidad 10')),
            DropdownMenuItem(
                value: 'Modalidad 40', child: Text('Modalidad 40')),
            DropdownMenuItem(value: 'APD', child: Text('APD')),
            DropdownMenuItem(
              value: 'M40 Retroactiva',
              child: Text('M40 Retroactiva'),
            ),
          ] else
            for (final service in _availableServices)
              DropdownMenuItem(value: service, child: Text(service)),
        ],
        onChanged: (value) => setState(() {
          _serviceFilter = value ?? 'Todos los servicios';
          _page = 1;
        }),
      );

  Widget _personCell(BuildContext context, ClienteModel client) => Row(
        children: [
          CircleAvatar(
            backgroundColor: AppTheme.accentSoft,
            foregroundColor: AppTheme.primary,
            child: Text(_initials(client.nombreCompleto)),
          ),
          const SizedBox(width: AppTheme.space2),
          Flexible(
            child: Text(
              client.nombreCompleto,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
        ],
      );

  Widget _contactCell(BuildContext context, ClienteModel client) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _contactValue(client.curp, 'CURP no registrada'),
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          Text(
            _contactValue(client.telefono, 'Teléfono no disponible'),
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      );

  String _contactValue(String? value, String unavailable) {
    final text = value?.trim() ?? '';
    final uuid = RegExp(
      r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
      caseSensitive: false,
    );
    return text.isEmpty || uuid.hasMatch(text) ? unavailable : text;
  }

  Widget _clientCard(
    BuildContext context,
    UserRole role,
    ClienteModel client,
  ) =>
      Container(
        padding: const EdgeInsets.all(AppTheme.space4),
        decoration: BoxDecoration(
          color: AppTheme.surface,
          borderRadius: BorderRadius.circular(AppTheme.radius),
          border: Border.all(color: AppTheme.line),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                CircleAvatar(
                  backgroundColor: AppTheme.accentSoft,
                  foregroundColor: AppTheme.primary,
                  child: Text(_initials(client.nombreCompleto)),
                ),
                const SizedBox(width: AppTheme.space2),
                Expanded(
                  child: Text(
                    client.nombreCompleto,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                _statusBadge(client),
                _clientMenu(context, role, client),
              ],
            ),
            const SizedBox(height: AppTheme.space3),
            if (!AppEnv.demoMode && client.demoMetadata == null)
              _detailLine(
                  'CURP', _contactValue(client.curp, 'CURP no registrada')),
            if (client.telefono != null)
              _detailLine('Teléfono', client.telefono!),
            if (client.correoElectronico != null)
              _detailLine('Correo', client.correoElectronico!),
            _detailLine('Asesor', _clientAdvisor(client) ?? _missingAdvisor),
            _detailLine(
                'Servicio',
                _clientServices(client).isEmpty
                    ? _missingService
                    : _clientServices(client).join(', ')),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: () => _openClient(context, client),
                icon: const Icon(Icons.arrow_forward, size: 18),
                label: const Text('Ver detalle'),
              ),
            ),
          ],
        ),
      );

  Widget _detailLine(String label, String value) => Padding(
        padding: const EdgeInsets.only(bottom: AppTheme.space2),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(width: 112, child: Text(label)),
            Expanded(child: Text(value)),
          ],
        ),
      );

  bool _canRegister(UserRole role) => const {
        UserRole.asesor,
        UserRole.administrador,
        UserRole.administradorFinanciero,
      }.contains(role);

  String? _clientAdvisor(ClienteModel client) =>
      AppEnv.demoMode ? client.demoMetadata?.advisorName : client.asesorNombre;

  String get _missingAdvisor => AppEnv.demoMode ? '—' : 'Sin asesor asignado';

  String get _missingService =>
      AppEnv.demoMode ? '—' : 'Sin servicio contratado';

  String? _clientStatus(ClienteModel client) =>
      AppEnv.demoMode ? client.demoMetadata?.status : client.estadoOperativo;

  List<String> _clientServices(ClienteModel client) => AppEnv.demoMode
      ? [if (client.demoMetadata?.service case final service?) service]
      : client.servicios;

  Widget _statusBadge(ClienteModel client) {
    final status = _clientStatus(client);
    if (status == null) return const Text('—');
    final tone = switch (status) {
      'Activo' => AppBadgeTone.success,
      'Pausado' => AppBadgeTone.danger,
      _ => AppBadgeTone.warning,
    };
    return AppBadge(label: status, tone: tone);
  }

  Widget _clientMenu(
    BuildContext context,
    UserRole role,
    ClienteModel client,
  ) =>
      PopupMenuButton<_ClientAction>(
        tooltip: 'Acciones de ${client.nombreCompleto}',
        onSelected: (action) async {
          switch (action) {
            case _ClientAction.view:
              if (!AppEnv.demoMode) {
                context.go('/clientes/${client.id}');
                return;
              }
              await _showClientDialog(context, role,
                  client: client, mode: _ClientDialogMode.view);
            case _ClientAction.edit:
              if (!AppEnv.demoMode) {
                try {
                  final detail = await ref
                      .read(clientesRepositoryProvider)
                      .findOne(client.id);
                  if (!context.mounted) return;
                  await _showClientDialog(context, role,
                      client: detail,
                      advisorLabel: _clientAdvisor(client),
                      mode: _ClientDialogMode.edit);
                } catch (_) {
                  if (!context.mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                    content: Text(
                        'No se pudo cargar el cliente. Inténtalo de nuevo.'),
                  ));
                }
                return;
              }
              await _showClientDialog(context, role,
                  client: client, mode: _ClientDialogMode.edit);
            case _ClientAction.toggleStatus:
              await _confirmStatusToggle(context, role, client);
            case _ClientAction.delete:
              await _confirmDelete(context, role, client);
          }
        },
        itemBuilder: (context) => [
          const PopupMenuItem(
            value: _ClientAction.view,
            child: Text('Ver cliente'),
          ),
          if (role == UserRole.administrador ||
              role == UserRole.asesor ||
              (!AppEnv.demoMode && role == UserRole.administradorFinanciero))
            const PopupMenuItem(
              value: _ClientAction.edit,
              child: Text('Editar cliente'),
            ),
          if (_clientStatus(client) != null &&
              (AppEnv.demoMode ||
                  role == UserRole.administrador ||
                  role == UserRole.administradorFinanciero))
            PopupMenuItem(
              value: _ClientAction.toggleStatus,
              child: Text(_clientStatus(client) == 'Pausado'
                  ? 'Reactivar cliente'
                  : 'Pausar cliente'),
            ),
          if (AppEnv.demoMode && _canDeleteClient(role, client))
            const PopupMenuItem(
              value: _ClientAction.delete,
              child: Text('Eliminar cliente'),
            ),
        ],
      );

  bool _canDeleteClient(UserRole role, ClienteModel client) =>
      (role == UserRole.administrador ||
          role == UserRole.administradorFinanciero) &&
      client.demoMetadata?.status == 'Pausado' &&
      !_hasRelatedRecords(client.id);

  bool _hasRelatedRecords(String clientId) {
    final hasContract = ContratosDemoFixtures.contracts
        .any((contract) => contract.clienteId == clientId);
    if (hasContract) return true;
    final contractIds = ContratosDemoFixtures.contracts
        .where((contract) => contract.clienteId == clientId)
        .map((contract) => contract.id)
        .toSet();
    return PagosDemoFixtures.payments
        .any((payment) => contractIds.contains(payment.contratoId));
  }

  Future<void> _confirmStatusToggle(
    BuildContext context,
    UserRole role,
    ClienteModel client,
  ) async {
    final paused = _clientStatus(client) == 'Pausado';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AppDialog(
        title: paused ? 'Reactivar cliente' : 'Pausar cliente',
        description: paused
            ? 'El cliente volverÃ¡ a aparecer como activo.'
            : 'El cliente dejarÃ¡ de aparecer como activo.',
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(paused ? 'Reactivar' : 'Pausar'),
          ),
        ],
        child:
            Text('¿Confirmas cambiar el estado de ${client.nombreCompleto}?'),
      ),
    );
    if (confirmed != true || !mounted || !context.mounted) return;
    await waitForDialogDismissal();
    if (!mounted || !context.mounted) return;
    try {
      if (AppEnv.demoMode) {
        ref
            .read(clientesControllerProvider(role).notifier)
            .toggleStatusDemo(client.id);
      } else {
        await ref
            .read(clientesControllerProvider(role).notifier)
            .setPaused(client.id, !paused);
      }
      if (!mounted || !context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(paused ? 'Cliente reactivado.' : 'Cliente pausado.'),
      ));
    } on StateError catch (error) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error.message)));
    } catch (error) {
      if (!mounted || !context.mounted) return;
      final message = switch (error) {
        DioException() => ApiErrorModel.fromObject(error).message,
        FormatException() => 'El servidor no confirmó el cambio de estado.',
        _ => 'No se pudo cambiar el estado del cliente. Inténtalo de nuevo.',
      };
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    }
  }

  Future<void> _confirmDelete(
    BuildContext context,
    UserRole role,
    ClienteModel client,
  ) async {
    if (!_canDeleteClient(role, client)) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AppDialog(
        title: 'Eliminar cliente',
        description: 'Esta acción no se puede deshacer.',
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Eliminar'),
          ),
        ],
        child: Text(
          '¿Confirmas eliminar a ${client.nombreCompleto}?',
        ),
      ),
    );
    if (confirmed != true || !mounted || !context.mounted) return;
    await waitForDialogDismissal();
    if (!mounted || !context.mounted) return;
    try {
      ref.read(clientesControllerProvider(role).notifier).deleteDemo(client.id);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Cliente eliminado.')),
      );
    } on StateError catch (error) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error.message)));
    }
  }

  Future<void> _showClientDialog(
    BuildContext context,
    UserRole role, {
    ClienteModel? client,
    String? advisorLabel,
    required _ClientDialogMode mode,
  }) async {
    if (mode == _ClientDialogMode.create && !_canRegister(role)) return;
    final realCreate = !AppEnv.demoMode && mode == _ClientDialogMode.create;
    final realEdit = !AppEnv.demoMode && mode == _ClientDialogMode.edit;
    final administrativeAssignment =
        (realCreate || realEdit) && role != UserRole.asesor;
    var advisorBlocked = (client?.cantidadContratos ?? 0) > 0;
    final contractsUnknown = realEdit && client?.cantidadContratos == null;
    final session = ref.read(authControllerProvider).valueOrNull;
    final canEdit = client == null ||
        role == UserRole.administrador ||
        role == UserRole.administradorFinanciero ||
        (role == UserRole.asesor &&
            (!AppEnv.demoMode ||
                (client.demoMetadata?.assignedToCurrentAdvisor ?? false)));
    if (mode == _ClientDialogMode.edit && !canEdit) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('No tienes permiso para editar este cliente.')),
      );
      return;
    }
    final formKey = GlobalKey<FormState>();
    var nombre = client?.nombre ?? '';
    var apellidoPaterno = client?.apellidoPaterno ?? '';
    var apellidoMaterno = client?.apellidoMaterno ?? '';
    var telefono = client?.telefono ?? '';
    var correo = client?.correoElectronico ?? '';
    var curp = client?.curp ?? '';
    var rfc = client?.rfc ?? '';
    var ingreso =
        _dateInput(realCreate ? DateTime.now() : client?.fechaIngreso);
    var nacimiento = _dateInput(client?.fechaNacimiento);
    var direccion = client?.direccion ?? '';
    var referido = client?.referidoPor ?? '';
    var observaciones = client?.observaciones ?? '';
    final ingresoController = TextEditingController(text: ingreso);
    final nacimientoController = TextEditingController(text: nacimiento);
    final List<UsuarioModel> advisors = AppEnv.demoMode
        ? UsuariosRepository()
            .listDemo()
            .where((user) => user.rolId == 'demo-role-asesor' && user.activo)
            .toList()
        : const [];
    var advisorId = (realCreate
            ? (role == UserRole.asesor ? session?.id : null)
            : client?.asesorId ??
                (realEdit && role == UserRole.asesor ? session?.id : null)) ??
        advisors
            .where((user) =>
                user.nombreCompleto == client?.demoMetadata?.advisorName)
            .map((user) => user.id)
            .firstOrNull ??
        advisors.firstOrNull?.id;
    String? advisorName() => advisors
        .where((user) => user.id == advisorId)
        .map((user) => user.nombreCompleto)
        .firstOrNull;
    final readOnly = mode == _ClientDialogMode.view;
    final title = switch (mode) {
      _ClientDialogMode.create => 'Registrar cliente',
      _ClientDialogMode.edit => 'Editar cliente',
      _ClientDialogMode.view => 'Datos del cliente',
    };
    var saving = false;
    String? saveError;
    try {
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (dialogContext, setDialogState) => AppDialog(
            title: title,
            description: saveError ?? client?.nombreCompleto,
            maxWidth: 760,
            actions: [
              TextButton(
                onPressed: saving ? null : () => Navigator.pop(dialogContext),
                child: Text(readOnly ? 'Cerrar' : 'Cancelar'),
              ),
              if (!readOnly)
                FilledButton.icon(
                  onPressed: saving
                      ? null
                      : () async {
                          if (!formKey.currentState!.validate()) return;
                          formKey.currentState!.save();
                          final controller = ref.read(
                            clientesControllerProvider(role).notifier,
                          );
                          if (realCreate || realEdit) {
                            setDialogState(() {
                              saving = true;
                              saveError = null;
                            });
                            try {
                              final input = ClienteModel(
                                id: client?.id ?? '',
                                nombre: nombre,
                                apellidoPaterno: apellidoPaterno,
                                apellidoMaterno: _nullable(apellidoMaterno),
                                telefono: _nullable(telefono),
                                correoElectronico: _nullable(correo),
                                curp: _nullable(curp)?.toUpperCase(),
                                rfc: _nullable(rfc)?.toUpperCase(),
                                fechaNacimiento: _parseDate(nacimiento),
                                direccion: _nullable(direccion),
                                referidoPor: _nullable(referido),
                                observaciones: _nullable(observaciones),
                              );
                              final repository =
                                  ref.read(clientesRepositoryProvider);
                              if (realEdit) {
                                await repository.update(input,
                                    includeOptionalFields: true,
                                    changeAdvisor: administrativeAssignment &&
                                        !advisorBlocked &&
                                        !contractsUnknown &&
                                        advisorId != client?.asesorId,
                                    asesorId: advisorId);
                                if (mounted) {
                                  ref.invalidate(clienteDetalleProvider(
                                      (id: input.id, role: role)));
                                }
                              } else {
                                await repository.create(input,
                                    asesorId: administrativeAssignment
                                        ? advisorId
                                        : null);
                              }
                            } catch (error) {
                              if (!dialogContext.mounted) return;
                              final data = error is DioException
                                  ? error.response?.data
                                  : null;
                              final message =
                                  data is Map ? data['message'] : null;
                              setDialogState(() {
                                saving = false;
                                if (data is Map &&
                                    data['codigo'] == 'CLIENTE_CON_CONTRATOS') {
                                  advisorBlocked = true;
                                  advisorId = client?.asesorId;
                                }
                                saveError = message is List
                                    ? message.join('\n')
                                    : message is String
                                        ? message
                                        : 'No se pudo guardar el cliente. Inténtalo de nuevo.';
                              });
                              return;
                            }
                            if (dialogContext.mounted) {
                              Navigator.pop(dialogContext);
                            }
                            await waitForDialogDismissal();
                            if (mounted) await controller.load();
                            return;
                          }
                          final updatedClient = client == null
                              ? null
                              : ClienteModel(
                                  id: client.id,
                                  nombre: nombre,
                                  apellidoPaterno: apellidoPaterno,
                                  apellidoMaterno: _nullable(apellidoMaterno),
                                  telefono: _nullable(telefono),
                                  correoElectronico: _nullable(correo),
                                  curp: _nullable(curp),
                                  rfc: _nullable(rfc),
                                  asesorId: advisorId,
                                  fechaIngreso: _parseDate(ingreso),
                                  fechaNacimiento: _parseDate(nacimiento),
                                  direccion: _nullable(direccion),
                                  referidoPor: _nullable(referido),
                                  observaciones: _nullable(observaciones),
                                  demoMetadata: (
                                    status:
                                        client.demoMetadata?.status ?? 'Activo',
                                    advisorName: advisorName(),
                                    service: client.demoMetadata?.service,
                                    assignedToCurrentAdvisor: client
                                            .demoMetadata
                                            ?.assignedToCurrentAdvisor ??
                                        false,
                                  ),
                                );
                          Navigator.pop(dialogContext);
                          await waitForDialogDismissal();
                          if (!mounted) return;
                          if (updatedClient == null) {
                            controller.createDemo(
                              nombre: nombre,
                              apellidoPaterno: apellidoPaterno,
                              apellidoMaterno: _nullable(apellidoMaterno),
                              telefono: _nullable(telefono),
                              correoElectronico: _nullable(correo),
                              curp: _nullable(curp),
                              rfc: _nullable(rfc),
                              asesorId: advisorId,
                              asesorNombre: advisorName(),
                              fechaIngreso: _parseDate(ingreso),
                              fechaNacimiento: _parseDate(nacimiento),
                            );
                          } else {
                            controller.updateDemo(updatedClient);
                          }
                        },
                  icon: const Icon(Icons.save_outlined),
                  label: const Text('Guardar'),
                ),
            ],
            child: Form(
              key: formKey,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final width = constraints.maxWidth > 520
                      ? (constraints.maxWidth - AppTheme.space3) / 2
                      : constraints.maxWidth;
                  Widget field(
                    String label,
                    String value,
                    ValueChanged<String> onSaved, {
                    TextInputType? keyboardType,
                    int maxLines = 1,
                    String? Function(String?)? validator,
                    bool enabled = true,
                  }) =>
                      SizedBox(
                        width: width,
                        child: TextFormField(
                          initialValue: value,
                          enabled: enabled && !readOnly,
                          keyboardType: keyboardType,
                          maxLines: maxLines,
                          decoration: InputDecoration(labelText: label),
                          validator: validator,
                          onSaved: (value) => onSaved(value?.trim() ?? ''),
                        ),
                      );
                  Widget dateField(
                    String label,
                    TextEditingController controller,
                    ValueChanged<String> onSaved, {
                    bool enabled = true,
                  }) =>
                      SizedBox(
                        width: width,
                        child: TextFormField(
                          controller: controller,
                          readOnly: true,
                          enabled: !readOnly && enabled,
                          decoration: InputDecoration(
                            labelText: label,
                            suffixIcon:
                                const Icon(Icons.calendar_today_outlined),
                          ),
                          validator: enabled ? _required : null,
                          onTap: readOnly
                              ? null
                              : () async {
                                  final initial = _parseDate(controller.text) ??
                                      DateTime.now();
                                  final picked = await showDatePicker(
                                    context: context,
                                    initialDate: initial,
                                    firstDate: DateTime(1900),
                                    lastDate: DateTime.now(),
                                  );
                                  if (picked != null) {
                                    controller.text = _date(picked);
                                  }
                                },
                          onSaved: (value) => onSaved(value?.trim() ?? ''),
                        ),
                      );
                  final advisorItems = advisors
                      .map(
                        (user) => DropdownMenuItem<String>(
                          value: user.id,
                          child: Text(user.nombreCompleto),
                        ),
                      )
                      .toList();
                  return Wrap(
                    spacing: AppTheme.space3,
                    runSpacing: AppTheme.space3,
                    children: [
                      field('Nombre *', nombre, (value) => nombre = value,
                          validator: _required),
                      field('Apellido paterno *', apellidoPaterno,
                          (value) => apellidoPaterno = value,
                          validator: _required),
                      field('Apellido materno *', apellidoMaterno,
                          (value) => apellidoMaterno = value,
                          validator: _required),
                      field('Teléfono *', telefono, (value) => telefono = value,
                          keyboardType: TextInputType.phone,
                          validator: _required),
                      field('Correo electrónico', correo,
                          (value) => correo = value,
                          keyboardType: TextInputType.emailAddress,
                          validator: _emailValidator),
                      field('CURP *', curp, (value) => curp = value,
                          validator: _required),
                      field('RFC *', rfc, (value) => rfc = value,
                          validator: _required),
                      dateField('Fecha de ingreso *', ingresoController,
                          (value) => ingreso = value,
                          enabled: AppEnv.demoMode),
                      dateField('Fecha de nacimiento *', nacimientoController,
                          (value) => nacimiento = value),
                      SizedBox(
                        width: width,
                        child: administrativeAssignment
                            ? ClienteAsesorField(
                                key: ValueKey(advisorBlocked),
                                initialId: client?.asesorId,
                                currentName:
                                    client?.asesorNombre ?? advisorLabel,
                                label: 'Asesor',
                                blocked: advisorBlocked,
                                contractsUnknown: contractsUnknown,
                                busy: saving,
                                onChanged: (id) =>
                                    setDialogState(() => advisorId = id),
                              )
                            : DropdownButtonFormField<String>(
                                initialValue: advisorId,
                                isExpanded: true,
                                decoration: const InputDecoration(
                                    labelText: 'Asesor *'),
                                hint: !AppEnv.demoMode && advisorId == null
                                    ? const Text('No asignado')
                                    : null,
                                items: !AppEnv.demoMode
                                    ? [
                                        if (advisorId != null)
                                          DropdownMenuItem(
                                              value: advisorId,
                                              child: Text(realEdit
                                                  ? (client?.asesorNombre ??
                                                      advisorLabel ??
                                                      (role == UserRole.asesor
                                                          ? session?.name
                                                          : null) ??
                                                      '—')
                                                  : session?.name ?? '—'))
                                      ]
                                    : advisorItems,
                                onChanged: readOnly || !AppEnv.demoMode
                                    ? null
                                    : (value) => advisorId = value,
                                validator: (value) => !AppEnv.demoMode
                                    ? null
                                    : value == null
                                        ? 'Selecciona un asesor'
                                        : null,
                              ),
                      ),
                      field(
                          'Dirección', direccion, (value) => direccion = value,
                          maxLines: 2),
                      field('Referido por', referido,
                          (value) => referido = value),
                      field(
                        'Estatus',
                        AppEnv.demoMode
                            ? client?.demoMetadata?.status ?? 'Activo'
                            : realCreate
                                ? 'Activo'
                                : client?.estadoOperativo ?? '—',
                        (_) {},
                        enabled: false,
                      ),
                      field('Observaciones', observaciones,
                          (value) => observaciones = value,
                          maxLines: 3),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      );
      await waitForDialogDismissal();
    } finally {
      ingresoController.dispose();
      nacimientoController.dispose();
    }
  }

  String _dateInput(DateTime? date) => date == null ? '' : _date(date);

  String _date(DateTime date) => '${date.day.toString().padLeft(2, '0')}/'
      '${date.month.toString().padLeft(2, '0')}/${date.year}';

  DateTime? _parseDate(String value) {
    final parts = value.split('/');
    if (parts.length != 3) return null;
    return DateTime.tryParse('${parts[2]}-${parts[1]}-${parts[0]}');
  }

  String? _required(String? value) =>
      value == null || value.trim().isEmpty ? 'Campo obligatorio' : null;

  String? _emailValidator(String? value) {
    if (value == null || value.trim().isEmpty) return null;
    return RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(value.trim())
        ? null
        : 'Correo no vÃ¡lido';
  }

  String? _nullable(String value) => value.trim().isEmpty ? null : value.trim();

  Widget _pagination(
    BuildContext context,
    int filteredCount,
    int totalCount,
    int page,
    int pageCount,
  ) {
    final first = filteredCount == 0 ? 0 : (page - 1) * _pageSize + 1;
    final last = (page * _pageSize).clamp(0, filteredCount);
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: AppTheme.space3,
      runSpacing: AppTheme.space2,
      children: [
        Text('Mostrando $first–$last de $filteredCount clientes'),
        if (filteredCount != totalCount)
          TextButton(
            onPressed: () => setState(() {
              _query = '';
              _statusFilter = 'Todos los estados';
              _serviceFilter = 'Todos los servicios';
              _page = 1;
            }),
            child: const Text('Limpiar filtros'),
          ),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              tooltip: 'Página anterior',
              onPressed: page > 1 ? () => setState(() => _page--) : null,
              icon: const Icon(Icons.chevron_left),
            ),
            Text('$page de $pageCount'),
            IconButton(
              tooltip: 'Página siguiente',
              onPressed:
                  page < pageCount ? () => setState(() => _page++) : null,
              icon: const Icon(Icons.chevron_right),
            ),
          ],
        ),
      ],
    );
  }

  String _initials(String fullName) {
    final parts = fullName.split(' ');
    if (parts.length < 2) return parts.first.substring(0, 1).toUpperCase();
    return '${parts.first.substring(0, 1)}${parts[1].substring(0, 1)}'
        .toUpperCase();
  }

  void _openClient(BuildContext context, ClienteModel client) =>
      context.go('/clientes/${client.id}');
}
