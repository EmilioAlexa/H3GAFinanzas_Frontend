import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pdfrx/pdfrx.dart';
import '../../../../app/theme/app_theme.dart';
import '../../../../core/network/api_error_model.dart';
import '../../../../core/platform/file_platform_factory.dart';
import '../../../../core/platform/selected_file.dart';
import '../../../../core/utils/financial_date_format.dart';
import '../../../../core/widgets/record_retirement_dialog.dart';
import '../../models/contract_document_model.dart';
import '../../repositories/contratos_repository.dart';
import '../presentation/contract_detail_format.dart';

final contractDocumentsProvider = FutureProvider.autoDispose
    .family<List<ContractDocument>, String>(
        (ref, id) => ref.watch(contratosRepositoryProvider).documents(id));

final contractDocumentPickerProvider =
    Provider<Future<SelectedFile?> Function()>(
        (ref) => () => createFilePlatform().chooseFile(allowPng: true));

class ContractDocumentsPanel extends ConsumerStatefulWidget {
  const ContractDocumentsPanel(
      {required this.contractId, required this.ready, super.key});
  final String contractId;
  final bool ready;
  @override
  ConsumerState<ContractDocumentsPanel> createState() => _State();
}

class _State extends ConsumerState<ContractDocumentsPanel> {
  bool _busy = false;
  String? _error;
  String? _notice;
  Future<void> _retry() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(contratosRepositoryProvider)
          .retryDocuments(widget.contractId);
      if (mounted) ref.invalidate(contractDocumentsProvider(widget.contractId));
    } catch (error) {
      if (mounted) {
        ref.invalidate(contractDocumentsProvider(widget.contractId));
        setState(() => _error = ApiErrorModel.fromObject(error).message);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _add({ContractDocument? replacing, String? reason}) async {
    final file = await ref.read(contractDocumentPickerProvider)();
    if (file == null || !mounted || _busy) return;
    try {
      contractFileMime(file);
    } catch (error) {
      setState(() => _error = error.toString());
      return;
    }
    final repository = ref.read(contratosRepositoryProvider);
    repository.retainPendingDocuments(widget.contractId, [
      ...repository.pendingDocuments(widget.contractId),
      PendingContractDocument(file, replacedId: replacing?.id, reason: reason)
    ]);
    await _retry();
  }

  Future<void> _changeDocument(ContractDocument doc,
      {required bool replace}) async {
    if (_busy) return;
    final reason = doc.canRetryDeletion
        ? (doc.retirement?['motivo'] as String?)
        : await confirmFileDeletion(context,
            title: replace
                ? '¿Sustituir y eliminar el original?'
                : '¿Eliminar documento?',
            fileName: doc.name,
            consequence:
                replace ? 'Primero se guardará el documento sustituto.' : null);
    if (!mounted || reason == null || _busy) return;
    if (replace) {
      await _add(replacing: doc, reason: reason);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _notice = null;
    });
    try {
      await ref
          .read(contratosRepositoryProvider)
          .deleteDocument(widget.contractId, doc.id, reason);
      if (mounted) {
        setState(() => _notice = 'Documento eliminado definitivamente.');
      }
    } catch (error) {
      if (mounted) {
        setState(() => _error = ApiErrorModel.fromObject(error).message);
      }
    } finally {
      if (mounted) {
        ref.invalidate(contractDocumentsProvider(widget.contractId));
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _open(ContractDocument doc, bool download) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final bytes = await ref
          .read(contratosRepositoryProvider)
          .documentBytes(widget.contractId, doc.id);
      if (!mounted) return;
      if (download) {
        await createFilePlatform().downloadFile(doc.name, bytes);
      } else {
        await showDialog<void>(
            context: context,
            builder: (_) => Dialog(
                child: SizedBox(
                    width: 760,
                    height: 620,
                    child: doc.mime == 'application/pdf'
                        ? PdfViewer.data(bytes, sourceName: doc.name)
                        : InteractiveViewer(
                            child: Image.memory(bytes, fit: BoxFit.contain)))));
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'No se pudo consultar el documento privado.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final heading = LayoutBuilder(builder: (context, constraints) {
      final title = Text('Documentos y actividad',
          style: Theme.of(context).textTheme.titleLarge);
      if (!widget.ready) return title;
      final attach = OutlinedButton.icon(
        onPressed: _busy ? null : _add,
        icon: const Icon(Icons.attach_file),
        label: Text(_busy ? 'Procesando…' : 'Adjuntar documento'),
      );
      if (constraints.maxWidth >= 500) {
        return Row(children: [
          Expanded(child: title),
          const SizedBox(width: AppTheme.space3),
          attach,
        ]);
      }
      return Wrap(
        spacing: AppTheme.space3,
        runSpacing: AppTheme.space2,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [title, attach],
      );
    });
    if (!widget.ready) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        heading,
        const Divider(height: AppTheme.space6),
        const ListTile(
          leading: Icon(Icons.description_outlined),
          title: Text('Documentos contractuales'),
          subtitle: Text('La carga de documentos aún no está habilitada.'),
        ),
      ]);
    }
    final pending = ref
        .watch(contratosRepositoryProvider)
        .pendingDocuments(widget.contractId);
    return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          heading,
          const Divider(height: AppTheme.space6),
          ref.watch(contractDocumentsProvider(widget.contractId)).when(
              skipLoadingOnRefresh: false,
              loading: () => const LinearProgressIndicator(),
              error: (e, s) => TextButton(
                  onPressed: () => ref
                      .invalidate(contractDocumentsProvider(widget.contractId)),
                  child: const Text(
                      'No se pudieron consultar los documentos. Reintentar')),
              data: (docs) => Column(mainAxisSize: MainAxisSize.min, children: [
                    if (docs.isEmpty)
                      const ListTile(title: Text('Sin documentos registrados')),
                    for (final doc in [
                      ...docs.where((doc) => doc.active),
                      ...docs.where((doc) => !doc.active)
                    ])
                      ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(doc.name),
                          subtitle: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                    '${doc.mime} | ${(doc.size / 1024).toStringAsFixed(1)} KiB | ${contractDate(doc.date, instant: true)}'),
                                if (doc.retirement case final retirement?)
                                  Text('${switch (doc.deletion) {
                                    'eliminada' => 'Eliminado definitivamente',
                                    'pendiente' => 'Borrado pendiente',
                                    _ => 'Histórico'
                                  }} · ${FinancialDateFormat.instant(retirement['fecha'])} · ${retirement['actor_nombre'] ?? 'Usuario histórico'} · ${retirement['motivo']}'),
                                if (doc.protectionReason case final reason?)
                                  Text(reason),
                                Wrap(children: [
                                  if (doc.deletion == null) ...[
                                    TextButton(
                                        onPressed: _busy
                                            ? null
                                            : () => _open(doc, false),
                                        child: const Text('Ver documento')),
                                    TextButton(
                                        onPressed: _busy
                                            ? null
                                            : () => _open(doc, true),
                                        child: const Text('Descargar')),
                                  ],
                                  if (doc.canRetryDeletion)
                                    TextButton(
                                      onPressed: _busy
                                          ? null
                                          : () => _changeDocument(doc,
                                              replace: false),
                                      child: const Text('Reintentar borrado'),
                                    ),
                                  if (doc.canRetire) ...[
                                    TextButton(
                                        onPressed: _busy
                                            ? null
                                            : () => _changeDocument(doc,
                                                replace: false),
                                        child:
                                            const Text('Eliminar documento')),
                                    TextButton(
                                        onPressed: _busy
                                            ? null
                                            : () => _changeDocument(doc,
                                                replace: true),
                                        child:
                                            const Text('Sustituir documento')),
                                  ],
                                ]),
                              ])),
                  ])),
          if (_error != null) Text(_error!),
          if (_notice != null) Text(_notice!),
          if (pending.isNotEmpty) ...[
            for (final file in pending) Text('Pendiente: ${file.file.name}'),
            TextButton(
                onPressed: _busy ? null : _retry,
                child: const Text('Reintentar documentos pendientes'))
          ],
        ]);
  }
}
