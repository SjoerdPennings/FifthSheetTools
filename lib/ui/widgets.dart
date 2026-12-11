import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../data/compendium.dart';

/// Renders the light markdown used in data files: paragraphs, **bold**,
/// "- " bullets and "|" tables.
class MarkdownText extends StatelessWidget {
  final String text;
  const MarkdownText(this.text, {super.key});

  static List<InlineSpan> spans(String s, TextStyle? base) {
    final out = <InlineSpan>[];
    final parts = s.split('**');
    for (var i = 0; i < parts.length; i++) {
      if (parts[i].isEmpty) continue;
      out.add(
        TextSpan(
          text: parts[i],
          style: i.isOdd
              ? base?.copyWith(fontWeight: FontWeight.bold) ?? const TextStyle(fontWeight: FontWeight.bold)
              : base,
        ),
      );
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodyMedium;
    final blocks = text.trim().split(RegExp(r'\n\s*\n'));
    final children = <Widget>[];
    for (final block in blocks) {
      final lines = block.split('\n').where((l) => l.trim().isNotEmpty).toList();
      if (lines.isEmpty) continue;
      if (lines.every((l) => l.trim().startsWith('|'))) {
        children.add(_table(context, lines));
      } else {
        for (final l in lines) {
          final bullet = l.trimLeft().startsWith('- ');
          final content = bullet ? l.trimLeft().substring(2) : l;
          final rich = Text.rich(TextSpan(children: spans(content, style)));
          children.add(
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: bullet
                  ? Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Padding(padding: EdgeInsets.only(left: 4, right: 8), child: Text('•')),
                        Expanded(child: rich),
                      ],
                    )
                  : rich,
            ),
          );
        }
      }
      children.add(const SizedBox(height: 6));
    }
    return SelectionArea(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: children),
    );
  }

  Widget _table(BuildContext context, List<String> lines) {
    List<String> cells(String l) {
      var t = l.trim();
      if (t.startsWith('|')) t = t.substring(1);
      if (t.endsWith('|')) t = t.substring(0, t.length - 1);
      return t.split('|').map((c) => c.trim()).toList();
    }

    final rows = lines.where((l) => !RegExp(r'^\|?\s*:?-{2,}').hasMatch(l.trim())).map(cells).toList();
    final width = rows.fold(0, (m, r) => r.length > m ? r.length : m);
    final border = Theme.of(context).dividerColor;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Table(
        defaultColumnWidth: const IntrinsicColumnWidth(),
        border: TableBorder.all(color: border),
        children: [
          for (var i = 0; i < rows.length; i++)
            TableRow(
              children: [
                for (var c = 0; c < width; c++)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    child: Text(
                      c < rows[i].length ? rows[i][c].replaceAll('**', '') : '',
                      style: i == 0 ? const TextStyle(fontWeight: FontWeight.bold) : null,
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

/// A card with a title, used to group parts of the sheet.
class Section extends StatelessWidget {
  final String title;
  final Widget child;
  final List<Widget> actions;
  const Section({super.key, required this.title, required this.child, this.actions = const []});

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.all(6),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 8, 14, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    title.toUpperCase(),
                    style: Theme.of(context).textTheme.labelLarge
                        ?.copyWith(color: Theme.of(context).colorScheme.primary, letterSpacing: 1.1),
                  ),
                ),
                ...actions,
              ],
            ),
            const SizedBox(height: 8),
            child,
          ],
        ),
      ),
    );
  }
}

/// A − value + control. Tapping the value lets you type a number.
class NumberStepper extends StatelessWidget {
  final int value;
  final ValueChanged<int> onChanged;
  final int min, max;
  final String Function(int)? format;
  const NumberStepper({
    super.key,
    required this.value,
    required this.onChanged,
    this.min = -99,
    this.max = 999,
    this.format,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          visualDensity: VisualDensity.compact,
          icon: const Icon(Icons.remove),
          onPressed: value > min ? () => onChanged(value - 1) : null,
        ),
        InkWell(
          onTap: () async {
            final v = await askNumber(context, value);
            if (v != null) onChanged(v.clamp(min, max));
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
            child: Text(format?.call(value) ?? '$value', style: Theme.of(context).textTheme.titleMedium),
          ),
        ),
        IconButton(
          visualDensity: VisualDensity.compact,
          icon: const Icon(Icons.add),
          onPressed: value < max ? () => onChanged(value + 1) : null,
        ),
      ],
    );
  }
}

Future<int?> askNumber(BuildContext context, int? initial, {String title = 'Enter a number'}) {
  final ctrl = TextEditingController(text: initial?.toString() ?? '');
  return showDialog<int>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: TextField(
        controller: ctrl,
        autofocus: true,
        keyboardType: const TextInputType.numberWithOptions(signed: true),
        inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'-?\d*'))],
        onSubmitted: (v) => Navigator.pop(ctx, int.tryParse(v)),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(ctx, int.tryParse(ctrl.text)), child: const Text('OK')),
      ],
    ),
  );
}

Future<bool> confirm(BuildContext context, String title, String message, {String action = 'Delete'}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(action)),
      ],
    ),
  );
  return ok == true;
}

/// A text field that keeps its own controller and reports every change.
class SyncedTextField extends StatefulWidget {
  final String value;
  final ValueChanged<String> onChanged;
  final String label;
  final int? maxLines;
  final int minLines;
  const SyncedTextField({
    super.key,
    required this.value,
    required this.onChanged,
    required this.label,
    this.maxLines = 1,
    this.minLines = 1,
  });

  @override
  State<SyncedTextField> createState() => _SyncedTextFieldState();
}

class _SyncedTextFieldState extends State<SyncedTextField> {
  late final TextEditingController _c = TextEditingController(text: widget.value);

  @override
  void didUpdateWidget(SyncedTextField old) {
    super.didUpdateWidget(old);
    if (widget.value != _c.text) _c.text = widget.value;
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TextField(
    controller: _c,
    maxLines: widget.maxLines,
    minLines: widget.minLines,
    decoration: InputDecoration(labelText: widget.label, border: const OutlineInputBorder(), alignLabelWithHint: true),
    onChanged: widget.onChanged,
  );
}

void showDetails(BuildContext context, String title, String subtitle, String body) {
  showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: SizedBox(
        width: 560,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (subtitle.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text(subtitle, style: Theme.of(ctx).textTheme.bodySmall),
                ),
              MarkdownText(body.isEmpty ? 'No description available.' : body),
            ],
          ),
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close'))],
    ),
  );
}

/// Searchable list of compendium entries. Returns the chosen entry.
Future<T?> pickEntry<T extends Entry>(
  BuildContext context, {
  required String title,
  required List<T> entries,
  String Function(T)? subtitle,
  String Function(T)? details,
  List<(String, bool Function(T))> filters = const [],
  Compendium? data,
}) {
  // 2024 rules come first: entries replaced by a newer printing are hidden
  // unless the user turns this filter off.
  if (data != null) {
    filters = [('Hide versions replaced by 2024 rules', (e) => !data.isSuperseded(e)), ...filters];
  }
  return showDialog<T>(
    context: context,
    builder: (ctx) =>
        _EntryPicker<T>(title: title, entries: entries, subtitle: subtitle, details: details, filters: filters),
  );
}

class _EntryPicker<T extends Entry> extends StatefulWidget {
  final String title;
  final List<T> entries;
  final String Function(T)? subtitle;
  final String Function(T)? details;
  final List<(String, bool Function(T))> filters;
  const _EntryPicker({
    super.key,
    required this.title,
    required this.entries,
    this.subtitle,
    this.details,
    this.filters = const [],
  });

  @override
  State<_EntryPicker<T>> createState() => _EntryPickerState<T>();
}

class _EntryPickerState<T extends Entry> extends State<_EntryPicker<T>> {
  String _query = '';
  late final Set<int> _activeFilters = {for (var i = 0; i < widget.filters.length; i++) i};
  T? _preview;

  List<T> get _visible {
    final q = _query.toLowerCase();
    return widget.entries.where((e) {
      if (q.isNotEmpty && !e.name.toLowerCase().contains(q)) return false;
      for (final i in _activeFilters) {
        if (!widget.filters[i].$2(e)) return false;
      }
      return true;
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width > 900 && widget.details != null;
    final list = _visible;
    final listView = ListView.builder(
      itemCount: list.length,
      itemBuilder: (_, i) {
        final e = list[i];
        final sub = widget.subtitle?.call(e) ?? '';
        return ListTile(
          dense: true,
          selected: identical(e, _preview),
          title: Text(e.name),
          subtitle: Text([sub, e.source].where((s) => s.isNotEmpty).join(' · ')),
          trailing: widget.details != null && !wide
              ? IconButton(
                  icon: const Icon(Icons.info_outline),
                  tooltip: 'Details',
                  onPressed: () => showDetails(context, e.name, '$sub · ${e.source}', widget.details!(e)),
                )
              : null,
          onTap: () {
            if (wide && !identical(_preview, e)) {
              setState(() => _preview = e);
            } else {
              Navigator.pop(context, e);
            }
          },
          onLongPress: () => Navigator.pop(context, e),
        );
      },
    );
    return Dialog(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: wide ? 1100 : 560, maxHeight: 760),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(widget.title, style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 12),
              TextField(
                autofocus: true,
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search),
                  hintText: 'Search',
                  border: OutlineInputBorder(),
                ),
                onChanged: (v) => setState(() => _query = v),
              ),
              if (widget.filters.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Wrap(
                    spacing: 8,
                    children: [
                      for (var i = 0; i < widget.filters.length; i++)
                        FilterChip(
                          label: Text(widget.filters[i].$1),
                          selected: _activeFilters.contains(i),
                          onSelected: (on) => setState(() => on ? _activeFilters.add(i) : _activeFilters.remove(i)),
                        ),
                    ],
                  ),
                ),
              const SizedBox(height: 8),
              Expanded(
                child: list.isEmpty
                    ? const Center(child: Text('Nothing matches.'))
                    : wide
                    ? Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          SizedBox(width: 380, child: listView),
                          const VerticalDivider(),
                          Expanded(
                            child: _preview == null
                                ? const Center(child: Text('Click an entry to read it, click again to choose it.'))
                                : ListView(
                                    padding: const EdgeInsets.all(8),
                                    children: [
                                      Text(_preview!.name, style: Theme.of(context).textTheme.titleLarge),
                                      Text(
                                        [
                                          widget.subtitle?.call(_preview as T) ?? '',
                                          _preview!.source,
                                        ].where((s) => s.isNotEmpty).join(' · '),
                                        style: Theme.of(context).textTheme.bodySmall,
                                      ),
                                      const SizedBox(height: 12),
                                      MarkdownText(widget.details!(_preview as T)),
                                      const SizedBox(height: 12),
                                      Align(
                                        alignment: Alignment.centerRight,
                                        child: FilledButton(
                                          onPressed: () => Navigator.pop(context, _preview),
                                          child: Text('Choose ${_preview!.name}'),
                                        ),
                                      ),
                                    ],
                                  ),
                          ),
                        ],
                      )
                    : listView,
              ),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
