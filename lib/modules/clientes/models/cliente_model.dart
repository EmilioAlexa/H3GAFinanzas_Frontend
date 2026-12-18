typedef ClienteDemoMetadata = ({
  String status,
  String? advisorName,
  String? service,
  bool assignedToCurrentAdvisor,
});

class ClienteModel {
  const ClienteModel({
    required this.id,
    required this.nombre,
    required this.apellidoPaterno,
    this.apellidoMaterno,
    this.telefono,
    this.correoElectronico,
    this.curp,
    this.rfc,
    this.asesorId,
    this.fechaIngreso,
    this.fechaNacimiento,
    this.direccion,
    this.referidoPor,
    this.observaciones,
    this.demoMetadata,
    this.asesorNombre,
    this.servicios = const [],
    this.pausado,
    this.cantidadContratos,
  });

  final String id;
  final String nombre;
  final String apellidoPaterno;
  final String? apellidoMaterno;
  final String? telefono;
  final String? correoElectronico;
  final String? curp;
  final String? rfc;
  final String? asesorId;
  final String? asesorNombre;
  final List<String> servicios;
  final bool? pausado;
  final int? cantidadContratos;

  String? get estadoOperativo => pausado == null
      ? null
      : pausado!
          ? 'Pausado'
          : 'Activo';

  ClienteModel withPaused(bool value) => ClienteModel(
        id: id,
        nombre: nombre,
        apellidoPaterno: apellidoPaterno,
        apellidoMaterno: apellidoMaterno,
        telefono: telefono,
        correoElectronico: correoElectronico,
        curp: curp,
        rfc: rfc,
        asesorId: asesorId,
        asesorNombre: asesorNombre,
        servicios: servicios,
        pausado: value,
        cantidadContratos: cantidadContratos,
        fechaIngreso: fechaIngreso,
        fechaNacimiento: fechaNacimiento,
        direccion: direccion,
        referidoPor: referidoPor,
        observaciones: observaciones,
        demoMetadata: demoMetadata,
      );
  final DateTime? fechaIngreso;
  final DateTime? fechaNacimiento;
  final String? direccion;
  final String? referidoPor;
  final String? observaciones;

  /// Campos de la muestra Figma que no son parte de los DTO actuales.
  final ClienteDemoMetadata? demoMetadata;

  factory ClienteModel.fromApi(Map<String, dynamic> json) => ClienteModel(
        id: _apiString(json['id']),
        nombre: _apiString(json['nombre']),
        apellidoPaterno: _apiString(json['apellido_paterno']),
        apellidoMaterno: _apiNullableString(json['apellido_materno']),
        telefono: _apiNullableString(json['telefono']),
        correoElectronico: _apiNullableString(json['correo_electronico']),
        curp: _apiNullableString(json['curp']),
        rfc: _apiNullableString(json['rfc']),
        asesorId: _apiNullableString(json['asesor_id']),
        asesorNombre: _advisorName(json['usuarios']),
        servicios: _serviceNames(json['contratos']),
        pausado: json['pausado'] is bool ? json['pausado'] as bool : null,
        cantidadContratos: switch (json['_count']) {
          {'contratos': final int count} when count >= 0 => count,
          _ => null,
        },
        fechaIngreso: _apiDate(json['fecha_ingreso']),
        fechaNacimiento: _apiDate(json['fecha_nacimiento']),
        direccion: _apiNullableString(json['domicilio']),
        referidoPor: _apiNullableString(json['referido_por']),
        observaciones: _apiNullableString(json['observaciones_generales']),
      );

  String get nombreCompleto => [
        nombre,
        apellidoPaterno,
        if (apellidoMaterno != null && apellidoMaterno!.isNotEmpty)
          apellidoMaterno!,
      ].join(' ');

  Map<String, Object?> toApiPayload() => {
        'nombre': nombre,
        'apellido_paterno': apellidoPaterno,
        'apellido_materno': apellidoMaterno,
        'telefono': telefono,
        'correo_electronico': correoElectronico,
        'curp': curp,
        'rfc': rfc,
        if (fechaNacimiento != null)
          'fecha_nacimiento':
              fechaNacimiento!.toIso8601String().split('T').first,
        if (direccion != null) 'domicilio': direccion,
        if (referidoPor != null) 'referido_por': referidoPor,
        if (observaciones != null) 'observaciones_generales': observaciones,
      };
}

String? _advisorName(Object? value) {
  if (value is! Map) return null;
  final name = ['nombre', 'apellido_paterno', 'apellido_materno']
      .map((key) => _apiNullableString(value[key])?.trim() ?? '')
      .where((part) => part.isNotEmpty)
      .join(' ');
  return name.isEmpty ? null : name;
}

List<String> _serviceNames(Object? value) {
  if (value is! List) return const [];
  final names = <String>{};
  for (final contract in value) {
    if (contract is! Map) continue;
    final service = contract['servicios'];
    if (service is! Map) continue;
    final name = _apiNullableString(service['nombre'])?.trim();
    if (name != null && name.isNotEmpty) names.add(name);
  }
  return List.unmodifiable(names);
}

String _apiString(Object? value) => value is String ? value : '';

String? _apiNullableString(Object? value) => value is String ? value : null;

typedef ClienteAsesor = ({String id, String nombre});

ClienteAsesor? clienteAsesorFromApi(Map<Object?, Object?> json) {
  final id = _apiNullableString(json['id']);
  final nombre = _advisorName(json);
  if (id == null || id.isEmpty || nombre == null) return null;
  return (id: id, nombre: nombre);
}

DateTime? _apiDate(Object? value) =>
    value is String ? DateTime.tryParse(value) : null;
