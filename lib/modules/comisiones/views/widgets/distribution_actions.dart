import 'dart:math';

import 'package:decimal/decimal.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pdfrx/pdfrx.dart';

import '../../../../core/network/api_error_model.dart';
import '../../../../core/network/finanzas_api.dart';
import '../../../../core/platform/file_platform_factory.dart';
import '../../../../core/utils/money_formatter.dart';
import '../../../../core/widgets/app_dialog.dart';

final distributionPreviewProvider = FutureProvider.autoDispose
    .family<DistributionPreview, (String, String)>((ref, scope) {
  return DistributionPreview.fetch(ref.watch(finanzasApiProvider), scope.$2);
});

// Preserve the same confirmation attempt when the result is uncertain.
final _confirmationAttemptsProvider =
    Provider((ref) => <(String, String), _ConfirmationAttempt>{});

class DistributionPreview {
  DistributionPreview(this.lines, this.version,
      {this.needsConfiguration = false});

  final bool needsConfiguration;

  final List<DistributionLine> lines;
  final String? version;

  static Future<DistributionPreview> fetch(
      FinanzasApi api, String paymentId) async {
    final response = await api.dio.get<dynamic>(
        '/finanzas/pagos/$paymentId/distribucion/confirmacion',
        options: Options(receiveTimeout: const Duration(seconds: 20)));
    final data = apiMap(response.data);
    final rows = data['conceptos'];
    if (rows is! List) {
      throw const FormatException('Vista previa no disponible.');
    }
    return DistributionPreview(
        rows.map((value) => DistributionLine(apiMap(value))).toList(),
        data['version_distribucion'] as String?,
        needsConfiguration: data['requiere_configuracion'] == true);
  }

  DistributionLine? line(String id) =>
      lines.where((row) => row.id == id).firstOrNull;
}

class DistributionLine {
  DistributionLine(this._data) {
    if (id.isEmpty ||
        concept.isEmpty ||
        _data['estado'] is! String ||
        Decimal.tryParse(apiText(_data['importe'])) == null ||
        Decimal.tryParse(percentage) == null) {
      throw const FormatException(
          'La distribución llegó incompleta. Vuelve a consultar.');
    }
  }
  final Map<String, dynamic> _data;

  String get id => apiText(_data['id']);
  String get concept => apiText(_data['concepto']);
  String get receiver => _data['receptor'] as String? ?? 'Destino contable';
  String get percentage => apiText(_data['porcentaje']);
  Decimal get amount => Decimal.parse(apiText(_data['importe']));
  bool get dispersed => _data['estado'] == 'Dispersada';
  String? get block => _data['bloqueo'] as String?;
  String? get confirmationId => _data['confirmacion_solicitud_id'] as String?;
  String? get version => _data['version_linea'] as String?;
  bool get administrativelyConfirmed =>
      _data['confirmacion_administrativa'] == true;
  Object? get confirmedAt => _data['confirmada_en'];
  Map<String, dynamic> get transfer => apiMap(_data['transferencia']);
}

String newCommissionRequestId() {
  final random = Random.secure();
  final bytes = List.generate(16, (_) => random.nextInt(256));
  bytes[6] = (bytes[6] & 15) | 64;
  bytes[8] = (bytes[8] & 63) | 128;
  final hex =
      bytes.map((value) => value.toRadixString(16).padLeft(2, '0')).join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-'
      '${hex.substring(16, 20)}-${hex.substring(20)}';
}

String distributionError(Object error) {
  if (error is FormatException) return error.message.toString();
  if (error is DioException) {
    final status = error.response?.statusCode;
    if (status == 413) return 'El comprobante excede el tamaño permitido.';
    if (status == 400 ||
        status == 404 ||
        status == 409 ||
        (status != null && status >= 500)) {
      final message = apiMap(error.response?.data)['message'];
      if (message is String) return message;
      if (message is List) {
        final errors = message.whereType<String>().toList();
        if (errors.isNotEmpty) return errors.join('\n');
      }
    }
  }
  return ApiErrorModel.fromObject(error).message;
}

bool _uncertain(Object error) {
  if (error is! DioException) return true;
  final status = error.response?.statusCode;
  return status == null || status >= 500;
}

class _ConfirmationAttempt {
  _ConfirmationAttempt(this.lines, this.general, this.version)
      : id = newCommissionRequestId();

  final String id;
  final List<DistributionLine> lines;
  final bool general;
  final String? version;
}

class AdministrativeDistributionDialog extends ConsumerStatefulWidget {
  const AdministrativeDistributionDialog({
    required this.scope,
    required this.lines,
    required this.general,
    this.version,
    super.key,
  });

  final (String, String) scope;
  final List<DistributionLine> lines;
  final bool general;
  final String? version;

  @override
  ConsumerState<AdministrativeDistributionDialog> createState() =>
      _AdministrativeDistributionDialogState();
}

class _AdministrativeDistributionDialogState
    extends ConsumerState<AdministrativeDistributionDialog> {
  late final Map<(String, String), _ConfirmationAttempt> _attempts;
  late final _ConfirmationAttempt _attempt;
  bool _busy = false;
  bool _sent = false;
  bool _unclear = false;
  bool _canResend = false;
  String? _message;

  @override
  void initState() {
    super.initState();
    _attempts = ref.read(_confirmationAttemptsProvider);
    final pending = _attempts[widget.scope];
    _attempt = pending ??
        _ConfirmationAttempt(widget.lines, widget.general, widget.version);
    if (pending != null) {
      _sent = true;
      _unclear = true;
      _message = 'Hay una confirmación pendiente de verificar.';
    }
  }

  Future<void> _submit() async {
    if (_busy || (_sent && !_canResend)) return;
    setState(() {
      _busy = true;
      _sent = true;
      _canResend = false;
    });
    _attempts[widget.scope] = _attempt;
    final api = ref.read(finanzasApiProvider);
    try {
      await api.dio.post<dynamic>(
        '/finanzas/pagos/${widget.scope.$2}/distribucion/confirmar',
        data: {
          'comision_ids': _attempt.lines.map((row) => row.id).toList(),
          'general': _attempt.general,
          'solicitud_id': _attempt.id,
          if (_attempt.version != null)
            'version_distribucion': _attempt.version,
        },
        options: Options(receiveTimeout: const Duration(seconds: 30)),
      );
      _attempts.remove(widget.scope);
      _unclear = false;
      _message = 'Confirmación administrativa registrada.';
    } catch (error) {
      _unclear = _uncertain(error);
      _message = distributionError(error);
      if (_unclear ||
          error is DioException && error.response?.statusCode == 409) {
        await _checkResult(api);
      } else {
        _attempts.remove(widget.scope);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _checkResult(FinanzasApi api) async {
    try {
      final latest = await DistributionPreview.fetch(api, widget.scope.$2);
      final selected = _attempt.lines.map((row) => row.id).toSet();
      if (selected
          .every((id) => latest.line(id)?.confirmationId == _attempt.id)) {
        _attempts.remove(widget.scope);
        _unclear = false;
        _message =
            'Confirmación administrativa registrada. Verificada en el historial.';
        return;
      }
      final selectedStillEligible = selected.every(
          (id) => latest.line(id) != null && latest.line(id)!.block == null);
      final remaining = latest.lines
          .where((row) => !row.dispersed)
          .map((row) => row.id)
          .toSet();
      if (!selectedStillEligible ||
          (_attempt.version != null && latest.version != _attempt.version) ||
          (_attempt.general && !setEquals(selected, remaining))) {
        _attempts.remove(widget.scope);
        _unclear = false;
        _message = 'La distribución cambió. Cierra y revisa el estado actual.';
        return;
      }
      if (_unclear) {
        _canResend = true;
        _message =
            'La confirmación aún no aparece. Puedes consultar o reenviar el mismo intento.';
      } else {
        _attempts.remove(widget.scope);
      }
    } catch (_) {
      _canResend = false;
      _message =
          'No se pudo consultar el resultado. Vuelve a consultar cuando se restablezca la conexión.';
    }
  }

  Future<void> _recheck() async {
    if (_busy) return;
    setState(() => _busy = true);
    await _checkResult(ref.read(finanzasApiProvider));
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final eligible = _attempt.lines.where((row) => row.block == null);
    final total = eligible.fold(Decimal.zero, (sum, row) => sum + row.amount);
    return PopScope(
      canPop: !_busy && !_sent,
      child: AppDialog(
        title: _attempt.general
            ? 'Confirmar toda la dispersión'
            : 'Confirmar dispersión individual',
        description: 'Confirmación administrativa de la distribución del pago.',
        actions: [
          TextButton(
              onPressed: _busy ? null : () => Navigator.pop(context, _sent),
              child: Text(_sent ? 'Cerrar' : 'Cancelar')),
          if (_unclear)
            FilledButton(
                onPressed: _busy ? null : _recheck,
                child: const Text('Consultar resultado')),
          if (_unclear && _canResend)
            FilledButton(
                onPressed: _busy ? null : _submit,
                child: const Text('Reenviar mismo intento')),
          if (!_unclear)
            FilledButton(
              onPressed: _busy ||
                      _sent ||
                      eligible.isEmpty ||
                      eligible.length != _attempt.lines.length
                  ? null
                  : _submit,
              child: const Text('Confirmar'),
            ),
        ],
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(
              '${eligible.length} elegibles · ${MoneyFormatter.format(total)}'),
          if (_attempt.lines.isEmpty)
            const Text('No hay conceptos pendientes.'),
          for (final row in _attempt.lines)
            ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text('${row.concept} · ${row.receiver}'),
                subtitle: Text(
                    '${row.percentage}% · ${MoneyFormatter.format(row.amount)}\n${row.block ?? 'Pendiente de confirmación'}')),
          if (_busy) const LinearProgressIndicator(),
          if (_message != null) Text(_message!),
        ]),
      ),
    );
  }
}

final commissionFilePlatformProvider = Provider((ref) => createFilePlatform());

class CommissionProofDialog extends ConsumerStatefulWidget {
  const CommissionProofDialog({required this.id, required this.pdf, super.key});

  final String id;
  final bool pdf;

  @override
  ConsumerState<CommissionProofDialog> createState() =>
      _CommissionProofDialogState();
}

class _CommissionProofDialogState extends ConsumerState<CommissionProofDialog> {
  late var _proof = ref.read(finanzasApiProvider).proof(widget.id);

  @override
  Widget build(BuildContext context) => AppDialog(
        title: 'Comprobante de transferencia',
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cerrar')),
        ],
        child: FutureBuilder<Uint8List>(
          future: _proof,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const LinearProgressIndicator();
            }
            if (snapshot.hasError) {
              return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(distributionError(snapshot.error!)),
                    TextButton(
                        onPressed: () => setState(() {
                              _proof = ref
                                  .read(finanzasApiProvider)
                                  .proof(widget.id);
                            }),
                        child: const Text('Reintentar')),
                  ]);
            }
            final bytes = snapshot.requireData;
            return SizedBox(
              height: MediaQuery.sizeOf(context).height * .52,
              child: widget.pdf
                  ? PdfViewer.data(bytes,
                      sourceName: 'comprobante-${widget.id}.pdf')
                  : InteractiveViewer(
                      child: Image.memory(bytes,
                          errorBuilder: (_, __, ___) =>
                              const Text('Vista previa no disponible.'))),
            );
          },
        ),
      );
}
