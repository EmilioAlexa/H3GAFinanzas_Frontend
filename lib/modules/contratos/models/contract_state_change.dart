import 'dart:math';

/// A retry reuses this identity; changing target or reason starts another operation.
class ContractStateChange {
  ContractStateChange({required this.state, required this.reason})
      : requestId = _uuid();
  final String state;
  final String? reason;
  final String requestId;
  Map<String, Object?> toJson() => {
        'estado': state,
        'solicitud_id': requestId,
        if (reason != null) 'motivo': reason,
      };
  static String _uuid() {
    final random = Random.secure();
    final bytes = List.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 15) | 64;
    bytes[8] = (bytes[8] & 63) | 128;
    final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  }
}
