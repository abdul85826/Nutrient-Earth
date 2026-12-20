// ==============================================================================
// Nutrient Earth — Botanical Library
//
// A serious evidence library (not a chatbot): live Europe PMC scholarly
// search by common/scientific name, the app's existing traditional-living
// millet profiles with provenance labels, evidence classification derived
// only from each record's publication types, and per-account saved entries.
// No plant records, studies, compounds, doses, or interactions are invented:
// fields absent from a source record are shown as absent.
// ==============================================================================

import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/design_system/tokens/ne_tokens.dart';
import '../../../core/services/acquisition/direct_europe_pmc_client.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/services/traditional/traditional_living_intelligence_service.dart';
import '../../chat/domain/workspace_feature_context.dart';
import '../../chat/presentation/workspace_navigation_helper.dart';
import '../../today/presentation/widgets/next_action_card.dart';

enum _BotanicalFilter { all, traditional, human, synthesis, animalInVitro, saved }

class _SavedEntry {
  final String key;
  final String title;
  final Map<String, dynamic>? recordJson;
  final String? milletBotanicalName;

  const _SavedEntry({
    required this.key,
    required this.title,
    this.recordJson,
    this.milletBotanicalName,
  });

  EuropePmcArticleRecord? get article {
    if (recordJson == null) return null;
    return EuropePmcArticleRecord(
      id: recordJson!['id']?.toString(),
      source: recordJson!['source']?.toString(),
      pmid: recordJson!['pmid']?.toString(),
      pmcid: recordJson!['pmcid']?.toString(),
      doi: recordJson!['doi']?.toString(),
      title: recordJson!['title']?.toString() ?? title,
      abstractText: recordJson!['abstractText']?.toString() ?? '',
      authorString: recordJson!['authorString']?.toString() ?? '',
      journalTitle: recordJson!['journalTitle']?.toString() ?? '',
      pubYear: recordJson!['pubYear']?.toString() ?? '',
      citedByCount: (recordJson!['citedByCount'] as num?)?.toInt() ?? 0,
      isOpenAccess: recordJson!['isOpenAccess'] == true,
      hasRetraction: recordJson!['hasRetraction'] == true,
      publicationTypes: ((recordJson!['publicationTypes'] as List<dynamic>?) ??
              const [])
          .map((e) => e.toString())
          .toList(),
      rawSha256: recordJson!['rawSha256']?.toString() ?? key,
    );
  }
}

class BotanicalLibraryScreen extends ConsumerStatefulWidget {
  const BotanicalLibraryScreen({super.key});

  @override
  ConsumerState<BotanicalLibraryScreen> createState() =>
      _BotanicalLibraryScreenState();
}

class _BotanicalLibraryScreenState
    extends ConsumerState<BotanicalLibraryScreen> {
  final TextEditingController _searchController = TextEditingController();
  final DirectEuropePmcClient _client = DirectEuropePmcClient();

  List<EuropePmcArticleRecord> _results = const [];
  bool _isSearching = false;
  String? _searchError;
  String? _searchedQuery;
  _BotanicalFilter _filter = _BotanicalFilter.all;
  Map<String, _SavedEntry> _saved = const {};

  String get _userId =>
      ref.read(currentUserProvider)?.id ?? 'anonymous';

  Future<String> _savedKey() async {
    final digest = sha256.convert(utf8.encode(_userId));
    return 'ne_botanical_saved_v1_$digest';
  }

  Future<void> _loadSaved() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(await _savedKey());
      if (raw == null || raw.isEmpty) return;
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      final entries = <String, _SavedEntry>{};
      decoded.forEach((key, value) {
        if (value is Map<String, dynamic>) {
          entries[key] = _SavedEntry(
            key: key,
            title: value['title']?.toString() ?? key,
            recordJson: value['record'] as Map<String, dynamic>?,
            milletBotanicalName: value['millet']?.toString(),
          );
        }
      });
      if (mounted) setState(() => _saved = entries);
    } catch (_) {
      // Saved entries are a convenience; failure to load must not block use.
    }
  }

  Future<void> _toggleSaved(_SavedEntry entry) async {
    final updated = Map<String, _SavedEntry>.from(_saved);
    if (updated.containsKey(entry.key)) {
      updated.remove(entry.key);
    } else {
      updated[entry.key] = entry;
    }
    setState(() => _saved = updated);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        await _savedKey(),
        jsonEncode(
          updated.map(
            (key, value) => MapEntry(
              key,
              {
                'title': value.title,
                'record': value.recordJson,
                'millet': value.milletBotanicalName,
              },
            ),
          ),
        ),
      );
    } catch (_) {}
  }

  String _articleKey(EuropePmcArticleRecord record) =>
      record.rawSha256.isNotEmpty
          ? 'art:${record.rawSha256}'
          : 'art:${record.pmid ?? record.doi ?? record.title}';

  String _evidenceClass(EuropePmcArticleRecord record) {
    final types = record.publicationTypes.join(' ').toLowerCase();
    if (types.contains('clinical trial') || types.contains('randomized')) {
      return 'Human clinical study';
    }
    if (types.contains('meta-analysis') || types.contains('systematic review')) {
      return 'Evidence synthesis';
    }
    if (types.contains('review')) return 'Review article';
    if (types.contains('animal')) return 'Animal study';
    if (types.contains('in vitro')) return 'In-vitro study';
    return 'Study type not specified';
  }

  bool _matchesFilter(EuropePmcArticleRecord record) {
    final evidence = _evidenceClass(record);
    switch (_filter) {
      case _BotanicalFilter.all:
      case _BotanicalFilter.traditional:
        return true;
      case _BotanicalFilter.human:
        return evidence == 'Human clinical study';
      case _BotanicalFilter.synthesis:
        return evidence == 'Evidence synthesis' ||
            evidence == 'Review article';
      case _BotanicalFilter.animalInVitro:
        return evidence == 'Animal study' || evidence == 'In-vitro study';
      case _BotanicalFilter.saved:
        return _saved.containsKey(_articleKey(record));
    }
  }

  Future<void> _runSearch(String rawQuery) async {
    final query = rawQuery.trim();
    if (query.isEmpty || _isSearching) return;
    setState(() {
      _isSearching = true;
      _searchError = null;
      _searchedQuery = query;
    });
    try {
      final records = await _client
          .search(query, pageSize: 12)
          .timeout(const Duration(seconds: 15));
      final usable = records.where((r) => !r.hasRetraction).toList();
      if (!mounted) return;
      setState(() {
        _results = usable;
        _isSearching = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isSearching = false;
        _searchError =
            'Search could not be completed right now. Check your connection and try again.';
      });
    }
  }

  Future<void> _openExternal(String? pmid, String? doi) async {
    String? url;
    if (pmid != null && pmid.isNotEmpty) {
      url = 'https://pubmed.ncbi.nlm.nih.gov/$pmid/';
    } else if (doi != null && doi.isNotEmpty) {
      url = 'https://doi.org/$doi';
    }
    if (url == null) return;
    final uri = Uri.tryParse(url);
    var launched = false;
    if (uri != null) {
      try {
        launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
      } catch (_) {
        launched = false;
      }
    }
    if (!mounted || launched) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Could not open the source. Reference: ${pmid != null && pmid.isNotEmpty ? 'PMID $pmid' : 'DOI $doi'}'),
      ),
    );
  }

  void _showArticleDetail(EuropePmcArticleRecord record) {
    final key = _articleKey(record);
    final isSaved = _saved.containsKey(key);
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: NETokens.background,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) {
        return DraggableScrollableSheet(
          initialChildSize: 0.75,
          minChildSize: 0.4,
          maxChildSize: 0.95,
          expand: false,
          builder: (context, scrollController) {
            return SingleChildScrollView(
              controller: scrollController,
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: NETokens.borderSubtle,
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    record.title,
                    style: GoogleFonts.newsreader(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      color: NETokens.primary,
                      height: 1.25,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      _chip(_evidenceClass(record)),
                      if (record.pubYear.isNotEmpty) _chip(record.pubYear),
                      if (record.pmid != null && record.pmid!.isNotEmpty)
                        _chip('PMID ${record.pmid}'),
                      if (record.doi != null && record.doi!.isNotEmpty)
                        _chip('DOI ${record.doi}'),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(
                    [record.authorString, record.journalTitle]
                        .where((s) => s.trim().isNotEmpty)
                        .join(' · '),
                    style: GoogleFonts.manrope(
                      fontSize: 12,
                      color: NETokens.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    'Abstract (from the scholarly record)',
                    style: _detailHeading(),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    record.abstractText.isNotEmpty
                        ? record.abstractText
                        : 'No abstract is available in this record.',
                    style: GoogleFonts.manrope(
                      fontSize: 13.5,
                      color: NETokens.primary,
                      height: 1.5,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFF6E9),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: const Color(0xFFE8D9B8)),
                    ),
                    child: Text(
                      'Safety: natural does not mean safe. This record alone does not establish safety, dosage, or effectiveness for you. Check interactions and suitability with a qualified clinician or pharmacist.',
                      style: GoogleFonts.manrope(
                        fontSize: 12,
                        color: const Color(0xFF6B5510),
                        height: 1.4,
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    height: 46,
                    child: OutlinedButton.icon(
                      key: const Key('botanical_study_ask_btn'),
                      onPressed: () {
                        Navigator.of(sheetContext).pop();
                        WorkspaceNavigationHelper.askInWorkspace(
                          context,
                          ref,
                          query:
                              'What are the key findings, safety considerations, and limitations of "${record.title}"?',
                          featureContext:
                              WorkspaceFeatureContext.fromBotanicalStudy(
                            title: record.title,
                            evidenceClass: _evidenceClass(record),
                            queryTopic: _searchedQuery,
                            pubYear: record.pubYear,
                            pmid: record.pmid,
                            doi: record.doi,
                            journalTitle: record.journalTitle,
                            abstractText: record.abstractText,
                          ),
                        );
                      },
                      style: OutlinedButton.styleFrom(
                        foregroundColor: NETokens.deepGreen,
                        side: const BorderSide(color: NETokens.borderDefault),
                      ),
                      icon: const Icon(Icons.psychology_alt_outlined, size: 18),
                      label: const Text('Ask workspace about safety & evidence'),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: SizedBox(
                          height: 48,
                          child: FilledButton(
                            onPressed: () =>
                                _openExternal(record.pmid, record.doi),
                            style: FilledButton.styleFrom(
                              backgroundColor: NETokens.deepGreen,
                            ),
                            child: const Text('Open source record'),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      SizedBox(
                        height: 48,
                        child: OutlinedButton.icon(
                          onPressed: () async {
                            await _toggleSaved(
                              _SavedEntry(
                                key: key,
                                title: record.title,
                                recordJson: record.toJson(),
                              ),
                            );
                            if (sheetContext.mounted) {
                              Navigator.of(sheetContext).pop();
                            }
                          },
                          icon: Icon(
                            isSaved
                                ? Icons.bookmark_rounded
                                : Icons.bookmark_outline_rounded,
                            size: 18,
                          ),
                          label: Text(isSaved ? 'Saved' : 'Save'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  TextStyle _detailHeading() => GoogleFonts.manrope(
        fontSize: 13,
        fontWeight: FontWeight.w800,
        color: NETokens.primary,
      );

  Widget _chip(String label) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: const Color(0xFFEEF3EE),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: NETokens.borderSubtle),
      ),
      child: Text(
        label,
        style: GoogleFonts.manrope(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: NETokens.primary,
        ),
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    _loadSaved();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final millets =
        ref.watch(traditionalLivingIntelligenceServiceProvider).getMilletProfiles();
    final filteredResults = _results.where(_matchesFilter).toList();
    final savedArticles = _saved.values
        .where((e) => e.article != null)
        .map((e) => e.article!)
        .where((r) => !r.hasRetraction)
        .toList();
    final visibleMillets = _filter == _BotanicalFilter.saved
        ? millets
            .where((m) => _saved.containsKey('millet:${m.botanicalName}'))
            .toList()
        : millets;
    final showTraditional = _filter == _BotanicalFilter.all ||
        _filter == _BotanicalFilter.traditional ||
        _filter == _BotanicalFilter.saved;

    return Scaffold(
      backgroundColor: NETokens.background,
      appBar: AppBar(
        backgroundColor: NETokens.background,
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: IconButton(
          tooltip: 'Back',
          icon: const Icon(Icons.arrow_back_rounded,
              color: NETokens.darkEvergreen),
          onPressed: () {
            if (context.canPop()) {
              context.pop();
            } else {
              context.go('/workspace');
            }
          },
        ),
        title: Text(
          'Botanical Library',
          style: GoogleFonts.newsreader(
            fontSize: 20,
            fontWeight: FontWeight.w700,
            color: NETokens.primary,
          ),
        ),
      ),
      body: Column(
        children: [
          const NextActionStrip(),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
              children: [
                Text(
                  'Search plants by common or scientific name and review the underlying studies — including study type, provenance, and limits.',
                  style: GoogleFonts.manrope(
                    fontSize: 12.5,
                    color: NETokens.textSecondary,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        key: const Key('botanical_search_field'),
                        controller: _searchController,
                        textInputAction: TextInputAction.search,
                        onSubmitted: _runSearch,
                        decoration: InputDecoration(
                          hintText: 'e.g. Ashwagandha, Eleusine coracana, turmeric…',
                          filled: true,
                          fillColor: Colors.white,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                            borderSide:
                                const BorderSide(color: NETokens.borderDefault),
                          ),
                          prefixIcon: const Icon(Icons.search_rounded, size: 20),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    SizedBox(
                      height: 48,
                      child: FilledButton(
                        key: const Key('botanical_search_btn'),
                        onPressed: _isSearching
                            ? null
                            : () => _runSearch(_searchController.text),
                        style: FilledButton.styleFrom(
                          backgroundColor: NETokens.deepGreen,
                        ),
                        child: _isSearching
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Text('Search studies'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      _filterChip('All', _BotanicalFilter.all),
                      _filterChip('Traditional grains', _BotanicalFilter.traditional),
                      _filterChip('Human studies', _BotanicalFilter.human),
                      _filterChip('Evidence syntheses', _BotanicalFilter.synthesis),
                      _filterChip('Animal / in-vitro', _BotanicalFilter.animalInVitro),
                      _filterChip('Saved', _BotanicalFilter.saved),
                    ],
                  ),
                ),
                if (_searchedQuery != null && _searchedQuery!.trim().isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: OutlinedButton.icon(
                      key: const Key('botanical_ask_topic_btn'),
                      onPressed: () {
                        final topic = _searchedQuery!.trim();
                        WorkspaceNavigationHelper.askInWorkspace(
                          context,
                          ref,
                          query:
                              'What does scientific evidence say about the safety, interactions, and uses of $topic?',
                          featureContext:
                              WorkspaceFeatureContext.fromBotanicalPlant(
                            commonName: topic,
                            scientificName: topic,
                          ),
                        );
                      },
                      style: OutlinedButton.styleFrom(
                        foregroundColor: NETokens.deepGreen,
                        backgroundColor: const Color(0xFFEFF4EE),
                        side: const BorderSide(color: NETokens.borderDefault),
                      ),
                      icon: const Icon(Icons.psychology_alt_outlined, size: 17),
                      label: Text('Ask workspace about "${_searchedQuery!.trim()}" safety'),
                    ),
                  ),
                ],
                if (_searchError != null) ...[
                  const SizedBox(height: 14),
                  Text(
                    _searchError!,
                    style: GoogleFonts.manrope(
                      fontSize: 13,
                      color: NETokens.error,
                    ),
                  ),
                  TextButton(
                    onPressed: () =>
                        _runSearch(_searchedQuery ?? _searchController.text),
                    child: const Text('Retry search'),
                  ),
                ],
                if (showTraditional && visibleMillets.isNotEmpty) ...[
                  const SizedBox(height: 18),
                  _sectionHeading('Traditional grains in Nutrient Earth'),
                  const SizedBox(height: 4),
                  Text(
                    'Traditional culinary profiles from the app knowledge base. They describe cultural use and preparation; they do not by themselves prove safety or effectiveness.',
                    style: GoogleFonts.manrope(
                      fontSize: 11.5,
                      color: NETokens.textMuted,
                      height: 1.35,
                    ),
                  ),
                  const SizedBox(height: 10),
                  for (final millet in visibleMillets)
                    _milletCard(millet),
                ],
                const SizedBox(height: 18),
                _sectionHeading(
                  _filter == _BotanicalFilter.saved
                      ? 'Saved studies'
                      : 'Studies from Europe PMC',
                ),
                const SizedBox(height: 10),
                if (_isSearching)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 24),
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (_filter == _BotanicalFilter.saved &&
                    filteredResults.isEmpty &&
                    savedArticles.isEmpty &&
                    _searchedQuery == null)
                  _emptyNote(
                    'Nothing saved yet. Save a study or traditional grain and it will appear here.',
                  )
                else if (_searchedQuery == null &&
                    _filter != _BotanicalFilter.saved)
                  _emptyNote(
                    'Search any plant by common or scientific name to retrieve real scholarly records with PMID/DOI provenance.',
                  )
                else if (_filter == _BotanicalFilter.saved &&
                    savedArticles.isEmpty &&
                    _results.isEmpty)
                  _emptyNote(
                    'Nothing saved yet. Save a study or traditional grain and it will appear here.',
                  )
                else if (filteredResults.isEmpty &&
                    !(_filter == _BotanicalFilter.saved &&
                        savedArticles.isNotEmpty))
                  _emptyNote(
                    'No studies match this filter. Try clearing the filter or searching the scientific name.',
                  )
                else ...[
                  for (final record in (_filter == _BotanicalFilter.saved
                      ? savedArticles
                      : filteredResults))
                    _articleCard(record),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _filterChip(String label, _BotanicalFilter filter) {
    final selected = _filter == filter;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ChoiceChip(
        label: Text(label),
        selected: selected,
        showCheckmark: false,
        onSelected: (_) => setState(() => _filter = filter),
      ),
    );
  }

  Widget _sectionHeading(String text) {
    return Text(
      text,
      style: GoogleFonts.manrope(
        fontSize: 15,
        fontWeight: FontWeight.w800,
        color: NETokens.primary,
      ),
    );
  }

  Widget _emptyNote(String text) {
    return Container(
      key: const Key('botanical_empty_note'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(NETokens.radiusMd),
        border: Border.all(color: NETokens.borderDefault),
      ),
      child: Text(
        text,
        style: GoogleFonts.manrope(
          fontSize: 12.5,
          color: NETokens.textSecondary,
          height: 1.4,
        ),
      ),
    );
  }

  Widget _milletCard(MilletProfile millet) {
    final savedKey = 'millet:${millet.botanicalName}';
    final isSaved = _saved.containsKey(savedKey);
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(NETokens.radiusMd),
        border: Border.all(color: NETokens.borderDefault),
        boxShadow: NETokens.cardShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      millet.commonName,
                      style: GoogleFonts.manrope(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        color: NETokens.primary,
                      ),
                    ),
                    Text(
                      millet.botanicalName,
                      style: GoogleFonts.manrope(
                        fontSize: 12.5,
                        fontStyle: FontStyle.italic,
                        color: NETokens.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                key: Key('botanical_save_${millet.botanicalName}'),
                tooltip: isSaved ? 'Remove from saved' : 'Save entry',
                icon: Icon(
                  isSaved
                      ? Icons.bookmark_rounded
                      : Icons.bookmark_outline_rounded,
                  color: NETokens.emerald,
                ),
                onPressed: () => _toggleSaved(
                  _SavedEntry(
                    key: savedKey,
                    title: millet.commonName,
                    milletBotanicalName: millet.botanicalName,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            millet.regionalNames,
            style: GoogleFonts.manrope(fontSize: 11.5, color: NETokens.textMuted),
          ),
          const SizedBox(height: 8),
          _labeled('Traditional use', millet.traditionalCulinaryUse),
          _labeled('Preparation', millet.optimalPreparationProtocol),
          _labeled('Reported nutrition', millet.nutritionalSignature),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.tonalIcon(
                key: Key('botanical_ask_safety_${millet.botanicalName}'),
                onPressed: () {
                  WorkspaceNavigationHelper.askInWorkspace(
                    context,
                    ref,
                    query:
                        'What does evidence say about the safety, preparation, and interactions of ${millet.commonName} (${millet.botanicalName})?',
                    featureContext: WorkspaceFeatureContext.fromBotanicalPlant(
                      commonName: millet.commonName,
                      scientificName: millet.botanicalName,
                      regionalNames: millet.regionalNames,
                      traditionalUse: millet.traditionalCulinaryUse,
                      preparationProtocol: millet.optimalPreparationProtocol,
                      nutritionalSignature: millet.nutritionalSignature,
                    ),
                  );
                },
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFFEAF0EC),
                  foregroundColor: NETokens.deepGreen,
                ),
                icon: const Icon(Icons.psychology_alt_outlined, size: 16),
                label: const Text('Ask about safety'),
              ),
              OutlinedButton(
                onPressed: () {
                  setState(() {
                    _filter = _BotanicalFilter.all;
                    _searchController.text = millet.botanicalName;
                  });
                  _runSearch(millet.botanicalName);
                },
                child: const Text('Find studies for this plant'),
              ),
              TextButton(
                key: Key('botanical_stage_${millet.botanicalName}'),
                onPressed: () {
                  WorkspaceNavigationHelper.stageContextInWorkspace(
                    context,
                    ref,
                    featureContext: WorkspaceFeatureContext.fromBotanicalPlant(
                      commonName: millet.commonName,
                      scientificName: millet.botanicalName,
                      regionalNames: millet.regionalNames,
                      traditionalUse: millet.traditionalCulinaryUse,
                      preparationProtocol: millet.optimalPreparationProtocol,
                      nutritionalSignature: millet.nutritionalSignature,
                    ),
                    draftPrompt: 'About ${millet.commonName}: ',
                  );
                },
                child: const Text('Ask custom question'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _labeled(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: RichText(
        text: TextSpan(
          style: GoogleFonts.manrope(
            fontSize: 12.5,
            color: NETokens.textSecondary,
            height: 1.4,
          ),
          children: [
            TextSpan(
              text: '$label: ',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            TextSpan(text: value),
          ],
        ),
      ),
    );
  }

  Widget _articleCard(EuropePmcArticleRecord record) {
    final key = _articleKey(record);
    final isSaved = _saved.containsKey(key);
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(NETokens.radiusMd),
        border: Border.all(color: NETokens.borderDefault),
        boxShadow: NETokens.cardShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  record.title,
                  style: GoogleFonts.manrope(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: NETokens.primary,
                    height: 1.3,
                  ),
                ),
              ),
              IconButton(
                tooltip: isSaved ? 'Remove from saved' : 'Save study',
                icon: Icon(
                  isSaved
                      ? Icons.bookmark_rounded
                      : Icons.bookmark_outline_rounded,
                  color: NETokens.emerald,
                ),
                onPressed: () => _toggleSaved(
                  _SavedEntry(
                    key: key,
                    title: record.title,
                    recordJson: record.toJson(),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              _chip(_evidenceClass(record)),
              if (record.pubYear.isNotEmpty) _chip(record.pubYear),
              if (record.pmid != null && record.pmid!.isNotEmpty)
                _chip('PMID ${record.pmid}'),
              if (record.doi != null && record.doi!.isNotEmpty)
                _chip('DOI ${record.doi}'),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            [
              record.authorString,
              record.journalTitle,
            ].where((s) => s.trim().isNotEmpty).join(' · '),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.manrope(fontSize: 11.5, color: NETokens.textMuted),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              TextButton(
                onPressed: () => _showArticleDetail(record),
                child: const Text('View record & safety notes'),
              ),
              TextButton.icon(
                key: Key('botanical_ask_study_$key'),
                onPressed: () {
                  WorkspaceNavigationHelper.askInWorkspace(
                    context,
                    ref,
                    query:
                        'What are the key findings, safety considerations, and limitations of "${record.title}"?',
                    featureContext: WorkspaceFeatureContext.fromBotanicalStudy(
                      title: record.title,
                      evidenceClass: _evidenceClass(record),
                      queryTopic: _searchedQuery,
                      pubYear: record.pubYear,
                      pmid: record.pmid,
                      doi: record.doi,
                      journalTitle: record.journalTitle,
                      abstractText: record.abstractText,
                    ),
                  );
                },
                style: TextButton.styleFrom(
                  foregroundColor: NETokens.deepGreen,
                ),
                icon: const Icon(Icons.psychology_alt_outlined, size: 16),
                label: const Text('Ask workspace'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
