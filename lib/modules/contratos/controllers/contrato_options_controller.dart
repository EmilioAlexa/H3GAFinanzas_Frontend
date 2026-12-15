import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/network/api_client.dart';
import '../../auth/auth.dart';
import '../models/estados_operativos.dart';
import '../models/servicio_model.dart';
import '../repositories/contratos_repository.dart';

typedef ContractPerson = ({String id, String name});
typedef ContractOptions = ({
  List<ContractPerson> clients,
  List<ContractPerson> advisors,
  List<ServicioModel> services,
  List<({int id, String name})> states,
  String? advisorMessage,
  bool documentsReady,
  bool idempotencyReady,
  List<({int id, String name})> saleTypes,
});

final contratoOptionsProvider = FutureProvider.autoDispose
    .family<ContractOptions, UserRole>((ref, role) async {
  final repository = ref.watch(contratosRepositoryProvider);
  final dio = ref.watch(apiClientProvider);
  String name(Map<String, dynamic> row) => [
        row['nombre'],
        row['apellido_paterno'],
        row['apellido_materno']
      ].whereType<String>().where((s) => s.isNotEmpty).join(' ');
  final options =
      (await dio.get<Map<String, dynamic>>('/finanzas/contratos/opciones'))
          .data!;
  final services = (options['servicios'] as List)
      .map((e) => ServicioModel.fromJson(Map<String, dynamic>.from(e as Map)))
      .toList();
  List<({int id, String name})> catalog(String key) => (options[key] as List)
      .map((e) => (id: (e as Map)['id'] as int, name: e['nombre'] as String))
      .toList();
  final states = catalog('estados')
      .where((state) => estadosContractualesOperativos.contains(state.name))
      .toList();
  final saleTypes = catalog('tipos_venta');
  final clients = await repository.readAll('/clientes');
  var advisors = <ContractPerson>[];
  String? advisorMessage;
  if (role == UserRole.administrador ||
      role == UserRole.administradorFinanciero) {
    advisors = (options['asesores'] as List? ?? const [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .map((e) => (id: e['id'] as String, name: name(e)))
        .toList();
    if (advisors.isEmpty) {
      advisorMessage = 'No hay asesores activos disponibles.';
    }
  }
  return (
    clients: clients
        .where((e) => e['pausado'] != true)
        .map((e) => (id: e['id'] as String, name: name(e)))
        .toList(),
    advisors: advisors,
    services: services,
    saleTypes: saleTypes,
    states: states,
    documentsReady: (options['capacidades'] as Map?)?['documentos'] == true,
    idempotencyReady:
        (options['capacidades'] as Map?)?['alta_idempotente'] == true,
    advisorMessage: advisorMessage,
  );
});
