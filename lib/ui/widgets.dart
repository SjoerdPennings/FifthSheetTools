import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../data/compendium.dart';

/// Renders the light markdown used in data files: paragraphs, **bold**,
/// "- " bullets and "|" tables.
class MarkdownText extends StatelessWidget {
  final String text;

  /// Called with a link target (`fst:…`, `book:…`, `url:…`) when a link is
  /// tapped. Without it, links show as plain text.
  final void Function(String target)? onLink;

  /// Builds `![caption](img:…)` lines (book images and maps). Without it,
  /// those lines are left out.
  final Widget Function(String target, String caption)? imageBuilder;

  /// A heading to mark with [anchorKey] (its first bold line), so a reader
  /// can scroll to it.
  final String? anchor;
  final Key? anchorKey;
  const MarkdownText(this.text, {super.key, this.onLink, this.imageBuilder, this.anchor, this.anchorKey});

  static final _imagePattern = RegExp(r'^!\[([^\]]*)\]\((img:[^)\s]+)\)$');

  static final _linkPattern = RegExp(r'\[([^\]]+)\]\(((?:fst|book|url):[^)\s]*)\)');

  static List<InlineSpan> spans(String s, TextStyle? base, {void Function(String)? onLink, Color? linkColor}) {
    final out = <InlineSpan>[];
    void plain(String text) {
      final parts = text.split('**');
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
    }

    var at = 0;
    for (final m in _linkPattern.allMatches(s)) {
      plain(s.substring(at, m.start));
      final label = m[1]!.replaceAll('**', '');
      if (onLink == null) {
        out.add(TextSpan(text: label, style: base));
      } else {
        final target = m[2]!;
        out.add(
          TextSpan(
            text: label,
            style: (base ?? const TextStyle()).copyWith(
              color: linkColor,
              decoration: TextDecoration.underline,
              decorationColor: linkColor,
            ),
            recognizer: TapGestureRecognizer()..onTap = () => onLink(target),
            mouseCursor: SystemMouseCursors.click,
          ),
        );
      }
      at = m.end;
    }
    plain(s.substring(at));
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodyMedium;
    final link = Theme.of(context).colorScheme.primary;
    final blocks = text.trim().split(RegExp(r'\n\s*\n'));
    final children = <Widget>[];
    final anchorText = anchor == null || anchor!.isEmpty ? null : '**${anchor!.toLowerCase()}';
    var anchored = false;
    for (final block in blocks) {
      final lines = block.split('\n').where((l) => l.trim().isNotEmpty).toList();
      if (lines.isEmpty) continue;
      if (lines.every((l) => l.trim().startsWith('|'))) {
        children.add(_table(context, lines));
      } else {
        for (final l in lines) {
          final trimmed = l.trimLeft();
          final image = _imagePattern.firstMatch(trimmed.trimRight());
          if (image != null) {
            if (imageBuilder != null) {
              children.add(
                Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: imageBuilder!(image[2]!, image[1]!)),
              );
            }
            continue;
          }
          final bullet = trimmed.startsWith('- ') || trimmed.startsWith('* ');
          // "## Heading" lines (from SRD rules text) render as bold lines.
          final heading = RegExp(r'^#{1,6}\s+').firstMatch(trimmed);
          final content = bullet
              ? trimmed.substring(2)
              : heading != null
              ? '**${trimmed.substring(heading.end)}**'
              : l;
          final rich = Text.rich(
            TextSpan(
              children: spans(content, style, onLink: onLink, linkColor: link),
            ),
          );
          final isAnchor = !anchored && anchorText != null && content.trimLeft().toLowerCase().startsWith(anchorText);
          if (isAnchor) anchored = true;
          children.add(
            Padding(
              key: isAnchor ? anchorKey : null,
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
                    child: Text.rich(
                      TextSpan(
                        children: spans(
                          c < rows[i].length ? rows[i][c].replaceAll('**', '') : '',
                          i == 0 ? const TextStyle(fontWeight: FontWeight.bold) : null,
                          onLink: onLink,
                          linkColor: Theme.of(context).colorScheme.primary,
                        ),
                      ),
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

/// The default "2024 rules first" filter for a list of choices.
(String, bool Function(T)) newestFilter<T extends Entry>(Compendium data) =>
    ('Hide versions replaced by 2024 rules', (e) => !data.isSuperseded(e));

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
  if (data != null) filters = [newestFilter<T>(data), ...filters];
  final wide = MediaQuery.sizeOf(context).width > 900 && details != null;
  return showDialog<T>(
    context: context,
    builder: (ctx) => Dialog(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: wide ? 1100 : 560, maxHeight: 760),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(title, style: Theme.of(ctx).textTheme.titleLarge),
              const SizedBox(height: 12),
              Expanded(
                child: EntryBrowser<T>(
                  entries: entries,
                  subtitle: subtitle,
                  details: details,
                  filters: filters,
                  onPick: (e) => Navigator.pop(ctx, e),
                ),
              ),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// Search box, filter chips and a list of entries, with a details pane on
/// wide screens.
///
/// In a dialog ([inline] false) a first click previews an entry and a second
/// click (or the button) chooses it. Inline, as in the creation wizard, a
/// click chooses the entry right away and [selectedId] marks it.
class EntryBrowser<T extends Entry> extends StatefulWidget {
  final List<T> entries;
  final String Function(T)? subtitle;
  final String Function(T)? details;
  final List<(String, bool Function(T))> filters;
  final ValueChanged<T> onPick;
  final bool inline;
  final String? selectedId;
  const EntryBrowser({
    super.key,
    required this.entries,
    required this.onPick,
    this.subtitle,
    this.details,
    this.filters = const [],
    this.inline = false,
    this.selectedId,
  });

  @override
  State<EntryBrowser<T>> createState() => _EntryBrowserState<T>();
}

class _EntryBrowserState<T extends Entry> extends State<EntryBrowser<T>> {
  String _query = '';
  late final Set<int> _activeFilters = {for (var i = 0; i < widget.filters.length; i++) i};
  T? _preview;

  @override
  void initState() {
    super.initState();
    if (widget.selectedId != null) {
      for (final e in widget.entries) {
        if (e.id == widget.selectedId) _preview = e;
      }
    }
  }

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

  String _sub(T e) => [widget.subtitle?.call(e) ?? '', e.source].where((s) => s.isNotEmpty).join(' · ');

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final wide = box.maxWidth > 760 && widget.details != null;
        final list = _visible;
        final listView = ListView.builder(
          itemCount: list.length,
          itemBuilder: (_, i) {
            final e = list[i];
            final selected = widget.inline ? e.id == widget.selectedId : identical(e, _preview);
            return ListTile(
              dense: true,
              selected: selected,
              leading: widget.inline ? Icon(selected ? Icons.radio_button_checked : Icons.radio_button_off) : null,
              title: Text(e.name),
              subtitle: Text(_sub(e)),
              trailing: widget.details != null && !wide
                  ? IconButton(
                      icon: const Icon(Icons.info_outline),
                      tooltip: 'Details',
                      onPressed: () => showDetails(context, e.name, _sub(e), widget.details!(e)),
                    )
                  : null,
              onTap: () {
                if (widget.inline) {
                  setState(() => _preview = e);
                  widget.onPick(e);
                } else if (wide && !identical(_preview, e)) {
                  setState(() => _preview = e);
                } else {
                  widget.onPick(e);
                }
              },
            );
          },
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              autofocus: !widget.inline,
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
                        SizedBox(width: 340, child: listView),
                        const VerticalDivider(),
                        Expanded(
                          child: _preview == null
                              ? Center(
                                  child: Text(
                                    widget.inline
                                        ? 'Click an entry to choose it and read its details.'
                                        : 'Click an entry to read it, click again to choose it.',
                                  ),
                                )
                              : ListView(
                                  padding: const EdgeInsets.all(8),
                                  children: [
                                    Text(_preview!.name, style: Theme.of(context).textTheme.titleLarge),
                                    Text(_sub(_preview as T), style: Theme.of(context).textTheme.bodySmall),
                                    const SizedBox(height: 12),
                                    MarkdownText(widget.details!(_preview as T)),
                                    if (!widget.inline) ...[
                                      const SizedBox(height: 12),
                                      Align(
                                        alignment: Alignment.centerRight,
                                        child: FilledButton(
                                          onPressed: () => widget.onPick(_preview as T),
                                          child: Text('Choose ${_preview!.name}'),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                        ),
                      ],
                    )
                  : listView,
            ),
          ],
        );
      },
    );
  }
}

const alignments = [
  'Lawful Good', 'Neutral Good', 'Chaotic Good', //
  'Lawful Neutral', 'Neutral', 'Chaotic Neutral',
  'Lawful Evil', 'Neutral Evil', 'Chaotic Evil', 'Unaligned',
];

/// Alignment as a dropdown; an older free-text value is kept as an option.
class AlignmentPicker extends StatelessWidget {
  final String value;
  final ValueChanged<String> onChanged;
  const AlignmentPicker({super.key, required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final options = [...alignments, if (value.isNotEmpty && !alignments.contains(value)) value];
    return InputDecorator(
      decoration: const InputDecoration(labelText: 'Alignment', border: OutlineInputBorder()),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          isDense: true,
          isExpanded: true,
          value: value.isEmpty ? null : value,
          hint: const Text('Choose an alignment'),
          items: [for (final a in options) DropdownMenuItem(value: a, child: Text(a))],
          onChanged: (v) => onChanged(v ?? ''),
        ),
      ),
    );
  }
}

/// 2024 Player's Handbook languages.
const standardLanguages = [
  'Common', 'Common Sign Language', 'Draconic', 'Dwarvish', 'Elvish', //
  'Giant', 'Gnomish', 'Goblin', 'Halfling', 'Orc',
];
const rareLanguages = [
  'Abyssal', 'Celestial', 'Deep Speech', 'Druidic', 'Infernal', //
  'Primal', 'Sylvan', "Thieves' Cant", 'Undercommon',
];

/// Languages as tappable chips (standard, then rare), plus any others typed
/// in. Stored as a comma-separated list.
class LanguagePicker extends StatefulWidget {
  final String value;
  final ValueChanged<String> onChanged;
  const LanguagePicker({super.key, required this.value, required this.onChanged});

  static List<String> split(String v) => v.split(',').map((s) => s.trim()).where((s) => s.isNotEmpty).toList();

  @override
  State<LanguagePicker> createState() => _LanguagePickerState();
}

class _LanguagePickerState extends State<LanguagePicker> {
  late bool _showRare = LanguagePicker.split(widget.value).any(rareLanguages.contains);

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final known = LanguagePicker.split(widget.value);
    final others = known.where((l) => !standardLanguages.contains(l) && !rareLanguages.contains(l)).join(', ');
    void toggle(String l, bool on) {
      final list = [...known];
      on ? list.add(l) : list.remove(l);
      widget.onChanged(list.join(', '));
    }

    Widget chips(List<String> langs) => Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        for (final l in langs)
          FilterChip(label: Text(l), selected: known.contains(l), onSelected: (on) => toggle(l, on)),
      ],
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Languages', style: t.titleSmall),
        const SizedBox(height: 6),
        chips(standardLanguages),
        TextButton(
          onPressed: () => setState(() => _showRare = !_showRare),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Text(_showRare ? 'Hide rare languages' : 'Show rare languages'),
          ),
        ),
        if (_showRare) chips(rareLanguages),
        const SizedBox(height: 8),
        SyncedTextField(
          label: 'Other languages (comma-separated)',
          value: others,
          onChanged: (v) {
            final listed = known.where((l) => standardLanguages.contains(l) || rareLanguages.contains(l));
            widget.onChanged([...listed, ...LanguagePicker.split(v)].join(', '));
          },
        ),
      ],
    );
  }
}
