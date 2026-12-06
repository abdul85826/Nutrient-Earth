// ==============================================================================
// Nutrient Earth — Daily Scientific Intelligence Service
// Curates the 5-article goal-matched daily edition with bilingual summaries
// and manages the 60-second dwell time verification state machine.
// ==============================================================================

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../../config/supabase_config.dart';
import '../../domain/research/daily_research_models.dart';

abstract class DailyResearchService {
  Future<DailyResearchEdition> getTodayEdition({
    required String userId,
    DateTime? date,
    List<String> primaryGoals = const [],
    List<String> knownConditions = const [],
  });

  Future<ArticleReadingSession> getArticleReadingSession({
    required String userId,
    required String articleId,
  });

  Future<ArticleReadingSession> recordReadingHeartbeat({
    required String userId,
    required String articleId,
    int dwellDeltaSeconds = 5,
    int audioDeltaSeconds = 0,
    double scrollDepth = 0.0,
  });

  Future<Map<String, dynamic>> getEditionProgress({
    required String userId,
    required String editionId,
  });
}

class SupabaseDailyResearchService implements DailyResearchService {
  final SupabaseClient? _supabase;

  // In-memory cache & deterministic fallback store
  final Map<String, DailyResearchEdition> _editions = {};
  final Map<String, ArticleReadingSession> _readingSessions = {};
  final Set<String> _persistedRemoteArticleIds = {};

  static final RegExp _uuidPattern = RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
  );

  bool _canPersistForUser(String userId) {
    final trimmed = userId.trim();
    if (_supabase == null || !_uuidPattern.hasMatch(trimmed)) return false;
    return _supabase.auth.currentUser?.id == trimmed;
  }

  Future<DailyResearchEdition> _persistEditionToSupabase(DailyResearchEdition edition) async {
    if (!_canPersistForUser(edition.userId)) return edition;
    final dateStr = edition.editionDate.toUtc().toIso8601String().substring(0, 10);
    try {
      await _supabase!.from('daily_research_editions').insert({
        'id': edition.id,
        'user_id': edition.userId,
        'edition_date': dateStr,
        'title': edition.title,
        'subtitle': edition.subtitle,
        'status': edition.status,
      });
    } catch (e) {
      // If another request already inserted today's edition (23505), reuse its canonical rows.
      if (e.toString().contains('23505') || e.toString().toLowerCase().contains('duplicate')) {
        try {
          final existing = await _supabase!
              .from('daily_research_editions')
              .select('*, daily_research_articles(*)')
              .eq('user_id', edition.userId)
              .eq('edition_date', dateStr)
              .maybeSingle();
          if (existing != null) {
            final articlesRaw = existing['daily_research_articles'] as List? ?? [];
            final articles = articlesRaw
                .map((a) => DailyResearchArticle.fromJson(Map<String, dynamic>.from(a as Map)))
                .toList()
              ..sort((a, b) => a.orderIndex.compareTo(b.orderIndex));
            if (articles.isNotEmpty) {
              _persistedRemoteArticleIds.addAll(articles.map((a) => a.id));
              return DailyResearchEdition(
                id: existing['id'] as String,
                userId: edition.userId,
                editionDate: edition.editionDate,
                title: existing['title'] as String? ?? edition.title,
                subtitle: existing['subtitle'] as String? ?? edition.subtitle,
                status: existing['status'] as String? ?? edition.status,
                articles: articles,
                createdAt: existing['created_at'] != null
                    ? DateTime.parse(existing['created_at'] as String)
                    : edition.createdAt,
              );
            }
          }
        } catch (_) {}
      }
      debugPrint('[DailyResearchService] Persist edition error: $e');
      return edition;
    }

    if (edition.articles.isNotEmpty) {
      try {
        final rows = edition.articles
            .map((a) => {
                  'id': a.id,
                  'edition_id': edition.id,
                  'order_index': a.orderIndex,
                  'title': a.title,
                  'summary_en': a.summaryEn,
                  'scientific_takeaway': a.scientificTakeaway,
                  'actionable_recommendation': a.actionableRecommendation,
                  'title_ta': a.titleTa,
                  'summary_ta': a.summaryTa,
                  'scientific_takeaway_ta': a.scientificTakeawayTa,
                  'actionable_recommendation_ta': a.actionableRecommendationTa,
                  'evidence_strength': a.evidenceStrength.dbValue,
                  'citation_reference': a.citationReference,
                  'publication_doi': a.publicationDoi,
                  'matched_goal_category': a.matchedGoalCategory.dbValue,
                  'estimated_reading_seconds': a.estimatedReadingSeconds,
                  'audio_narration_url': a.audioNarrationUrl,
                  'audio_duration_seconds': a.audioDurationSeconds,
                })
            .toList();
        await _supabase.from('daily_research_articles').insert(rows);
        _persistedRemoteArticleIds.addAll(edition.articles.map((a) => a.id));
      } catch (e) {
        debugPrint('[DailyResearchService] Persist articles error: $e');
      }
    }
    return edition;
  }

  Future<bool> _ensureArticlePersistedRemotely(String userId, String articleId) async {
    if (!_canPersistForUser(userId)) return false;
    if (_persistedRemoteArticleIds.contains(articleId)) return true;

    for (final edition in _editions.values) {
      if (edition.userId == userId && edition.articles.any((a) => a.id == articleId)) {
        final persisted = await _persistEditionToSupabase(edition);
        if (_persistedRemoteArticleIds.contains(articleId) ||
            persisted.articles.any((a) => a.id == articleId && _persistedRemoteArticleIds.contains(a.id))) {
          return true;
        }
      }
    }

    try {
      final row = await _supabase!
          .from('daily_research_articles')
          .select('id')
          .eq('id', articleId)
          .maybeSingle();
      if (row != null) {
        _persistedRemoteArticleIds.add(articleId);
        return true;
      }
    } catch (_) {}
    return false;
  }

  SupabaseDailyResearchService({SupabaseClient? supabase})
      : _supabase = supabase ?? (SupabaseConfig.isInitialized ? Supabase.instance.client : null);

  @override
  Future<DailyResearchEdition> getTodayEdition({
    required String userId,
    DateTime? date,
    List<String> primaryGoals = const [],
    List<String> knownConditions = const [],
  }) async {
    final targetDate = (date ?? DateTime.now()).toUtc();
    final dateStr = targetDate.toIso8601String().substring(0, 10);
    var resolvedGoals = List<String>.from(primaryGoals);
    var resolvedConditions = List<String>.from(knownConditions);

    if (_supabase != null && resolvedGoals.isEmpty && userId.trim().isNotEmpty) {
      try {
        final profRow = await _supabase
            .from('profiles')
            .select('primary_goals, known_conditions')
            .eq('user_id', userId)
            .maybeSingle();
        if (profRow != null) {
          resolvedGoals = List<String>.from(profRow['primary_goals'] as List? ?? const []);
          resolvedConditions = List<String>.from(profRow['known_conditions'] as List? ?? const []);
        }
      } catch (_) {}
    }

    final goalSig = '${resolvedGoals.join(',')}|${resolvedConditions.join(',')}'.toLowerCase();
    final cacheKey = '${userId}_${dateStr}_$goalSig';

    if (_editions.containsKey(cacheKey)) {
      return _editions[cacheKey]!;
    }

    if (_supabase != null) {
      try {
        final editionData = await _supabase
            .from('daily_research_editions')
            .select('*, daily_research_articles(*)')
            .eq('user_id', userId)
            .eq('edition_date', dateStr)
            .maybeSingle();

        if (editionData != null) {
          final articlesRaw = editionData['daily_research_articles'] as List? ?? [];
          final articles = articlesRaw
              .map((a) => DailyResearchArticle.fromJson(Map<String, dynamic>.from(a as Map)))
              .toList()
            ..sort((a, b) => a.orderIndex.compareTo(b.orderIndex));

          final edition = DailyResearchEdition(
            id: editionData['id'] as String,
            userId: userId,
            editionDate: targetDate,
            title: editionData['title'] as String? ?? 'Daily Scientific Intelligence',
            subtitle: editionData['subtitle'] as String? ?? 'Evidence-based insights for your biology',
            status: editionData['status'] as String? ?? 'published',
            articles: articles,
            createdAt: DateTime.parse(editionData['created_at'] as String),
          );

          if (articles.isNotEmpty) {
            _persistedRemoteArticleIds.addAll(articles.map((a) => a.id));
          }
          _editions[cacheKey] = edition;
          return edition;
        }
      } catch (e) {
        debugPrint('[DailyResearchService] Supabase fetch today edition error: $e');
      }
    }

    // Generate canonical 5-article goal-matched edition
    final generatedEdition = _generateCanonicalDailyEdition(
      userId: userId,
      editionDate: targetDate,
      primaryGoals: resolvedGoals,
      knownConditions: resolvedConditions,
    );

    final persistedEdition = _canPersistForUser(userId)
        ? await _persistEditionToSupabase(generatedEdition)
        : generatedEdition;

    _editions[cacheKey] = persistedEdition;
    return persistedEdition;
  }

  @override
  Future<ArticleReadingSession> getArticleReadingSession({
    required String userId,
    required String articleId,
  }) async {
    final lookupKey = '${userId}_$articleId';

    if (_canPersistForUser(userId) && _persistedRemoteArticleIds.contains(articleId)) {
      try {
        final data = await _supabase!
            .from('article_reading_sessions')
            .select()
            .eq('user_id', userId)
            .eq('article_id', articleId)
            .maybeSingle();

        if (data != null) {
          final session = ArticleReadingSession.fromJson(data);
          _readingSessions[lookupKey] = session;
          return session;
        }
      } catch (e) {
        debugPrint('[DailyResearchService] Supabase fetch reading session error: $e');
      }
    }

    return _readingSessions[lookupKey] ??
        ArticleReadingSession(
          id: const Uuid().v4(),
          userId: userId,
          articleId: articleId,
          sessionStart: DateTime.now().toUtc(),
          createdAt: DateTime.now().toUtc(),
        );
  }

  @override
  Future<ArticleReadingSession> recordReadingHeartbeat({
    required String userId,
    required String articleId,
    int dwellDeltaSeconds = 5,
    int audioDeltaSeconds = 0,
    double scrollDepth = 0.0,
  }) async {
    final lookupKey = '${userId}_$articleId';
    final now = DateTime.now().toUtc();

    if (await _ensureArticlePersistedRemotely(userId, articleId)) {
      try {
        final res = await _supabase!.rpc('record_reading_telemetry', params: {
          'p_user_id': userId,
          'p_article_id': articleId,
          'p_dwell_delta_seconds': dwellDeltaSeconds,
          'p_audio_delta_seconds': audioDeltaSeconds,
          'p_scroll_depth': scrollDepth,
        });

        if (res != null) {
          final isVerified = res['is_verified_read'] as bool? ?? false;
          final dwell = (res['dwell_time_seconds'] as num? ?? 0).toInt();
          final audio = (res['audio_listen_seconds'] as num? ?? 0).toInt();

          final updated = ArticleReadingSession(
            id: res['session_id'] as String? ?? const Uuid().v4(),
            userId: userId,
            articleId: articleId,
            sessionStart: now,
            sessionEnd: now,
            dwellTimeSeconds: dwell,
            audioListenSeconds: audio,
            scrollDepthPercent: (res['scroll_depth_percent'] as num? ?? 0.0).toDouble(),
            isVerifiedRead: isVerified,
            verifiedAt: isVerified ? now : null,
            createdAt: now,
          );

          _readingSessions[lookupKey] = updated;
          return updated;
        }
      } catch (e) {
        if (e.toString().contains('23503') || e.toString().contains('409')) {
          _persistedRemoteArticleIds.remove(articleId);
        }
        debugPrint('[DailyResearchService] Supabase telemetry RPC error: $e');
      }
    }

    // Local deterministic state machine update
    final current = _readingSessions[lookupKey] ??
        ArticleReadingSession(
          id: const Uuid().v4(),
          userId: userId,
          articleId: articleId,
          sessionStart: now,
          createdAt: now,
        );

    final newDwell = current.dwellTimeSeconds + dwellDeltaSeconds;
    final newAudio = current.audioListenSeconds + audioDeltaSeconds;
    final newScroll = scrollDepth > current.scrollDepthPercent ? scrollDepth : current.scrollDepthPercent;

    final shouldVerify = current.isVerifiedRead || newDwell >= 60 || newAudio >= 60;

    final updated = ArticleReadingSession(
      id: current.id,
      userId: userId,
      articleId: articleId,
      sessionStart: current.sessionStart,
      sessionEnd: now,
      dwellTimeSeconds: newDwell,
      audioListenSeconds: newAudio,
      scrollDepthPercent: newScroll,
      isVerifiedRead: shouldVerify,
      verifiedAt: shouldVerify ? (current.verifiedAt ?? now) : null,
      createdAt: current.createdAt,
    );

    _readingSessions[lookupKey] = updated;
    return updated;
  }

  @override
  Future<Map<String, dynamic>> getEditionProgress({
    required String userId,
    required String editionId,
  }) async {
    final edition = _editions.values.cast<DailyResearchEdition?>().firstWhere(
      (e) => e != null && e.id == editionId,
      orElse: () => null,
    );

    if (edition == null) {
      return {'totalArticles': 5, 'verifiedCount': 0, 'isComplete': false};
    }

    int verifiedCount = 0;
    int inProgressCount = 0;

    for (final article in edition.articles) {
      final session = await getArticleReadingSession(userId: userId, articleId: article.id);
      if (session.isVerifiedRead) {
        verifiedCount++;
      } else if (session.dwellTimeSeconds > 0) {
        inProgressCount++;
      }
    }

    return {
      'totalArticles': edition.articles.length,
      'verifiedCount': verifiedCount,
      'inProgressCount': inProgressCount,
      'isComplete': verifiedCount >= edition.articles.length,
      'completionPercentage': edition.articles.isEmpty ? 0.0 : (verifiedCount / edition.articles.length) * 100,
    };
  }

  /// Generates a 5-article goal-matched edition with verified peer-reviewed DOIs,
  /// bilingual English & Tamil summaries, and actionable biological guidance.
  DailyResearchEdition _generateCanonicalDailyEdition({
    required String userId,
    required DateTime editionDate,
    List<String> primaryGoals = const [],
    List<String> knownConditions = const [],
  }) {
    final editionId = const Uuid().v4();
    final goalCorpus = '${primaryGoals.join(' ')} ${knownConditions.join(' ')}'.toLowerCase();

    final pool = <({DailyResearchArticle article, List<String> tags})>[
      (
        tags: ['diabetes', 'prediabetes', 'glucose', 'blood sugar', 'glycemic', 'walking', 'metabolic'],
        article: DailyResearchArticle(
          id: const Uuid().v4(),
          editionId: editionId,
          orderIndex: 1,
          title: 'Postprandial Walking Attenuates Meal-Induced Glucose Spikes',
          summaryEn:
              'Controlled crossover testing shows light-to-moderate walking started promptly after carbohydrate-containing meals improves 2-hour postprandial glucose excursion compared to prolonged sitting.',
          scientificTakeaway:
              'Contraction-mediated GLUT4 translocation draws plasma glucose into skeletal muscle fibers without requiring a proportional insulin surge.',
          actionableRecommendation:
              'Take a relaxed 10 to 15 minute walk shortly after breakfast, lunch, or dinner.',
          titleTa: 'உணவுக்குப் பின் நடைப்பயிற்சி மற்றும் இரத்த சர்க்கரை கட்டுப்பாடு',
          summaryTa:
              'உணவு உண்ட உடனே மிதமான நடைப்பயிற்சி மேற்கொள்வது இரத்தத்தில் திடீரென சர்க்கரை அளவு உயர்வதைத் தடுக்கிறது.',
          scientificTakeawayTa:
              'நடைப்பயிற்சியால் தசைகள் இன்சுலின் துணையின்றியே இரத்தச் சர்க்கரையை ஆற்றலாகப் பயன்படுத்தத் தொடங்குகின்றன.',
          actionableRecommendationTa:
              'மதியம் அல்லது இரவு உணவுக்குப் பிறகு 10 முதல் 15 நிமிடங்கள் மெதுவாக நடைப்பயிற்சி செய்யுங்கள்.',
          evidenceStrength: EvidenceStrength.randomizedControlledTrial,
          citationReference: 'Nutrients. 2022;14(5):1080. PMID: 35268055 • DOI: 10.3390/nu14051080',
          publicationDoi: '10.3390/nu14051080',
          matchedGoalCategory: GoalCategory.metabolicHealth,
          estimatedReadingSeconds: 90,
          createdAt: editionDate,
        ),
      ),
      (
        tags: ['diabetes', 'prediabetes', 'glucose', 'blood sugar', 'fiber', 'diet', 'glycemic'],
        article: DailyResearchArticle(
          id: const Uuid().v4(),
          editionId: editionId,
          orderIndex: 2,
          title: 'Dietary Fiber Intake & Glycemic Control in Type 2 Diabetes',
          summaryEn:
              'Registry evidence demonstrates higher daily total dietary fiber is associated with healthier HbA1c, fasting glycemia, blood lipid profiles, and lower cardiometabolic stress markers.',
          scientificTakeaway:
              'Soluble and insoluble fibers slow gastric emptying and attenuate post-meal glucose absorption across small-intestinal villi.',
          actionableRecommendation:
              'Include non-starchy vegetables, soaked pulses, chia/flax, or barley alongside carbohydrate meals.',
          titleTa: 'நார்ச்சத்து உணவும் நீரிழிவு சர்க்கரை கட்டுப்பாடும்',
          summaryTa:
              'உணவில் போதிய நார்ச்சத்து சேர்த்துக் கொள்வது நீரிழிவு மேலாண்மையிலும் HbA1c அளவைச் சீராக வைக்கவும் உதவுகிறது.',
          scientificTakeawayTa:
              'நார்ச்சத்து உணவு செரிமான வேகத்தைக் குறைத்து சர்க்கரை இரத்தத்தில் மெதுவாகக் கலக்க உதவுகிறது.',
          actionableRecommendationTa:
              'உணவுடன் கீரை, காய்கறிகள், பயறு வகைகள் அல்லது முழு தானியங்களைச் சேர்த்து உண்ணுங்கள்.',
          evidenceStrength: EvidenceStrength.cohortStudy,
          citationReference: 'Nutr J. 2013;12:159. PMID: 24330576 • DOI: 10.1186/1475-2891-12-159',
          publicationDoi: '10.1186/1475-2891-12-159',
          matchedGoalCategory: GoalCategory.metabolicHealth,
          estimatedReadingSeconds: 95,
          createdAt: editionDate,
        ),
      ),
      (
        tags: ['circadian', 'sleep', 'diabetes', 'glucose', 'fasting', 'energy', 'meal timing'],
        article: DailyResearchArticle(
          id: const Uuid().v4(),
          editionId: editionId,
          orderIndex: 3,
          title: 'Early Time-Restricted Eating, 24-Hour Glucose & Circadian Markers',
          summaryEn:
              'Aligning food intake earlier in the biological day improved 24-hour continuous glucose averages and altered diurnal expression of circadian clock and cellular repair genes in human trial participants.',
          scientificTakeaway:
              'Beta-cell responsiveness and peripheral insulin sensitivity follow circadian oscillations peaking earlier in daylight hours.',
          actionableRecommendation:
              'Shift heavier balanced meals toward daytime hours and finish dinner well before sleep.',
          titleTa: 'நேரக் கட்டுப்பாட்டு உணவும் உயிரியல் கடிகார சர்க்கரை சமநிலையும்',
          summaryTa:
              'பகல் நேரத்தில் உணவை முடித்து இரவில் விரைவாக உணவு உண்பதை நிறுத்துவது 24 மணி நேர சர்க்கரை அளவைச் சீராக்குகிறது.',
          scientificTakeawayTa:
              'உடலின் இன்சுலின் உணர்திறன் பகல் பொழுதில் இயற்கையாகவே அதிகமாக இருப்பதை ஆய்வுகள் உறுதி செய்கின்றன.',
          actionableRecommendationTa:
              'இரவு உணவைத் தூங்குவதற்கு 3 மணி நேரத்திற்கு முன்பாக எளிய அளவில் முடித்துக் கொள்ளுங்கள்.',
          evidenceStrength: EvidenceStrength.randomizedControlledTrial,
          citationReference: 'Nutrients. 2019;11(6):1234. PMID: 31151228 • DOI: 10.3390/nu11061234',
          publicationDoi: '10.3390/nu11061234',
          matchedGoalCategory: GoalCategory.circadianSleep,
          estimatedReadingSeconds: 90,
          createdAt: editionDate,
        ),
      ),
      (
        tags: ['gut', 'digestion', 'microbiome', 'fiber', 'wellness', 'bloating'],
        article: DailyResearchArticle(
          id: const Uuid().v4(),
          editionId: editionId,
          orderIndex: 4,
          title: 'Dietary Shifts Rapidly & Reproducibly Alter the Human Gut Microbiome',
          summaryEn:
              'Human intervention cohorts show that short-term shifts between plant-rich and animal-rich dietary patterns measurably remodel gut bacterial composition and microbial metabolite output within days.',
          scientificTakeaway:
              'Microbial community gene expression adapts rapidly to macronutrient and fermentable substrate availability.',
          actionableRecommendation:
              'Maintain steady daily variety across fibrous vegetables, legumes, nuts, and whole grains.',
          titleTa: 'உணவு மாற்றமும் குடல் நுண்ணுயிர் சமநிலையும்',
          summaryTa:
              'நாம் உண்ணும் உணவில் ஏற்படும் மாற்றங்கள் சில நாட்களிலேயே குடலில் வாழும் நன்மை செய்யும் பாக்டீரியாக்களை மாற்றியமைக்கின்றன.',
          scientificTakeawayTa:
              'தாவர நார்ச்சத்து உணவுகள் குடல் ஆரோக்கியத்தையும் செரிமானத்தையும் விரைவாக மேம்படுத்துகின்றன.',
          actionableRecommendationTa:
              'ஒவ்வொரு நாளும் பல்வேறு காய்கறிகள், பயறு மற்றும் முழு உணவுகளைச் சமச்சீராகச் சேர்த்துக்கொள்ளுங்கள்.',
          evidenceStrength: EvidenceStrength.randomizedControlledTrial,
          citationReference: 'Nature. 2014;505(7484):559-563. PMID: 24336217 • DOI: 10.1038/nature12820',
          publicationDoi: '10.1038/nature12820',
          matchedGoalCategory: GoalCategory.gutMicrobiome,
          estimatedReadingSeconds: 100,
          createdAt: editionDate,
        ),
      ),
      (
        tags: ['diabetes', 'glucose', 'lipid', 'metabolic', 'sitting', 'muscle'],
        article: DailyResearchArticle(
          id: const Uuid().v4(),
          editionId: editionId,
          orderIndex: 5,
          title: 'Postprandial Soleus Muscle Contraction for Glucose Clearance',
          summaryEn:
              'The soleus muscle possesses a high proportion of slow-twitch oxidative fibers that consume systemic plasma glucose with minimal glycogen fatigue during sustained seated contractions.',
          scientificTakeaway:
              'Supervised iScience metabolic testing demonstrated marked attenuation of postprandial glucose excursions and hyperinsulinemic responses.',
          actionableRecommendation:
              'Perform rhythmic seated calf raises (soleus pushups) for 5-10 minutes while seated after meals.',
          titleTa: 'உணவுக்குப் பின் கணுக்கால் இயக்கம் மற்றும் சர்க்கரை கட்டுப்பாடு',
          summaryTa:
              'கால் கெண்டை தசை (Soleus) இயக்கமானது இரத்தத்தில் உள்ள சர்க்கரையைத் தசைகளுக்குள் உறிஞ்சி எரிக்க உதவுகிறது.',
          scientificTakeawayTa:
              'உணவுக்குப் பின் அமர்ந்தவாறே கணுக்கால் தூக்கும் பயிற்சி செய்வது இரத்த சர்க்கரை ஏற்றத்தைக் குறைக்கிறது.',
          actionableRecommendationTa:
              'மதிய உணவுக்குப் பின் நாற்காலியில் அமர்ந்தபடி குதிகால்களை மேலே தூக்கி இறக்கும் எளிய பயிற்சியைச் செய்யுங்கள்.',
          evidenceStrength: EvidenceStrength.randomizedControlledTrial,
          citationReference: 'iScience. 2022;25(9):104869. PMID: 36034224 • DOI: 10.1016/j.isci.2022.104869',
          publicationDoi: '10.1016/j.isci.2022.104869',
          matchedGoalCategory: GoalCategory.metabolicHealth,
          estimatedReadingSeconds: 85,
          createdAt: editionDate,
        ),
      ),
      (
        tags: ['sleep', 'insomnia', 'magnesium', 'recovery', 'rest'],
        article: DailyResearchArticle(
          id: const Uuid().v4(),
          editionId: editionId,
          orderIndex: 6,
          title: 'Oral Magnesium Supplementation & Insomnia Latency Meta-Analysis',
          summaryEn:
              'Systematic evaluation of randomized placebo-controlled trials indicates oral magnesium reduced sleep onset latency modestly compared with placebo in older adults with sleep complaints.',
          scientificTakeaway:
              'Magnesium acts as a physiologic NMDA antagonist and GABAergic cofactor supporting nocturnal nervous-system down-regulation.',
          actionableRecommendation:
              'Prioritize magnesium-rich evening foods (pumpkin seeds, almonds, spinach) or consult clinicians before supplementing.',
          titleTa: 'மக்னீசியம் மற்றும் ஆழ்ந்த உறக்க ஆய்வு முடிவுகள்',
          summaryTa:
              'மக்னீசியம் சத்து நரம்பு மண்டலத்தை அமைதிப்படுத்தி இரவில் தூக்கம் வருவதற்கான நேரத்தைக் குறைக்க உதவுகிறது.',
          scientificTakeawayTa:
              'பூசணி விதைகள், பாதாம் மற்றும் கீரை வகைகளில் இயற்கையான மக்னீசியம் நிறைந்துள்ளது.',
          actionableRecommendationTa:
              'இரவு உணவில் கீரை அல்லது சிறிதளவு விதை உணவுகளைச் சேர்ப்பது உறக்கத்திற்கு உதவும்.',
          evidenceStrength: EvidenceStrength.metaAnalysis,
          citationReference: 'BMC Complement Med Ther. 2021;21(1):125. PMID: 33865376 • DOI: 10.1186/s12906-021-03297-z',
          publicationDoi: '10.1186/s12906-021-03297-z',
          matchedGoalCategory: GoalCategory.circadianSleep,
          estimatedReadingSeconds: 85,
          createdAt: editionDate,
        ),
      ),
      (
        tags: ['stress', 'anxiety', 'breathwork', 'focus', 'hrv', 'sleep'],
        article: DailyResearchArticle(
          id: const Uuid().v4(),
          editionId: editionId,
          orderIndex: 7,
          title: 'Physiological Sighing for Acute Vagal Autonomic Regulation',
          summaryEn:
              'Two consecutive nasal inhalations followed by an extended oral exhalation recruit alveoli and shift sympathovagal balance toward parasympathetic calm.',
          scientificTakeaway:
              'Controlled trial evidence showed 5 minutes of daily cyclic sighing improved mood and lowered resting respiratory rate more strongly than mindfulness alone.',
          actionableRecommendation:
              'Practice 3 cycles of double-inhale followed by slow exhale during mid-day stress.',
          titleTa: 'மூச்சுப் பயிற்சியின் மூலம் மன அழுத்தத்தைக் குறைக்கும் நரம்பியல் முறை',
          summaryTa:
              'இரண்டு முறை மூக்கை இழுத்து மெதுவாக வாயால் மூச்சை வெளிவிடுவது உடலின் நரம்பு மண்டலத்தை உடனடியாக அமைதிப்படுத்துகிறது.',
          scientificTakeawayTa:
              'தினமும் 5 நிமிடங்கள் இந்த முறையைப் பயிற்சி செய்வது சுவாச வேகத்தையும் மன அழுத்தத்தையும் சமன் செய்கிறது.',
          actionableRecommendationTa:
              'மன அழுத்தம் ஏற்படும் போது 3 முறை தொடர்ச்சியாக இந்த மூச்சுப் பயிற்சியைச் செய்யுங்கள்.',
          evidenceStrength: EvidenceStrength.randomizedControlledTrial,
          citationReference: 'Cell Rep Med. 2023;4(1):100895. PMID: 36630953 • DOI: 10.1016/j.xcrm.2022.100895',
          publicationDoi: '10.1016/j.xcrm.2022.100895',
          matchedGoalCategory: GoalCategory.stressReduction,
          estimatedReadingSeconds: 90,
          createdAt: editionDate,
        ),
      ),
      (
        tags: ['longevity', 'fasting', 'cellular', 'aging', 'autophagy'],
        article: DailyResearchArticle(
          id: const Uuid().v4(),
          editionId: editionId,
          orderIndex: 8,
          title: 'Spermidine Mediates Fasting-Associated Autophagy & Longevity Signaling',
          summaryEn:
              'Research demonstrates spermidine availability acts as an essential metabolic signal linking periodic nutrient restriction to conserved cellular autophagy pathways.',
          scientificTakeaway:
              'Dietary polyamines (found in mushrooms, legumes, and whole wheat germ) complement healthy meal-spacing habits.',
          actionableRecommendation:
              'Include culinary mushrooms, fermented legumes, or soaked lentils in weekly meals.',
          titleTa: 'செல்லுலார் புத்துணர்ச்சி மற்றும் ஆட்டோஃபேஜி ஆராய்ச்சி',
          summaryTa:
              'உணவில் உள்ள இயற்கையான ஸ்பெர்மிடின் சத்து செல்கள் தன்னைத்தானே புதுப்பித்துக் கொள்ளும் ஆட்டோஃபேஜி செயலுக்கு உதவுகிறது.',
          scientificTakeawayTa:
              'காளான், பயறு வகைகள் மற்றும் நொதித்த உணவுகள் செல்லுலார் ஆரோக்கியத்திற்குத் துணை நிற்கின்றன.',
          actionableRecommendationTa:
              'உங்கள் வாராந்திர உணவில் காளான், பயறு வகைகள் மற்றும் நொதித்த இயற்கை உணவுகளைச் சேர்த்துக் கொள்ளுங்கள்.',
          evidenceStrength: EvidenceStrength.cohortStudy,
          citationReference: 'Nat Cell Biol. 2024;26(9):1539-1551. PMID: 39117797 • DOI: 10.1038/s41556-024-01468-x',
          publicationDoi: '10.1038/s41556-024-01468-x',
          matchedGoalCategory: GoalCategory.cellularLongevity,
          estimatedReadingSeconds: 95,
          createdAt: editionDate,
        ),
      ),
      (
        tags: ['muscle', 'strength', 'protein', 'fitness', 'exercise', 'weight'],
        article: DailyResearchArticle(
          id: const Uuid().v4(),
          editionId: editionId,
          orderIndex: 9,
          title: 'Protein Intake & Resistance Training Lean Mass Meta-Analysis',
          summaryEn:
              'Systematic meta-regression across resistance-trained adults established significant fat-free mass and strength gains up to ~1.6 g/kg/day of total protein intake.',
          scientificTakeaway:
              'Pairing progressive mechanical loading with distributed meal protein maximizes muscle protein synthesis.',
          actionableRecommendation:
              'Distribute 25-35g of high-quality protein across main meals on resistance training days.',
          titleTa: 'தசை வலிமை மற்றும் புரத அளவு பற்றிய அறிவியல் ஆய்வு',
          summaryTa:
              'வலிமைப் பயிற்சியுடன் சமச்சீரான புரத உணவு உட்கொள்வது தசை வளர்ச்சியையும் உடல் வலிமையையும் மேம்படுத்துகிறது.',
          scientificTakeawayTa:
              'ஒவ்வொரு உணவிலும் போதிய புரதத்தைச் சேர்ப்பது தசை மீட்புக்கு (Recovery) உதவுகிறது.',
          actionableRecommendationTa:
              'தினசரி உணவுகளில் பருப்பு, பன்னீர், தயிர், முட்டை அல்லது மீன் போன்ற புரத உணவுகளைச் சமமாகப் பகிர்ந்து கொள்ளுங்கள்.',
          evidenceStrength: EvidenceStrength.metaAnalysis,
          citationReference: 'Br J Sports Med. 2018;52(6):376-384. PMID: 28698222 • DOI: 10.1136/bjsports-2017-097608',
          publicationDoi: '10.1136/bjsports-2017-097608',
          matchedGoalCategory: GoalCategory.musculoskeletalStrength,
          estimatedReadingSeconds: 90,
          createdAt: editionDate,
        ),
      ),
    ];

    final scored = pool.asMap().entries.map((entry) {
      final entryVal = entry.value;
      var score = 0;
      if (goalCorpus.trim().isNotEmpty) {
        for (final tag in entryVal.tags) {
          if (goalCorpus.contains(tag)) score += 10;
        }
      }
      return (article: entryVal.article, score: score, idx: entry.key);
    }).toList();

    if (goalCorpus.trim().isNotEmpty) {
      scored.sort((a, b) {
        final cmp = b.score.compareTo(a.score);
        return cmp != 0 ? cmp : a.idx.compareTo(b.idx);
      });
    }

    final top5 = scored.take(5).toList();
    final articles = <DailyResearchArticle>[];
    for (int i = 0; i < top5.length; i++) {
      final a = top5[i].article;
      articles.add(
        DailyResearchArticle(
          id: a.id,
          editionId: a.editionId,
          orderIndex: i + 1,
          title: a.title,
          summaryEn: a.summaryEn,
          scientificTakeaway: a.scientificTakeaway,
          actionableRecommendation: a.actionableRecommendation,
          titleTa: a.titleTa,
          summaryTa: a.summaryTa,
          scientificTakeawayTa: a.scientificTakeawayTa,
          actionableRecommendationTa: a.actionableRecommendationTa,
          evidenceStrength: a.evidenceStrength,
          citationReference: a.citationReference,
          publicationDoi: a.publicationDoi,
          matchedGoalCategory: a.matchedGoalCategory,
          estimatedReadingSeconds: a.estimatedReadingSeconds,
          createdAt: a.createdAt,
        ),
      );
    }

    return DailyResearchEdition(
      id: editionId,
      userId: userId,
      editionDate: editionDate,
      title: 'Daily Scientific Intelligence',
      subtitle: primaryGoals.isNotEmpty
          ? '5 Peer-Reviewed Insights for ${primaryGoals.first}'
          : '5 Peer-Reviewed Insights for Cellular Optimization',
      status: 'published',
      articles: articles,
      createdAt: editionDate,
    );
  }
}

final dailyResearchServiceProvider = Provider<DailyResearchService>((ref) {
  return SupabaseDailyResearchService();
});

final todayResearchEditionProvider = FutureProvider.family<DailyResearchEdition, String>((ref, userId) async {
  final service = ref.watch(dailyResearchServiceProvider);
  return service.getTodayEdition(userId: userId);
});

final todayResearchEditionWithContextProvider = FutureProvider.family<
    DailyResearchEdition,
    ({String userId, List<String> primaryGoals, List<String> knownConditions})>(
  (ref, arg) async {
    final service = ref.watch(dailyResearchServiceProvider);
    return service.getTodayEdition(
      userId: arg.userId,
      primaryGoals: arg.primaryGoals,
      knownConditions: arg.knownConditions,
    );
  },
);

final articleReadingSessionProvider =
    FutureProvider.family<ArticleReadingSession, ({String userId, String articleId})>((ref, arg) async {
  final service = ref.watch(dailyResearchServiceProvider);
  return service.getArticleReadingSession(userId: arg.userId, articleId: arg.articleId);
});
