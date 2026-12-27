part of 'admin_page.dart';

class _LogsTab extends ConsumerStatefulWidget {
  const _LogsTab();
  @override
  ConsumerState<_LogsTab> createState() => _LogsTabState();
}

class _LogsTabState extends ConsumerState<_LogsTab> {
  final _searchCtl = TextEditingController();
  String _search = '';
  String? _priority;
  DateTime? _from;
  DateTime? _to;

  Future<void> _pickDates() async {
    final range = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: DateTime.now(),
      initialDateRange: _from != null && _to != null
          ? DateTimeRange(
              start: _from!,
              end: _to!.subtract(const Duration(seconds: 1)),
            )
          : null,
    );
    if (range == null) return;
    setState(() {
      _from = DateTime(range.start.year, range.start.month, range.start.day);
      _to = DateTime(
        range.end.year,
        range.end.month,
        range.end.day,
      ).add(const Duration(days: 1));
    });
  }

  @override
  void dispose() {
    _searchCtl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final v = ref.read(vaultonProvider);
    return Column(
      children: [
        LogFilterBar(
          searchController: _searchCtl,
          search: _search,
          priority: _priority,
          onSearch: (s) => setState(() => _search = s),
          onPriority: (p) => setState(() => _priority = p),
          from: _from,
          to: _to,
          onDates: _pickDates,
        ),
        Expanded(
          child: CursorList<Json>(
            key: ValueKey('$_search|$_priority|$_from|$_to'),
            empty: 'No Log Entries',
            fetch: (c) => v.logs(
              search: _search,
              minPriority: _priority,
              from: _from,
              to: _to,
              cursor: c,
              order: 'Desc',
            ),
            itemBuilder: (ctx, e, i) => LogLine(
              time: toDate(e['time']),
              priority: '${e['priority'] ?? 'Info'}',
              message: '${e['message']}',
            ),
          ),
        ),
      ],
    );
  }
}

// ------------------------------------------------------------------ audit
