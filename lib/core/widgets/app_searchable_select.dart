import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/theme/app_theme.dart';

typedef AppSelectOption = ({String id, String label});

class AppSearchableSelect extends StatefulWidget {
  const AppSearchableSelect({
    required this.decoration,
    required this.options,
    required this.value,
    required this.onChanged,
    this.validator,
    this.loading = false,
    this.errorMessage,
    this.onRetry,
    super.key,
  });

  final InputDecoration decoration;
  final List<AppSelectOption> options;
  final String? value;
  final ValueChanged<String?>? onChanged;
  final FormFieldValidator<String>? validator;
  final bool loading;
  final String? errorMessage;
  final VoidCallback? onRetry;

  @override
  State<AppSearchableSelect> createState() => _AppSearchableSelectState();
}

class _AppSearchableSelectState extends State<AppSearchableSelect> {
  final _menu = MenuController();
  final _anchorFocus = FocusNode();
  final _anchorLink = LayerLink();

  @override
  void didUpdateWidget(covariant AppSearchableSelect oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_menu.isOpen && widget.onChanged == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.onChanged == null) _menu.close();
      });
    }
  }

  @override
  void dispose() {
    _anchorFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final selected =
        widget.options.where((option) => option.id == widget.value).firstOrNull;
    final enabled = widget.onChanged != null;
    return FormField<String>(
      initialValue: selected?.id,
      validator: (_) => widget.validator?.call(selected?.id),
      builder: (field) {
        void choose(String? id) {
          final onChanged = widget.onChanged;
          if (onChanged == null) return;
          if (id != null &&
              (widget.loading ||
                  widget.errorMessage != null ||
                  !widget.options.any((option) => option.id == id))) {
            return;
          }
          _menu.close();
          _anchorFocus.requestFocus();
          field.didChange(id);
          onChanged(id);
        }

        final theme = Theme.of(context);
        return LayoutBuilder(builder: (context, constraints) {
          return MenuAnchor(
            controller: _menu,
            layerLink: _anchorLink,
            childFocusNode: _anchorFocus,
            consumeOutsideTap: true,
            crossAxisUnconstrained: false,
            style: MenuStyle(
              backgroundColor: const WidgetStatePropertyAll(AppTheme.surface),
              padding: const WidgetStatePropertyAll(EdgeInsets.zero),
              shape: WidgetStatePropertyAll(RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppTheme.radiusField),
                side: const BorderSide(color: AppTheme.line),
              )),
            ),
            menuChildren: [
              SizedBox(
                width: constraints.hasBoundedWidth
                    ? math.max(constraints.maxWidth, 265)
                    : 265,
                child: _SearchMenu(
                  options: widget.options,
                  selectedId: selected?.id,
                  loading: widget.loading,
                  errorMessage: widget.errorMessage,
                  onRetry: widget.onRetry,
                  onChanged: choose,
                  onClose: () {
                    _menu.close();
                    _anchorFocus.requestFocus();
                  },
                ),
              ),
            ],
            builder: (context, controller, _) {
              void toggle() =>
                  controller.isOpen ? controller.close() : controller.open();
              return Semantics(
                button: true,
                enabled: enabled,
                expanded: controller.isOpen,
                label: widget.decoration.labelText,
                value: selected?.label,
                hint: field.errorText,
                onTap: enabled ? toggle : null,
                excludeSemantics: true,
                child: InkWell(
                  focusNode: _anchorFocus,
                  borderRadius: BorderRadius.circular(AppTheme.radiusField),
                  onTap: enabled ? toggle : null,
                  child: ListenableBuilder(
                    listenable: _anchorFocus,
                    builder: (context, _) => InputDecorator(
                      isEmpty: selected == null,
                      isFocused: controller.isOpen || _anchorFocus.hasFocus,
                      decoration: widget.decoration.copyWith(
                        enabled: enabled,
                        errorText: field.errorText,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              selected?.label ?? '',
                              style: theme.textTheme.titleMedium,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          Icon(
                            Icons.arrow_drop_down,
                            color:
                                enabled ? AppTheme.muted : theme.disabledColor,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
          );
        });
      },
    );
  }
}

class _SearchMenu extends StatefulWidget {
  const _SearchMenu({
    required this.options,
    required this.selectedId,
    required this.loading,
    required this.errorMessage,
    required this.onRetry,
    required this.onChanged,
    required this.onClose,
  });

  final List<AppSelectOption> options;
  final String? selectedId;
  final bool loading;
  final String? errorMessage;
  final VoidCallback? onRetry;
  final ValueChanged<String?> onChanged;
  final VoidCallback onClose;

  @override
  State<_SearchMenu> createState() => _SearchMenuState();
}

class _SearchMenuState extends State<_SearchMenu> {
  static const _rowHeight = 48.0;
  final _query = TextEditingController();
  final _resultsScroll = ScrollController();
  String? _highlightedId;

  @override
  void dispose() {
    _query.dispose();
    _resultsScroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final query = _normalize(_query.text);
    final matches = query.isEmpty
        ? widget.options
        : widget.options
            .where((option) => _normalize(option.label).contains(query))
            .toList();
    final available = !widget.loading && widget.errorMessage == null;
    return Focus(
      canRequestFocus: false,
      onKeyEvent: (_, event) {
        if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
          return KeyEventResult.ignored;
        }
        final key = event.logicalKey;
        if (key == LogicalKeyboardKey.escape) {
          widget.onClose();
        } else if (key == LogicalKeyboardKey.enter ||
            key == LogicalKeyboardKey.numpadEnter) {
          if (event is KeyDownEvent && available) _selectHighlighted(matches);
        } else if (available &&
            (key == LogicalKeyboardKey.arrowDown ||
                key == LogicalKeyboardKey.arrowUp)) {
          _move(matches, key == LogicalKeyboardKey.arrowDown ? 1 : -1);
        } else {
          return KeyEventResult.ignored;
        }
        return KeyEventResult.handled;
      },
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.all(AppTheme.space2),
            child: TextField(
              controller: _query,
              autofocus: true,
              textInputAction: TextInputAction.search,
              onEditingComplete: () {},
              onSubmitted: (_) {
                if (available) _selectHighlighted(matches);
              },
              onChanged: (_) => _updateQuery(),
              decoration: InputDecoration(
                labelText: 'Buscar',
                isDense: true,
                prefixIcon: const Icon(Icons.search, size: 18),
                suffixIcon: _query.text.isNotEmpty
                    ? IconButton(
                        tooltip: 'Limpiar búsqueda',
                        icon: const Icon(Icons.close, size: 18),
                        onPressed: () {
                          _query.clear();
                          _updateQuery();
                        },
                      )
                    : null,
              ),
            ),
          ),
          if (widget.loading)
            const Padding(
              padding: EdgeInsets.all(AppTheme.space3),
              child: Row(children: [
                SizedBox.square(
                  dimension: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                SizedBox(width: AppTheme.space2),
                Expanded(child: Text('Cargando opciones…')),
              ]),
            )
          else if (widget.errorMessage case final error?)
            Padding(
              padding: const EdgeInsets.all(AppTheme.space2),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(error),
                  if (widget.onRetry != null)
                    TextButton(
                        onPressed: widget.onRetry,
                        child: const Text('Reintentar')),
                ],
              ),
            )
          else if (matches.isEmpty)
            Padding(
              padding: const EdgeInsets.all(AppTheme.space3),
              child: Text(query.isEmpty
                  ? 'No hay opciones disponibles'
                  : 'No se encontraron resultados'),
            )
          else
            SizedBox(
              height: math.min(matches.length, 5) * _rowHeight,
              child: ListView.builder(
                controller: _resultsScroll,
                primary: false,
                itemCount: matches.length,
                itemExtent: _rowHeight,
                itemBuilder: (_, index) {
                  final option = matches[index];
                  final selected = option.id == widget.selectedId;
                  return Semantics(
                    selected: selected,
                    child: Material(
                      color: option.id == _highlightedId
                          ? Theme.of(context).focusColor
                          : Colors.transparent,
                      child: InkWell(
                        onTap: () => widget.onChanged(option.id),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: AppTheme.space3),
                          child: Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: Text(
                              option.label,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: selected
                                  ? const TextStyle(fontWeight: FontWeight.w600)
                                  : null,
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          if (widget.selectedId != null)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(
                onPressed: () => widget.onChanged(null),
                child: const Text('Limpiar selección'),
              ),
            ),
        ],
      ),
    );
  }

  void _updateQuery() {
    setState(() => _highlightedId = null);
    if (_resultsScroll.hasClients) _resultsScroll.jumpTo(0);
  }

  void _selectHighlighted(List<AppSelectOption> matches) {
    if (matches.any((option) => option.id == _highlightedId)) {
      widget.onChanged(_highlightedId);
    }
  }

  void _move(List<AppSelectOption> matches, int direction) {
    if (matches.isEmpty) return;
    final current = matches.indexWhere((option) => option.id == _highlightedId);
    final next = current < 0
        ? (direction > 0 ? 0 : matches.length - 1)
        : (current + direction).clamp(0, matches.length - 1);
    setState(() => _highlightedId = matches[next].id);
    if (!_resultsScroll.hasClients) return;
    final position = _resultsScroll.position;
    final start = next * _rowHeight;
    final end = start + _rowHeight - position.viewportDimension;
    if (start < position.pixels) {
      position.jumpTo(start);
    } else if (end > position.pixels) {
      position.jumpTo(end);
    }
  }
}

String _normalize(String value) => value
    .toLowerCase()
    .replaceAll(RegExp('[áàäâãå]'), 'a')
    .replaceAll(RegExp('[éèëê]'), 'e')
    .replaceAll(RegExp('[íìïî]'), 'i')
    .replaceAll(RegExp('[óòöôõ]'), 'o')
    .replaceAll(RegExp('[úùüû]'), 'u')
    .replaceAll('ñ', 'n')
    .replaceAll('ç', 'c')
    .replaceAll(RegExp(r'[\u0300-\u036f]'), '')
    .trim()
    .replaceAll(RegExp(r'\s+'), ' ');
