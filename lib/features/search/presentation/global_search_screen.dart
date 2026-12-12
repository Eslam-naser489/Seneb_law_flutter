import 'package:seneb_law/app/settings/appearance_settings.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:seneb_law/app/theme/app_colors.dart';
import 'package:seneb_law/app/theme/app_widgets.dart';

import '../../../core/database/app_repository.dart';
import '../../../core/database/database.dart';
import '../domain/search_models.dart';

class GlobalSearchScreen extends StatefulWidget {
  const GlobalSearchScreen({super.key});
  @override
  State<GlobalSearchScreen> createState() => _GlobalSearchScreenState();
}

class _GlobalSearchScreenState extends State<GlobalSearchScreen> {
  final _text = TextEditingController();
  ScopedAppRepository get _repo =>
      context.read<AppRepository>() as ScopedAppRepository;
  Timer? _debounce;
  int _version = 0;
  late final Future<List<OfficeLawyerEntity>> _lawyers = _repo.getLawyers();
  List<SearchHit> _hits = [];
  String? _lawyer, _status;
  ArchiveFilter _archive = ArchiveFilter.active;
  bool _loading = false, _failed = false;

  void _search({bool now = false}) {
    _debounce?.cancel();
    final version = ++_version;
    final query = _text.text.trim();
    final filter = SearchFilter(
      lawyerId: _lawyer,
      status: _status,
      archive: _archive,
    );
    setState(() {
      _hits = [];
      _failed = false;
      _loading = query.isNotEmpty;
    });
    if (query.isEmpty) return;
    Future<void> run() async {
      try {
        final result = await _repo.search(query, filter);
        if (mounted && version == _version) {
          setState(() {
            _hits = result;
            _loading = false;
          });
        }
      } catch (_) {
        if (mounted && version == _version) {
          setState(() {
            _failed = true;
            _loading = false;
          });
        }
      }
    }

    if (now) {
      unawaited(run());
    } else {
      _debounce = Timer(const Duration(milliseconds: 300), run);
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _version++;
    _text.dispose();
    super.dispose();
  }

  Future<void> _open(SearchHit hit) async {
    final location = hit.caseId == null
        ? '/client/${Uri.encodeComponent(hit.clientId)}'
        : '/case/${Uri.encodeComponent(hit.caseId!)}';
    await context.push(location);
    if (mounted) _search(now: true);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(context.bilingual('البحث الموحد', 'Global search')),
    ),
    body: Column(
      children: [
        Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 16, 8),
          child: TextField(
            controller: _text,
            maxLength: 120,
            autofocus: true,
            decoration: InputDecoration(
              labelText: context.bilingual(
                'الاسم، الهاتف، الرقم القومي، القضية، الخصم أو الملاحظات',
                'Name, phone, national ID, case, opposing party, or notes',
              ),
              prefixIcon: const Icon(Icons.search),
              suffixIcon: IconButton(
                tooltip: context.bilingual('مسح البحث', 'Clear search'),
                icon: const Icon(Icons.clear),
                onPressed: () {
                  _text.clear();
                  _search(now: true);
                },
              ),
            ),
            onChanged: (_) => _search(),
            onSubmitted: (_) => _search(now: true),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Wrap(
            spacing: 12,
            runSpacing: 8,
            children: [
              FutureBuilder(
                future: _lawyers,
                builder: (context, snapshot) => SizedBox(
                  width: 200,
                  child: DropdownButtonFormField<String>(
                    key: ValueKey('lawyer-$_lawyer'),
                    initialValue: _lawyer,
                    isExpanded: true,
                    decoration: InputDecoration(
                      labelText: context.bilingual('المحامي', 'Lawyer'),
                    ),
                    items: [
                      DropdownMenuItem(
                        value: null,
                        child: Text(
                          context.bilingual('كل المحامين', 'All lawyers'),
                        ),
                      ),
                      for (final p in snapshot.data ?? <OfficeLawyerEntity>[])
                        DropdownMenuItem(
                          value: p.id,
                          child: Text(p.name, overflow: TextOverflow.ellipsis),
                        ),
                    ],
                    onChanged: (value) {
                      _lawyer = value;
                      _search(now: true);
                    },
                  ),
                ),
              ),
              SizedBox(
                width: 150,
                child: DropdownButtonFormField<String>(
                  key: ValueKey('status-$_status'),
                  initialValue: _status,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: context.bilingual('حالة القضية', 'Case status'),
                  ),
                  items: [
                    DropdownMenuItem(
                      value: null,
                      child: Text(
                        context.bilingual('كل الحالات', 'All statuses'),
                      ),
                    ),
                    DropdownMenuItem(
                      value: 'ACTIVE',
                      child: Text(context.bilingual('جارية', 'Active')),
                    ),
                    DropdownMenuItem(
                      value: 'ON_HOLD',
                      child: Text(context.bilingual('موقوفة', 'On hold')),
                    ),
                    DropdownMenuItem(
                      value: 'CLOSED',
                      child: Text(context.bilingual('منتهية', 'Closed')),
                    ),
                    DropdownMenuItem(
                      value: 'ARCHIVED',
                      child: Text(context.bilingual('مؤرشفة', 'Archived')),
                    ),
                    DropdownMenuItem(
                      value: 'LEGACY',
                      child: Text(
                        context.bilingual('حالة قديمة', 'Legacy status'),
                      ),
                    ),
                  ],
                  onChanged: (value) {
                    _status = value;
                    _search(now: true);
                  },
                ),
              ),
              SizedBox(
                width: 150,
                child: DropdownButtonFormField<ArchiveFilter>(
                  key: ValueKey(_archive),
                  initialValue: _archive,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: context.bilingual('الموكلون', 'Clients'),
                  ),
                  items: [
                    DropdownMenuItem(
                      value: ArchiveFilter.active,
                      child: Text(context.bilingual('النشطون', 'Active')),
                    ),
                    DropdownMenuItem(
                      value: ArchiveFilter.archived,
                      child: Text(context.bilingual('المؤرشفون', 'Archived')),
                    ),
                    DropdownMenuItem(
                      value: ArchiveFilter.all,
                      child: Text(context.bilingual('الكل', 'All')),
                    ),
                  ],
                  onChanged: (value) {
                    _archive = value!;
                    _search(now: true);
                  },
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Expanded(child: _results()),
      ],
    ),
  );

  Widget _results() {
    if (_loading) {
      return AppLoadingIndicator(
        message: context.bilingual('جارٍ البحث...', 'Searching…'),
      );
    }
    if (_failed) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.error_outline, size: 48, color: AppColors.error),
              const SizedBox(height: 12),
              Text(
                context.bilingual(
                  'تعذر إتمام البحث.',
                  'Could not complete the search.',
                ),
              ),
              const SizedBox(height: 16),
              OutlinedButton(
                onPressed: () => _search(now: true),
                child: Text(context.bilingual('إعادة المحاولة', 'Retry')),
              ),
            ],
          ),
        ),
      );
    }
    if (_text.text.trim().isEmpty) {
      return Center(
        child: Padding(
          padding: EdgeInsets.all(32),
          child: AppEmptyState(
            icon: Icons.search,
            title: context.bilingual(
              'اكتب اسمًا أو رقمًا للبحث',
              'Enter a name or number to search',
            ),
            subtitle: context.bilingual(
              'يمكنك البحث باسم الموكل، رقم الهاتف، الرقم القومي، أو رقم القضية.',
              'Search by client name, phone number, national ID, or case number.',
            ),
          ),
        ),
      );
    }
    if (_hits.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AppEmptyState(
                icon: Icons.search_off_outlined,
                title: context.bilingual(
                  'لا توجد نتائج مطابقة للبحث',
                  'No matching results',
                ),
                subtitle: context.bilingual(
                  'جرّب البحث بكلمات أخرى أو تحقق من الفلاتر المحددة.',
                  'Try another search or check your filters.',
                ),
              ),
              if (_lawyer != null ||
                  _status != null ||
                  _archive != ArchiveFilter.active) ...[
                const SizedBox(height: 16),
                OutlinedButton.icon(
                  icon: const Icon(Icons.filter_alt_off_outlined, size: 18),
                  onPressed: () {
                    _lawyer = null;
                    _status = null;
                    _archive = ArchiveFilter.active;
                    _search(now: true);
                  },
                  label: Text(
                    context.bilingual('مسح الفلاتر', 'Clear filters'),
                  ),
                ),
              ],
            ],
          ),
        ),
      );
    }
    final groups = <String, List<SearchHit>>{};
    for (final hit in _hits) {
      groups.putIfAbsent(hit.clientId, () => []).add(hit);
    }
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        if (_hits.length == 200)
          ListTile(
            title: Text(
              context.bilingual(
                'تُعرض أول ٢٠٠ نتيجة. ضيّق نطاق البحث.',
                'Showing the first 200 results. Narrow your search.',
              ),
            ),
          ),
        for (final group in groups.values)
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.person_outline),
                  title: Text(group.first.name),
                  subtitle: Text(
                    [
                      if (group.first.archived)
                        context.bilingual('مؤرشف', 'Archived'),
                      for (final hit in group.where((h) => h.caseId == null))
                        _match(hit.match),
                    ].join(' · '),
                  ),
                  onTap: () => _open(
                    SearchHit(
                      group.first.clientId,
                      group.first.name,
                      group.first.archived,
                    ),
                  ),
                ),
                for (final hit in group.where((h) => h.caseId != null))
                  ListTile(
                    contentPadding: const EdgeInsetsDirectional.only(
                      start: 48,
                      end: 16,
                    ),
                    title: Text(
                      context.bilingual(
                        'قضية ${hit.caseNumber}',
                        'Case ${hit.caseNumber}',
                      ),
                    ),
                    subtitle: Text(_match(hit.match)),
                    onTap: () => _open(hit),
                  ),
              ],
            ),
          ),
      ],
    );
  }

  String _match(String? code) => switch (code) {
    'PHONE' => 'تطابق في الهاتف',
    'ID' => 'تطابق في الرقم القومي',
    'CASE' => 'تطابق في رقم القضية',
    'OPPONENT' => 'تطابق في الخصم',
    'NOTE' => 'تطابق في الملاحظات',
    _ => 'تطابق في الاسم',
  };
}
