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
import '../../../../core/platform/selected_file.dart';
import '../../../../core/utils/money_formatter.dart';
import '../../../../core/widgets/app_dialog.dart';

final distributionPreviewProvider = FutureProvider.autoDispose
    .family<DistributionPreview, (String, String)>((ref, scope) {
  return DistributionPreview.fetch(ref.watch(finanzasApiProvider), scope.$2);
});

// Preserve the exact file, reference and key across dialog reopenings in this app session.
final _confirmationAttemptsProvider =
    Provider((ref) => <(String, String), _ConfirmationAttempt>{});

final _attemptsProvider =
    Provider((ref) => <(String, String), _TransferAttempt>{});

class DistributionPreview {
  DistributionPreview(this.lines, this.maxBytes, this.version,
      {this.needsConfiguration = false});

  final bool needsConfiguration;

  final List<DistributionLine> lines;
  final int? maxBytes;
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
    final limit = data['max_comprobante_bytes'];
    return DistributionPreview(
        rows.map((value) => DistributionLine(apiMap(value))).toList(),
        limit is int && limit > 0 ? limit : null,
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
  String? get transferBlock => _data['bloqueo_transferencia'] as String?;
  bool get offersTransfer =>
      _data.containsKey('bloqueo_transferencia') && transferBlock == null;
  String? get confirmationId => _data['confirmacion_solicitud_id'] as String?;
  String? get version => _data['version_linea'] as String?;
  bool get administrativelyConfirmed =>
      _data['confirmacion_administrativa'] == true;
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

class _TransferAttempt {
  _TransferAttempt(this.reference, this.file, this.version)
      : id = newCommissionRequestId();
  final String reference;
  final SelectedFile file;
  final String id;
  final String? version;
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

class CommissionTransferDialog extends ConsumerStatefulWidget {
  const CommissionTransferDialog({
    required this.scope,
    required this.line,
    required this.maxBytes,
    super.key,
  });

  final (String, String) scope;
  final DistributionLine line;
  final int maxBytes;

  @override
  ConsumerState<CommissionTransferDialog> createState() =>
      _CommissionTransferDialogState();
}

class _CommissionTransferDialogState
    extends ConsumerState<CommissionTransferDialog> {
  final _reference = TextEditingController();
  late final Map<(String, String), _TransferAttempt> _attempts;
  late final (String, String) _key;
  SelectedFile? _file;
  bool _busy = false;
  bool _sent = false;
  bool _done = false;
  String? _message;

  _TransferAttempt? get _pending => _attempts[_key];

  @override
  void initState() {
    super.initState();
    _attempts = ref.read(_attemptsProvider);
    _key = (widget.scope.$1, widget.line.id);
    _reference.text = _pending?.reference ?? '';
    _file = _pending?.file;
    if (_pending != null) _message = 'Hay un registro pendiente de verificar.';
  }

  @override
  void dispose() {
    _reference.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    if (_busy || _pending != null) return;
    setState(() => _busy = true);
    try {
      final file = await ref.read(commissionFilePlatformProvider).chooseFile();
      if (!mounted || file == null) return;
      final name = file.name.toLowerCase();
      if (file.bytes.isEmpty || !RegExp(r'\.(pdf|jpe?g)$').hasMatch(name)) {
        _message = 'Selecciona un PDF o JPG/JPEG que contenga datos.';
      } else if (file.bytes.length > widget.maxBytes) {
        _message = 'El comprobante excede el tamaño permitido.';
      } else {
        _file = file;
        _message = null;
      }
    } catch (_) {
      if (mounted) _message = 'No se pudo abrir el selector de archivos.';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<bool> _check(FinanzasApi api, _TransferAttempt attempt) async {
    try {
      final preview = await DistributionPreview.fetch(api, widget.scope.$2);
      final row = preview.line(widget.line.id);
      final receipt = row?.transfer ?? const <String, dynamic>{};
      if (receipt['solicitud_id'] == attempt.id) {
        _complete();
        return false;
      }
      if (row == null || receipt.isNotEmpty || row.transferBlock != null) {
        _attempts.remove(_key);
        _done = true;
        _message = receipt.isNotEmpty
            ? 'La comisión ya tiene una transferencia registrada.'
            : row?.transferBlock ?? 'La comisión ya no está disponible.';
        return false;
      }
      if (attempt.version != null && row.version != attempt.version) {
        _attempts.remove(_key);
        _done = true;
        _message =
            'La comisión cambió. Cierra y revisa el importe actualizado.';
        return false;
      }
      _message =
          'El registro aún no aparece. Puedes consultar de nuevo o reenviar el mismo intento.';
      return true;
    } catch (_) {
      _message =
          'No se pudo verificar el registro. Consulta nuevamente cuando se restablezca la conexión.';
      return false;
    }
  }

  void _complete() {
    _attempts.remove(_key);
    _done = true;
    _message = 'Transferencia registrada.';
  }

  Future<void> _submit({bool checkOnly = false}) async {
    if (_busy || _done) return;
    final prior = _pending;
    if (prior == null && (_file == null || _reference.text.trim().isEmpty)) {
      return;
    }
    final api = ref.read(finanzasApiProvider);
    setState(() {
      _busy = true;
      _sent = true;
      _message = null;
    });
    final attempt = prior ??
        _TransferAttempt(_reference.text.trim(), _file!, widget.line.version);
    try {
      if (prior != null) {
        final canSend = await _check(api, attempt);
        if (!canSend || checkOnly || !mounted) return;
      }
      _attempts[_key] = attempt;
      final receipt = await api.disperse(
          commissionId: widget.line.id,
          idempotencyKey: attempt.id,
          reference: attempt.reference,
          bytes: attempt.file.bytes,
          fileName: attempt.file.name,
          version: attempt.version);
      if (receipt['comision_id'] != widget.line.id ||
          receipt['idempotency_key'] != attempt.id) {
        throw const FormatException('Respuesta de transferencia incompleta.');
      }
      _complete();
    } catch (error) {
      _message = distributionError(error);
      if (_uncertain(error) ||
          error is DioException && error.response?.statusCode == 409) {
        await _check(api, attempt);
      } else if (prior == null &&
          error is DioException &&
          error.response?.statusCode != 401) {
        _attempts.remove(_key);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final pending = _pending != null;
    final reference = _reference.text.trim();
    return PopScope(
      canPop: !_busy && !_sent,
      child: AppDialog(
        title: 'Registrar transferencia',
        description:
            'Registra una transferencia efectuada fuera de H3GA Finanzas.',
        actions: [
          TextButton(
              onPressed: _busy ? null : () => Navigator.pop(context, _sent),
              child: Text(_sent || pending ? 'Cerrar' : 'Cancelar')),
          if (pending)
            OutlinedButton(
                onPressed: _busy ? null : () => _submit(checkOnly: true),
                child: const Text('Consultar resultado')),
          if (!_done)
            FilledButton(
              onPressed: _busy ||
                      _file == null ||
                      reference.isEmpty ||
                      reference.length > 120
                  ? null
                  : () => _submit(),
              child: Text(pending
                  ? 'Reenviar mismo intento'
                  : 'Registrar transferencia'),
            ),
        ],
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('${widget.line.concept} · ${widget.line.receiver}'),
          Text(MoneyFormatter.format(widget.line.amount)),
          TextField(
              controller: _reference,
              readOnly: _busy || pending || _done,
              maxLength: 120,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                  labelText: 'Referencia de transferencia')),
          Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                  onPressed: _busy || pending || _done ? null : _pick,
                  icon: const Icon(Icons.attach_file),
                  label: const Text('Adjuntar comprobante'))),
          if (_file != null) Text(_file!.name),
          if (_busy) const LinearProgressIndicator(),
          if (_message != null) Text(_message!),
        ]),
      ),
    );
  }
}
