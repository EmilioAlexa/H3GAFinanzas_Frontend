import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../presentation/contractual_calendar.dart';

class ContractPeriodField extends StatefulWidget {
  const ContractPeriodField({
    required this.period,
    required this.start,
    required this.onChanged,
    this.inputKey,
    super.key,
  });

  final String? period;
  final DateTime start;
  final ValueChanged<String>? onChanged;
  final Key? inputKey;

  @override
  State<ContractPeriodField> createState() => _ContractPeriodFieldState();
}

class _ContractPeriodFieldState extends State<ContractPeriodField> {
  static final _digits = RegExp(r'^[1-9]\d{0,4}$');

  late bool _indefinite = widget.period == 'Indefinido';
  late final _months = TextEditingController(
    text: (contractualPeriodMonths(widget.period ?? '') ??
            (_indefinite ? 12 : null))
        ?.toString(),
  );
  bool _changed = false;

  static int? _parse(String value) {
    if (_digits.matchAsPrefix(value)?.end != value.length) return null;
    final months = int.parse(value);
    return months <= maxContractMonths ? months : null;
  }

  void _publish() {
    setState(() => _changed = true);
    widget.onChanged!(_indefinite ? 'Indefinido' : '${_months.text} meses');
  }

  void _step(int delta) {
    final value = (_parse(_months.text) ?? 0) + delta;
    final text = value.toString();
    _months.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    _publish();
  }

  @override
  void dispose() {
    _months.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onChanged != null;
    final finite = enabled && !_indefinite;
    final value = _parse(_months.text);
    final historical = !_changed && widget.period != null && value == null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextFormField(
          key: widget.inputKey,
          controller: _months,
          enabled: finite,
          keyboardType: TextInputType.number,
          inputFormatters: [
            TextInputFormatter.withFunction((oldValue, newValue) {
              return newValue.text.isEmpty || _parse(newValue.text) != null
                  ? newValue
                  : oldValue;
            }),
          ],
          decoration: InputDecoration(
            labelText: 'Duración (meses)',
            hintText: historical ? widget.period : null,
            errorMaxLines: 3,
            suffixIcon: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _arrow(
                  icon: Icons.keyboard_arrow_up,
                  label: 'Aumentar un mes',
                  onPressed: finite && (value ?? 0) < maxContractMonths
                      ? () => _step(1)
                      : null,
                ),
                _arrow(
                  icon: Icons.keyboard_arrow_down,
                  label: 'Disminuir un mes',
                  onPressed:
                      finite && (value ?? 0) > 1 ? () => _step(-1) : null,
                ),
              ],
            ),
          ),
          validator: (text) {
            if (!finite || (!_changed && value == null)) return null;
            if (text == null || text.isEmpty) {
              return 'Indica la duración en meses.';
            }
            return contractualMinimumEnd(widget.start, '$text meses') == null
                ? 'La fecha estimada queda fuera del rango permitido.'
                : null;
          },
          onChanged: (_) => _publish(),
        ),
        Material(
          type: MaterialType.transparency,
          child: CheckboxListTile(
            title: const Text('Indefinido'),
            value: _indefinite,
            dense: true,
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            onChanged: enabled
                ? (checked) {
                    _indefinite = checked ?? false;
                    _publish();
                  }
                : null,
          ),
        ),
      ],
    );
  }

  Widget _arrow({
    required IconData icon,
    required String label,
    required VoidCallback? onPressed,
  }) =>
      IconButton(
        tooltip: label,
        onPressed: onPressed,
        icon: Icon(icon),
        iconSize: 20,
        padding: EdgeInsets.zero,
        constraints: const BoxConstraints.tightFor(width: 44, height: 24),
        visualDensity: VisualDensity.standard,
      );
}
