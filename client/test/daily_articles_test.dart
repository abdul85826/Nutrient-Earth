// ==============================================================================
// Daily Articles regression suite
// Contract: exactly five articles, live Europe PMC provenance (real PMID/DOI,
// extractive abstract summaries), 24h persistent user+goal-isolated cache,
// single-flight refresh, previous-set preservation on failure, goal-change
// invalidation, text-first section with no images.
// ==============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nutrient_earth_client/core/services/acquisition/direct_europe_pmc_client.dart';
import 'package:nutrient_earth_client/core/services/learn_repository.dart';
import 'package:nutrient_earth_client/features/today/presentation/widgets/learn_today_section.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeEuropeClient extends DirectEuropePmcClient {
  int callCount = 0;
  final List<String> queries = [];
  bool throwOnSearch = false;
  Duration delay = Duration.zero;
  int validCount = 8;

  @override
  Future<List<EuropePmcArticleRecord>> search(
    String query, {
    int pageSize = 10,
    String resultType = 'core',
  }) async {
    callCount++;
    queries.add(query);
    if (delay > Duration.zero) {
      await Future<void>.delayed(delay);
    }
    if (throwOnSearch) throw Exception('network down');
    final records = <EuropePmcArticleRecord>[];
    for (var i = 0; i < validCount; i++) {
      records.add(EuropePmcArticleRecord(
        pmid: '${4100000 + i}',
        doi: '10.1000/test.$i',
        title: 'Randomized study number $i on nutrition and recovery outcomes',
        abstractText:
            'This randomized study examined dietary intervention effects in healthy adults over twelve weeks. '
            'The intervention group improved recovery markers and the findings suggest sustained benefit. '
            'Conclusion: structured nutrition improved measurable recovery outcomes compared with control.',
        authorString: 'Test A, Test B',
        journalTitle: 'Test Journal',
        pubYear: '2024',
        citedByCount: 42,
        isOpenAccess: true,
        hasRetraction: false,
        rawSha256: 'fakehash',
      ));
    }
    // Invalid records that must be skipped: retracted + missing identifiers.
    records.add(const EuropePmcArticleRecord(
      pmid: '99999999',
      title: 'Retracted study that must never appear',
      abstractText:
          'This abstract is long enough to pass length checks but the record is retracted and must be skipped entirely by validation logic.',
      authorString: 'Bad A',
      journalTitle: 'Bad Journal',
      pubYear: '2020',
      hasRetraction: true,
      rawSha256: 'fakehash',
    ));
    records.add(const EuropePmcArticleRecord(
      title: 'Record without any verifiable identifier at all',
      abstractText:
          'This abstract is long enough to pass length checks but there is no PMID or DOI so provenance cannot be verified for display.',
      authorString: 'Bad A',
      journalTitle: 'Bad Journal',
      pubYear: '2020',
      rawSha256: 'fakehash',
    ));
    return records;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    LearnRepository.resetDailyArticlesCacheForTesting();
  });

  test('returns exactly five live articles with verifiable provenance', () async {
    final client = _FakeEuropeClient();
    final items = await LearnRepository.fetchDailyArticles(
      userId: 'user-muscle-1',
      goals: const ['Build muscle and strength'],
      client: client,
      clock: () => DateTime.utc(2026, 12, 9),
    );

    expect(items.length, 5);
    expect(client.callCount, 1);
    expect(client.queries.single.toLowerCase(), contains('protein'));
    for (final item in items) {
      expect(item.type, LearnContentType.article);
      expect(item.pmid, isNotNull);
      expect(item.destinationUrl,
          startsWith('https://pubmed.ncbi.nlm.nih.gov/'));
      expect(item.thumbnailAsset, isEmpty);
      // Extractive summary from the real abstract, not meta filler.
      expect(item.description.toLowerCase(), contains('randomized study'));
      expect(item.keyTakeaways, isNotEmpty);
    }
    expect(items.map((i) => i.id).toSet().length, 5);
  });

  test('sleep-goal query differs from muscle-goal query (personalization)', () async {
    final client = _FakeEuropeClient();
    await LearnRepository.fetchDailyArticles(
      userId: 'user-sleep-1',
      goals: const ['Better sleep'],
      client: client,
      clock: () => DateTime.utc(2026, 12, 9),
    );
    expect(client.queries.single.toLowerCase(), contains('sleep'));
  });

  test('24h cache: fresh set reused, stale set refreshed once', () async {
    final client = _FakeEuropeClient();
    var now = DateTime.utc(2026, 12, 9, 8);
    final first = await LearnRepository.fetchDailyArticles(
      userId: 'user-cache-1',
      goals: const ['Better sleep'],
      client: client,
      clock: () => now,
    );
    expect(client.callCount, 1);

    now = now.add(const Duration(hours: 1));
    final second = await LearnRepository.fetchDailyArticles(
      userId: 'user-cache-1',
      goals: const ['Better sleep'],
      client: client,
      clock: () => now,
    );
    expect(client.callCount, 1, reason: 'within 24h must not re-search');
    expect(second.map((i) => i.id), first.map((i) => i.id));

    now = now.add(const Duration(hours: 24));
    await LearnRepository.fetchDailyArticles(
      userId: 'user-cache-1',
      goals: const ['Better sleep'],
      client: client,
      clock: () => now,
    );
    expect(client.callCount, 2, reason: 'after 24h must refresh');
  });

  test('goal change invalidates cache and re-searches', () async {
    final client = _FakeEuropeClient();
    final now = DateTime.utc(2026, 12, 9);
    await LearnRepository.fetchDailyArticles(
      userId: 'user-goals-1',
      goals: const ['Build muscle'],
      client: client,
      clock: () => now,
    );
    await LearnRepository.fetchDailyArticles(
      userId: 'user-goals-1',
      goals: const ['Better sleep'],
      client: client,
      clock: () => now,
    );
    expect(client.callCount, 2);
    expect(client.queries[1].toLowerCase(), contains('sleep'));
  });

  test('cache is isolated per user', () async {
    final client = _FakeEuropeClient();
    final now = DateTime.utc(2026, 12, 9);
    await LearnRepository.fetchDailyArticles(
      userId: 'user-a',
      goals: const ['Better sleep'],
      client: client,
      clock: () => now,
    );
    await LearnRepository.fetchDailyArticles(
      userId: 'user-b',
      goals: const ['Better sleep'],
      client: client,
      clock: () => now,
    );
    expect(client.callCount, 2, reason: 'user B must not reuse user A cache');
    await LearnRepository.fetchDailyArticles(
      userId: 'user-a',
      goals: const ['Better sleep'],
      client: client,
      clock: () => now,
    );
    expect(client.callCount, 2, reason: 'user A cache hit must not re-search');
  });

  test('refresh failure preserves previous valid five', () async {
    final client = _FakeEuropeClient();
    var now = DateTime.utc(2026, 12, 9);
    final first = await LearnRepository.fetchDailyArticles(
      userId: 'user-fail-1',
      goals: const ['Better sleep'],
      client: client,
      clock: () => now,
    );
    client.throwOnSearch = true;
    now = now.add(const Duration(hours: 30));
    final second = await LearnRepository.fetchDailyArticles(
      userId: 'user-fail-1',
      goals: const ['Better sleep'],
      client: client,
      clock: () => now,
    );
    expect(second.length, 5);
    expect(second.map((i) => i.id), first.map((i) => i.id));
  });

  test('concurrent refreshes are single-flight', () async {
    final client = _FakeEuropeClient()..delay = const Duration(milliseconds: 60);
    final now = DateTime.utc(2026, 12, 9);
    final results = await Future.wait([
      for (var i = 0; i < 3; i++)
        LearnRepository.fetchDailyArticles(
          userId: 'user-concurrent-1',
          goals: const ['Build muscle'],
          client: client,
          clock: () => now,
        ),
    ]);
    expect(client.callCount, 1);
    for (final r in results) {
      expect(r.length, 5);
    }
  });

  test('sync fallback always yields exactly five goal-ranked articles', () {
    final items = LearnRepository.getDailyArticlesSync(
      goals: const ['Diabetes & Blood Sugar Control'],
    );
    expect(items.length, 5);
    expect(items.every((i) => i.type == LearnContentType.article), isTrue);
    expect(
      items.first.goalTags.any(
          (t) => t.contains('glucose') || t.contains('diabetes')),
      isTrue,
    );
  });

  test('partial live results are supplemented to exactly five articles', () async {
    final client = _FakeEuropeClient()..validCount = 2;
    final items = await LearnRepository.fetchDailyArticles(
      userId: 'user-partial-1',
      goals: const ['Better sleep'],
      client: client,
      clock: () => DateTime.utc(2026, 12, 9),
    );
    expect(items.length, 5);
    expect(items.every((i) => i.type == LearnContentType.article), isTrue);
    expect(items.every((i) => (i.pmid != null && i.pmid!.isNotEmpty) ||
        (i.doi != null && i.doi!.isNotEmpty)), isTrue);
    expect(items.map((i) => i.id).toSet().length, 5);
  });

  test('backward clock never serves future-dated cache as fresh; failure preserves previous', () async {
    final client = _FakeEuropeClient();
    final t0 = DateTime.utc(2026, 12, 9, 12);
    final first = await LearnRepository.fetchDailyArticles(
      userId: 'user-clock-1',
      goals: const ['Better sleep'],
      client: client,
      clock: () => t0,
    );
    expect(client.callCount, 1);
    // Clock moves backwards: cache timestamp is in the future relative to
    // now, so it must NOT be treated as fresh; a refresh is attempted.
    final earlier = t0.subtract(const Duration(hours: 2));
    await LearnRepository.fetchDailyArticles(
      userId: 'user-clock-1',
      goals: const ['Better sleep'],
      client: client,
      clock: () => earlier,
    );
    expect(client.callCount, 2, reason: 'future-dated cache must not be fresh');
    // Backward clock + network failure preserves the previous valid set.
    client.throwOnSearch = true;
    final preserved = await LearnRepository.fetchDailyArticles(
      userId: 'user-clock-1',
      goals: const ['Better sleep'],
      client: client,
      clock: () => t0.subtract(const Duration(hours: 5)),
    );
    expect(preserved.length, 5);
    expect(preserved.map((i) => i.id), first.map((i) => i.id));
  });

  testWidgets('LearnTodaySection renders five text-first cards, no images', (tester) async {
    final items = LearnRepository.getDailyArticlesSync();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: LearnTodaySection(items: items, onItemTap: (_) {}),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Daily articles'), findsOneWidget);
    expect(find.text('ARTICLE'), findsNWidgets(5));
    expect(find.byType(Image), findsNothing);
    expect(find.text('See all'), findsNothing);
    for (final item in items) {
      expect(find.text(item.title), findsOneWidget);
    }
  });
}
