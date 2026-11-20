import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import 'api_client.dart';
import 'cron_picker.dart';

String fmtBytes(int b) {
  if (b.abs() < 1024) return '$b B';
  const units = ['KiB', 'MiB', 'GiB', 'TiB', 'PiB'];
  var value = b.abs().toDouble();
  var unit = -1;
  while (value >= 1024 && unit < units.length - 1) {
    value /= 1024;
    unit++;
  }
  final formatted = value >= 100
      ? value.toStringAsFixed(0)
      : value >= 10
      ? value.toStringAsFixed(1)
      : value.toStringAsFixed(2);
  return '${b < 0 ? '-' : ''}$formatted ${units[unit]}';
}

String fmtDate(DateTime? d) =>
    d == null ? '—' : DateFormat.yMMMd().add_jm().format(d);
String fmtShort(DateTime? d) {
  if (d == null) return '—';
  final n = DateTime.now();
  if (d.year == n.year && d.month == n.month && d.day == n.day) {
    return DateFormat.jm().format(d);
  }
  return DateFormat.yMMMd().format(d);
}

String fmtDuration(Duration d) {
  final days = d.inDays;
  final hours = d.inHours % 24;
  final minutes = d.inMinutes % 60;
  if (days > 0) {
    return '${days}d ${hours.toString().padLeft(2, '0')}h ${minutes.toString().padLeft(2, '0')}m';
  }
  if (d.inHours > 0) {
    return '${d.inHours}h ${minutes.toString().padLeft(2, '0')}m';
  }
  return '${minutes}m';
}

String pretty(String camel) {
  final s = camel.replaceAllMapped(
    RegExp(r'([a-z0-9])([A-Z])'),
    (m) => '${m[1]} ${m[2]}',
  );
  final fixed = s.replaceAllMapped(
    RegExp(r'\b(id|url|ssl|tls|api|uri|ip)\b', caseSensitive: false),
    (m) => m[1]!.toUpperCase(),
  );
  return fixed.isEmpty ? fixed : fixed[0].toUpperCase() + fixed.substring(1);
}

/// Remote paths are '/'-rooted.
String joinPath(String a, String b) {
  final left = a.endsWith('/') ? a.substring(0, a.length - 1) : a;
  final right = b.startsWith('/') ? b.substring(1) : b;
  return '$left/$right';
}

String parentPath(String p) {
  final i = p.lastIndexOf('/');
  return i <= 0 ? '/' : p.substring(0, i);
}

String baseName(String p) {
  final i = p.lastIndexOf('/');
  return i < 0 ? p : p.substring(i + 1);
}

/// Compact, auto-dismissing message. Errors get an icon and a short timeout
/// instead of a tall block; long messages are clamped to three lines.
void toast(BuildContext c, String m, {bool error = false}) {
  final cs = Theme.of(c).colorScheme;
  final wide = MediaQuery.sizeOf(c).width > 640;
  final fg = error ? cs.onErrorContainer : cs.onInverseSurface;
  ScaffoldMessenger.of(c)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Row(
          children: [
            if (error) ...[
              Icon(Icons.error_outline, size: 18, color: fg),
              const SizedBox(width: 10),
            ],
            Expanded(
              child: Text(
                m,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: fg),
              ),
            ),
          ],
        ),
        backgroundColor: error ? cs.errorContainer : null,
        behavior: SnackBarBehavior.floating,
        duration: Duration(seconds: error ? 4 : 2),
        dismissDirection: DismissDirection.down,
        margin: wide ? null : const EdgeInsets.fromLTRB(12, 0, 12, 80),
        width: wide ? 420 : null,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      ),
    );
}

void toastError(BuildContext c, Object e) =>
    toast(c, ApiException.from(e).message, error: true);

Future<bool> confirm(
  BuildContext c,
  String title,
  String body, {
  String ok = 'Confirm',
  bool danger = false,
}) async {
  final r = await showDialog<bool>(
    context: c,
    builder: (ctx) {
      final colors = Theme.of(ctx).colorScheme;
      return AlertDialog(
        insetPadding: const EdgeInsets.all(16),
        title: Text(title),
        content: SizedBox(
          width: 420,
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: danger
                  ? colors.errorContainer
                  : colors.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  danger ? Icons.warning_amber_rounded : Icons.help_outline,
                  color: danger ? colors.onErrorContainer : colors.primary,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    body,
                    style: TextStyle(
                      color: danger ? colors.onErrorContainer : null,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: danger
                ? FilledButton.styleFrom(
                    backgroundColor: Theme.of(ctx).colorScheme.error,
                    foregroundColor: Theme.of(ctx).colorScheme.onError,
                  )
                : null,
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(ok),
          ),
        ],
      );
    },
  );
  return r ?? false;
}

Future<void> copyText(
  BuildContext c,
  String text, [
  String msg = 'Copied',
]) async {
  await Clipboard.setData(ClipboardData(text: text));
  if (c.mounted) toast(c, msg);
}

/// Runs [fn], showing errors as a toast. Returns null on failure.
Future<T?> guarded<T>(BuildContext c, Future<T> Function() fn) async {
  try {
    return await fn();
  } catch (e) {
    if (c.mounted) toastError(c, e);
    return null;
  }
}

// ---------------------------------------------------------------- forms
class FieldSpec {
  const FieldSpec(
    this.key,
    this.label, {
    this.initial = '',
    this.kind = 'text',
    this.required = false,
    this.hint,
    this.options = const [],
    this.number = false,
    this.maxBytes,
    this.initialUnit = 'GiB',
    this.initialBytes,
    this.min,
    this.max,
    this.step = 1,
    this.allowUnlimited = false,
    this.unit,
    this.divisor = 1,
    this.allowInherit = false,
  });
  final String key, label, initial, kind; // text | secret | multiline | bool | choice | path | cron | capacity | stepper
  final bool required, number;
  final String? hint;
  final List<String> options;
  final int? maxBytes, initialBytes;
  final String initialUnit;

  /// Stepper bounds, step and display options for [kind] `stepper`.
  final int? min, max;
  final int step;
  final bool allowUnlimited;
  final String? unit;
  final int divisor;
  final bool allowInherit;
}

/// Generic form dialog. Returns the values (bool fields => 'true'/'false').
Future<Map<String, String>?> formDialog(
  BuildContext context,
  String title,
  List<FieldSpec> fields, {
  String ok = 'Save',
  String? intro,
  Future<String?> Function(Map<String, String> values)? pick,
}) {
  final ctrls = {
    for (final f in fields) f.key: TextEditingController(text: f.initial),
  };
  final bools = {
    for (final f in fields.where((f) => f.kind == 'bool'))
      f.key: f.initial == 'true',
  };
  final choices = {
    for (final f in fields.where((f) => f.kind == 'choice'))
      f.key: f.initial.isEmpty ? f.options.first : f.initial,
  };
  final steppers = {
    for (final f in fields.where((f) => f.kind == 'stepper'))
      f.key: int.tryParse(f.initial) ?? (f.allowInherit ? -1 : (f.min ?? 0)),
  };
  final capUnits = {
    for (final f in fields.where((f) => f.kind == 'capacity'))
      f.key: f.initialUnit,
  };
  final capExactBytes = <String, int?>{
    for (final f in fields.where((f) => f.kind == 'capacity'))
      f.key: f.initialBytes,
  };
  final capExactText = <String, String?>{
    for (final f in fields.where(
      (f) => f.kind == 'capacity' && f.initialBytes != null,
    ))
      f.key: f.initial.trim(),
  };
  final capExactUnit = <String, String?>{
    for (final f in fields.where(
      (f) => f.kind == 'capacity' && f.initialBytes != null,
    ))
      f.key: f.initialUnit,
  };
  final formKey = GlobalKey<FormState>();
  return showDialog<Map<String, String>>(
    context: context,
    builder: (ctx) => _DisposeControllers(
      controllers: ctrls.values.toList(),
      child: StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          insetPadding: const EdgeInsets.all(16),
          title: Text(title),
          content: SizedBox(
            width: 460,
            child: Form(
              key: formKey,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight:
                      (MediaQuery.sizeOf(ctx).height -
                              MediaQuery.viewInsetsOf(ctx).bottom -
                              180)
                          .clamp(120.0, 600.0)
                          .toDouble(),
                ),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (intro != null)
                        Container(
                          width: double.infinity,
                          margin: const EdgeInsets.only(bottom: 12),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: Theme.of(ctx)
                                .colorScheme
                                .surfaceContainerHigh,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(
                                Icons.info_outline,
                                size: 18,
                                color: Theme.of(ctx).colorScheme.primary,
                              ),
                              const SizedBox(width: 8),
                              Expanded(child: Text(intro)),
                            ],
                          ),
                        ),
                      for (final f in fields)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: switch (f.kind) {
                            'bool' => SwitchListTile(
                              contentPadding: EdgeInsets.zero,
                              title: Text(f.label),
                              value: bools[f.key]!,
                              onChanged: (v) => set(() => bools[f.key] = v),
                            ),
                            'choice' => DropdownButtonFormField<String>(
                              isExpanded: true,
                              initialValue: choices[f.key],
                              decoration: InputDecoration(labelText: f.label),
                              items: [
                                for (final o in f.options)
                                  DropdownMenuItem(
                                    value: o,
                                    child: Text(
                                      o,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                              ],
                              onChanged: (v) => set(() => choices[f.key] = v!),
                            ),
                            'capacity' => _CapacityField(
                              controller: ctrls[f.key]!,
                              unit: capUnits[f.key]!,
                              exactBytes:
                                  capExactBytes[f.key] != null &&
                                      capExactText[f.key] ==
                                          ctrls[f.key]!.text.trim() &&
                                      capExactUnit[f.key] == capUnits[f.key]
                                  ? capExactBytes[f.key]
                                  : null,
                              maxBytes: f.maxBytes,
                              required: f.required,
                              label: f.label,
                              onUnitChanged: (u, bytes) => set(() {
                                capUnits[f.key] = u;
                                capExactBytes[f.key] = bytes;
                                capExactText[f.key] = bytes == null
                                    ? null
                                    : ctrls[f.key]!.text.trim();
                                capExactUnit[f.key] = bytes == null ? null : u;
                              }),
                              onExactBytesChanged: (bytes) => set(() {
                                capExactBytes[f.key] = bytes;
                                capExactText[f.key] = bytes == null
                                    ? null
                                    : ctrls[f.key]!.text.trim();
                                capExactUnit[f.key] = bytes == null
                                    ? null
                                    : capUnits[f.key];
                              }),
                              onValueChanged: () => set(() {}),
                            ),
                            'cron' => CronField(controller: ctrls[f.key]!),
                            'stepper' => _StepperField(
                              label: f.label,
                              value: steppers[f.key]!,
                              min: f.min ?? 0,
                              max: f.max ?? 1000000,
                              step: f.step <= 0 ? 1 : f.step,
                              allowUnlimited: f.allowUnlimited,
                              allowInherit: f.allowInherit,
                              unit: f.unit,
                              divisor: f.divisor <= 0 ? 1 : f.divisor,
                              hint: f.hint,
                              onChanged: (value) =>
                                  set(() => steppers[f.key] = value),
                            ),
                            'path' => TextFormField(
                              controller: ctrls[f.key],
                              decoration: InputDecoration(
                                labelText: f.label + (f.required ? ' *' : ''),
                                hintText: f.hint,
                                suffixIcon: pick == null
                                    ? null
                                    : IconButton(
                                        tooltip: 'Browse',
                                        icon: const Icon(Icons.folder_open),
                                        onPressed: () async {
                                          final cur = {
                                            for (final x in fields)
                                              x.key: switch (x.kind) {
                                                'bool' => '${bools[x.key]}',
                                                'choice' => choices[x.key]!,
                                                'stepper' =>
                                                  '${steppers[x.key]}',
                                                _ => ctrls[x.key]!.text.trim(),
                                              },
                                          };
                                          final r = await pick(cur);
                                          if (r != null) ctrls[f.key]!.text = r;
                                        },
                                      ),
                              ),
                              validator: f.required
                                  ? (v) => (v == null || v.trim().isEmpty)
                                        ? 'Required'
                                        : null
                                  : null,
                            ),
                            _ => TextFormField(
                              controller: ctrls[f.key],
                              obscureText: f.kind == 'secret',
                              minLines: f.kind == 'multiline' ? 3 : 1,
                              maxLines: f.kind == 'multiline' ? 6 : 1,
                              keyboardType: f.number
                                  ? TextInputType.number
                                  : null,
                              decoration: InputDecoration(
                                labelText: f.label + (f.required ? ' *' : ''),
                                hintText: f.hint,
                              ),
                              validator: f.required
                                  ? (v) => (v == null || v.trim().isEmpty)
                                        ? 'Required'
                                        : null
                                  : null,
                            ),
                          },
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                if (!formKey.currentState!.validate()) return;
                for (final f in fields.where((f) => f.kind == 'capacity')) {
                  final raw = ctrls[f.key]!.text.trim();
                  final n = double.tryParse(raw.replaceAll(',', '.'));
                  final hasExact =
                      capExactBytes[f.key] != null &&
                      capExactText[f.key] == raw &&
                      capExactUnit[f.key] == capUnits[f.key];
                  final bytes = raw.isEmpty
                      ? 0
                      : hasExact
                      ? capExactBytes[f.key]!
                      : (n != null && n.isFinite && n >= 0
                            ? (n *
                                      (_capacityFactors[capUnits[f.key]!] ??
                                          _capacityFactors['GiB']!))
                                  .round()
                            : -1);
                  if ((f.required && raw.isEmpty) ||
                      bytes < 0 ||
                      (f.maxBytes != null && bytes > f.maxBytes!)) {
                    return;
                  }
                }
                Navigator.pop(ctx, {
                  for (final f in fields)
                    f.key: switch (f.kind) {
                      'bool' => '${bools[f.key]}',
                      'choice' => choices[f.key]!,
                      'stepper' => '${steppers[f.key]}',
                      'capacity' =>
                        capExactBytes[f.key] != null &&
                                capExactText[f.key] ==
                                    ctrls[f.key]!.text.trim() &&
                                capExactUnit[f.key] == capUnits[f.key]
                            ? capExactBytes[f.key]!.toString()
                            : _capacityBytesText(
                                ctrls[f.key]!.text,
                                capUnits[f.key]!,
                              ),
                      _ => ctrls[f.key]!.text.trim(),
                    },
                });
              },
              child: Text(ok),
            ),
          ],
        ),
      ),
    ),
  );
}

class _DisposeControllers extends StatefulWidget {
  const _DisposeControllers({required this.controllers, required this.child});

  final List<TextEditingController> controllers;
  final Widget child;

  @override
  State<_DisposeControllers> createState() => _DisposeControllersState();
}

class _DisposeControllersState extends State<_DisposeControllers> {
  @override
  void dispose() {
    for (final controller in widget.controllers) {
      controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

const _capacityFactors = <String, double>{
  'B': 1,
  'MiB': 1024 * 1024,
  'GiB': 1024 * 1024 * 1024,
  'TiB': 1024 * 1024 * 1024 * 1024,
};

String _capacityBytesText(String text, String unit) {
  final n = double.tryParse(text.trim().replaceAll(',', '.'));
  if (n == null || n < 0 || !n.isFinite) return '';
  return (n * (_capacityFactors[unit] ?? _capacityFactors['GiB']!))
      .round()
      .toString();
}

/// A bounded numeric control: the user adjusts preset steps instead of typing
/// a raw number. Zero can be presented as "Unlimited" for limit fields.
class _StepperField extends StatelessWidget {
  const _StepperField({
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.step,
    required this.allowUnlimited,
    required this.allowInherit,
    required this.unit,
    required this.divisor,
    required this.onChanged,
    this.hint,
  });

  final String label;
  final int value, min, max, step, divisor;
  final bool allowUnlimited, allowInherit;
  final String? unit, hint;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final unlimited = allowUnlimited && value <= min && min == 0;
    final inherit = allowInherit && value < 0;
    final shown = value ~/ divisor;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ),
              IconButton(
                tooltip: 'Decrease',
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.remove_circle_outline),
                onPressed: !inherit && value - step >= min
                    ? () => onChanged(value - step)
                    : null,
              ),
              SizedBox(
                width: 74,
                child: Text(
                  inherit
                      ? 'Server default'
                      : unlimited
                      ? 'Unlimited'
                      : unit == null
                      ? '$shown'
                      : '$shown $unit',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleSmall
                      ?.copyWith(color: cs.primary),
                ),
              ),
              IconButton(
                tooltip: 'Increase',
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.add_circle_outline),
                onPressed: !inherit && value + step <= max
                    ? () => onChanged(value + step)
                    : null,
              ),
            ],
          ),
          if (allowInherit)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: const Text('Use Server Default'),
              value: inherit,
              onChanged: (on) => onChanged(on ? -1 : min),
            ),
          if (allowUnlimited)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: const Text('No limit'),
              value: unlimited,
              onChanged: (on) => onChanged(on ? 0 : (step * 4).clamp(min, max)),
            ),
          if (hint != null)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                hint!,
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: cs.onSurfaceVariant),
              ),
            ),
        ],
      ),
    );
  }
}

class _CapacityField extends StatefulWidget {
  const _CapacityField({
    required this.controller,
    required this.unit,
    required this.exactBytes,
    required this.maxBytes,
    required this.required,
    required this.label,
    required this.onUnitChanged,
    required this.onExactBytesChanged,
    required this.onValueChanged,
  });
  final TextEditingController controller;
  final String unit;
  final int? exactBytes, maxBytes;
  final bool required;
  final String label;
  final void Function(String unit, int? exactBytes) onUnitChanged;
  final ValueChanged<int?> onExactBytesChanged;
  final VoidCallback onValueChanged;

  @override
  State<_CapacityField> createState() => _CapacityFieldState();
}

class _CapacityFieldState extends State<_CapacityField> {
  String? get _error {
    final text = widget.controller.text.trim();
    if (text.isEmpty) return widget.required ? 'Required' : null;
    final n = double.tryParse(text.replaceAll(',', '.'));
    if (n == null || !n.isFinite || n < 0) return 'Enter a valid capacity';
    if (widget.maxBytes != null) {
      final bytes =
          widget.exactBytes ??
          (n * (_capacityFactors[widget.unit] ?? _capacityFactors['GiB']!))
              .round();
      if (bytes > widget.maxBytes!) {
        return 'Over maximum (${_formatCapacity(widget.maxBytes!)})';
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final error = _error;
    final over = error?.startsWith('Over maximum') == true;
    final cs = Theme.of(context).colorScheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: TextField(
            controller: widget.controller,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            onChanged: (_) {
              widget.onExactBytesChanged(null);
              widget.onValueChanged();
              setState(() {});
            },
            decoration: InputDecoration(
              labelText: '${widget.label}${widget.required ? ' *' : ''}',
              errorText: error,
              errorMaxLines: 2,
              helperText: null,
              prefixIcon: over
                  ? Icon(Icons.warning_amber_rounded, color: cs.error)
                  : null,
            ),
          ),
        ),
        const SizedBox(width: 8),
        SizedBox(
          width: 88,
          child: DropdownButtonFormField<String>(
            initialValue: widget.unit,
            decoration: const InputDecoration(labelText: 'Unit'),
            items: [
              for (final u in _capacityFactors.keys)
                DropdownMenuItem(value: u, child: Text(u)),
            ],
            onChanged: (u) {
              if (u == null || u == widget.unit) return;
              final text = widget.controller.text.trim();
              final current = double.tryParse(text.replaceAll(',', '.'));
              int? bytes;
              if (current != null && current.isFinite && current >= 0) {
                final oldFactor =
                    _capacityFactors[widget.unit] ?? _capacityFactors['GiB']!;
                final newFactor =
                    _capacityFactors[u] ?? _capacityFactors['GiB']!;
                bytes = widget.exactBytes ?? (current * oldFactor).round();
                widget.controller.text = text.isEmpty
                    ? ''
                    : (bytes / newFactor).toStringAsFixed(2);
              }
              widget.onUnitChanged(u, bytes);
              widget.onValueChanged();
              setState(() {});
            },
          ),
        ),
      ],
    );
  }
}

String _formatCapacity(int bytes) {
  for (final e in const [
    ('TiB', 1099511627776),
    ('GiB', 1073741824),
    ('MiB', 1048576),
  ]) {
    if (bytes.abs() >= e.$2) {
      return '${(bytes / e.$2).toStringAsFixed(bytes % e.$2 == 0 ? 0 : 2)} ${e.$1}';
    }
  }
  return '$bytes B';
}

Future<String?> promptText(
  BuildContext c,
  String title,
  String label, {
  String initial = '',
  String ok = 'OK',
  String? intro,
}) async {
  final r = await formDialog(
    c,
    title,
    [FieldSpec('v', label, initial: initial, required: true)],
    ok: ok,
    intro: intro,
  );
  return r?['v'];
}

List<String> splitList(String s) => s
    .split(RegExp(r'[,\n]'))
    .map((e) => e.trim())
    .where((e) => e.isNotEmpty)
    .toList();

int? parseMegabytes(String s) {
  final v = double.tryParse(s.trim());
  return v == null ? null : (v * 1024 * 1024).round();
}
