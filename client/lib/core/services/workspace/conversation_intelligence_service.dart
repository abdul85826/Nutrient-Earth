// ==============================================================================
// Nutrient Earth — Conversation Intelligence Service
// Handles:
// 1. Meaningful automatic conversation titles (deterministic + optional non-blocking AI)
// 2. Deterministic multi-label conversation categorization (zero unnecessary LLM calls)
// 3. Efficient bounded long-term context window construction (summary + relevant
//    older turns + recent turns, strictly respecting configured model context limits)
// ==============================================================================

import 'dart:async';
import 'dart:math';

import '../../domain/ai_gateway/model_provider.dart';
import '../../domain/ai_gateway/model_router.dart';
import '../../domain/orchestration/conversation_topic_classifier.dart';
import '../../domain/workspace/workspace_models.dart';
import '../../../features/chat/domain/chat_message.dart';

class ConversationIntelligenceService {
  ConversationIntelligenceService._();

  static const Set<String> _genericGreetings = {
    'hi',
    'hii',
    'hiii',
    'hello',
    'hey',
    'heyy',
    'hola',
    'namaste',
    'howdy',
    'yo',
    'sup',
    'good morning',
    'good afternoon',
    'good evening',
    'thanks',
    'thank you',
  };

  /// Returns true when the current title is still a generic/provisional placeholder
  /// and safe to auto-upgrade (never overwrites user-edited titles).
  static bool isGenericTitle(String title) {
    final lower = title.trim().toLowerCase().replaceAll(RegExp(r'[^\w\s]'), '').trim();
    if (lower.isEmpty) return true;
    return lower == 'new chat' ||
        lower == 'new conversation' ||
        lower == 'new health dialogue' ||
        lower == 'untitled conversation' ||
        lower == 'health inquiry' ||
        _genericGreetings.contains(lower);
  }

  /// Generates a concise, descriptive title deterministically from the first
  /// substantive user query (zero blocking API calls).
  static String generateDeterministicTitle(String rawQuery) {
    final cleaned = rawQuery.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (cleaned.isEmpty) return 'New Chat';

    final alphaLower = cleaned.toLowerCase().replaceAll(RegExp(r'[^\w\s]'), '').trim();
    if (_genericGreetings.contains(alphaLower)) {
      return 'New Health Dialogue';
    }

    var stripped = cleaned
        .replaceFirst(
          RegExp(
            r'^(can you |could you |please |help me |i want to |tell me |what is the difference between |explain the difference between |what is |what are |how does |how do |how much |explain |compare |research the |research |find current scientific evidence about |find scientific evidence on |search pubmed for )',
            caseSensitive: false,
          ),
          '',
        )
        .replaceAll(RegExp(r'[?!.]+$'), '')
        .trim();

    if (stripped.isEmpty) stripped = cleaned;

    // Normalize "X vs Y" / "X and Y" comparisons nicely
    final vsMatch = RegExp(r'^(.+?)\s+(?:vs\.?|versus|and)\s+(.+)$', caseSensitive: false)
        .firstMatch(stripped);
    if (cleaned.toLowerCase().startsWith('compare ') && vsMatch != null) {
      stripped = 'Comparing ${vsMatch.group(1)!.trim()} & ${vsMatch.group(2)!.trim()}';
    }

    final words = stripped.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    final cappedWords = words.length > 7 ? words.sublist(0, 7) : words;
    final formatted = _toReadableTitleCase(cappedWords.join(' '));
    return formatted.length > 64 ? '${formatted.substring(0, 61)}...' : formatted;
  }

  static String _toReadableTitleCase(String input) {
    const minorWords = {'and', 'or', 'of', 'the', 'for', 'in', 'to', 'with', 'on', 'vs', 'a', 'an'};
    final words = input.split(' ');
    final out = <String>[];
    for (var i = 0; i < words.length; i++) {
      final w = words[i];
      if (w.isEmpty) continue;
      final lower = w.toLowerCase();
      if (w == w.toUpperCase() && w.length <= 5 && RegExp(r'^[A-Z0-9]+$').hasMatch(w)) {
        out.add(w); // Preserve acronyms like BMI, BMR, AQI, AYUSH
      } else if (i > 0 && minorWords.contains(lower)) {
        out.add(lower);
      } else {
        out.add('${lower[0].toUpperCase()}${lower.substring(1)}');
      }
    }
    return out.join(' ');
  }

  /// Optional non-blocking title refinement via existing AIModelRouter.
  /// Never blocks the primary chat response and safely falls back to null on failure.
  static Future<String?> refineTitleAsync({
    required String userQuery,
    required String assistantSummary,
    AIModelRouter? router,
    String? userId,
  }) async {
    if (router == null) return null;
    if (userQuery.trim().length < 8) return null;
    try {
      final excerpt = assistantSummary.replaceAll(RegExp(r'\s+'), ' ').trim();
      final clippedExcerpt = excerpt.length > 260 ? excerpt.substring(0, 260) : excerpt;
      final res = await router
          .routeAndExecute(
            AIModelRequest(
              query: 'User question: "$userQuery"\nAnswer summary: "$clippedExcerpt"',
              taskType: ModelTaskType.generalScientificResearch,
              systemPromptOverride:
                  'Generate ONE concise 2 to 6 word title describing the topic of this conversation. '
                  'Examples: "Ashwagandha and Cortisol", "Understanding Dietary Fibre", '
                  '"Improving Sleep Quality", "Comparing Cooking Oils". '
                  'Output ONLY the plain title text without quotes, markdown, or trailing punctuation.',
            ),
            userId: userId,
          )
          .timeout(const Duration(seconds: 6));

      if (res.hasProviderError || res.isFallback) return null;
      final candidate = res.answerText
          .replaceAll(RegExp(r'^["\*\-\s]+|["\*\.\!\?\s]+$'), '')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      if (candidate.isEmpty ||
          candidate.length > 68 ||
          candidate.contains('\n') ||
          isGenericTitle(candidate)) {
        return null;
      }
      return candidate;
    } catch (_) {
      return null;
    }
  }

  /// Classifies a conversation into 1–3 canonical drawer categories using deterministic
  /// domain heuristics (zero unnecessary LLM calls).
  static List<String> classifyCategories(
    String text, {
    List<String>? existingCategories,
    bool preserveExisting = true,
  }) {
    final lower = text.toLowerCase();
    final matched = <String>{};

    if (RegExp(r'\b(ashwagandha|turmeric|curcumin|ayush|ayurveda|herbal|herb|tulsi|brahmi|giloy|triphala|ginger|cinnamon|chamomile|valerian|ginseng|remedy|remedies)\b')
        .hasMatch(lower)) {
      matched.add(WorkspaceCategory.herbsAndRemedies);
    }
    if (RegExp(r'\b(diet|nutrition|protein|carb|carbohydrate|fat|lipid|fiber|fibre|calorie|calories|vitamin|mineral|iron|calcium|magnesium|zinc|rice|millet|ragi|oats|egg|cooking oil|oil|meal|food|fasting)\b')
        .hasMatch(lower)) {
      matched.add(WorkspaceCategory.dietAndNutrition);
    }
    if (RegExp(r'\b(sleep|insomnia|circadian|melatonin|cortisol|stress|heart rate|hrv|resting heart|spo2|steps|biometric|wearable|health connect|healthkit|recovery)\b')
        .hasMatch(lower)) {
      matched.add(WorkspaceCategory.sleepAndBiometrics);
    }
    if (RegExp(r'\b(exercise|workout|training|strength|cardio|running|walk|muscle|hypertrophy|vo2|mobility|endurance|gym)\b')
        .hasMatch(lower)) {
      matched.add(WorkspaceCategory.exerciseAndFitness);
    }
    if (RegExp(r'\b(diabetes|insulin|hypertension|blood pressure|cholesterol|ldl|thyroid|anemia|disease|symptom|fatigue|inflammation|glucose|glycemic|pcod|pcos|hazard|risk)\b')
        .hasMatch(lower)) {
      matched.add(WorkspaceCategory.healthEducation);
    }
    if (RegExp(r'\b(product|brand|ingredient|label|barcode|supplement|bisglycinate|oxide|citrate|cookware|cast iron|teflon|non-stick|stainless|preservative|sweetener)\b')
        .hasMatch(lower)) {
      matched.add(WorkspaceCategory.productsAndIngredients);
    }
    if (RegExp(r'\b(study|studies|trial|rct|meta-analysis|pubmed|europepmc|openalex|literature|scientific|evidence|research|mechanism|cellular|mitochondria|doi)\b')
        .hasMatch(lower)) {
      matched.add(WorkspaceCategory.researchAndScience);
    }
    if (RegExp(r'\b(aqi|air quality|pm2\.5|pollution|uv|weather|microplastic|heavy metal|lead|mercury|toxin|pesticide|water quality|environment)\b')
        .hasMatch(lower)) {
      matched.add(WorkspaceCategory.environment);
    }
    if (RegExp(r'\b(my |i need|my weight|my height|bmi|bmr|tdee|bloodwork|lab report|doctor visit|briefing|personal health)\b')
        .hasMatch(lower)) {
      matched.add(WorkspaceCategory.personalHealth);
    }

    if (preserveExisting && existingCategories != null) {
      for (final c in existingCategories) {
        if (c != WorkspaceCategory.general && WorkspaceCategory.all.contains(c)) {
          matched.add(c);
        }
      }
    }

    if (matched.isEmpty) {
      return const [WorkspaceCategory.general];
    }

    // Order canonically and keep top 3 most relevant categories
    final ordered = WorkspaceCategory.all.where(matched.contains).take(3).toList();
    return ordered.isEmpty ? const [WorkspaceCategory.general] : ordered;
  }

  /// Builds an efficient, bounded conversation history payload for AI model calls:
  /// 1. Optional compact summary of earlier dialogue (strictly marked as recap, not user profile)
  /// 2. Up to 2 relevant older turns selected by lexical overlap with [currentQuery]
  /// 3. Most recent valid turns within [maxCharsBudget] (~6000 chars)
  /// Preserves original [messages] completely untouched.
  ///
  /// Topic isolation: a self-contained new question with no lexical overlap
  /// with prior turns receives NO history and NO summary, so an earlier
  /// topic (e.g. a cookware recommendation) can never contaminate it.
  /// Genuine follow-ups and same-topic questions keep full windowing.
  static List<Map<String, String>> buildBoundedContextWindow({
    required List<ChatMessage> messages,
    required String currentQuery,
    String? existingSummary,
    int maxRecentMessages = 6,
    int maxCharsBudget = 6000,
  }) {
    final validTurns = messages
        .where((m) =>
            !m.isStreaming &&
            !m.isError &&
            m.text.trim().isNotEmpty &&
            !_isWelcomeSeedMessage(m.text))
        .toList();

    if (validTurns.isEmpty && (existingSummary == null || existingSummary.trim().isEmpty)) {
      return const [];
    }

    final isFollowUp = ConversationTopicClassifier.isGenuineFollowUp(currentQuery);
    final queryKeywords = _extractKeywords(currentQuery);
    bool overlaps(String text) {
      final lower = text.toLowerCase();
      return queryKeywords.any(lower.contains);
    }

    final hasTopicOverlap =
        queryKeywords.isNotEmpty && validTurns.any((m) => overlaps(m.text));
    if (!isFollowUp && !hasTopicOverlap) {
      return const [];
    }
    final summaryOverlaps = existingSummary != null &&
        existingSummary.trim().isNotEmpty &&
        (isFollowUp || overlaps(existingSummary));

    final result = <Map<String, String>>[];
    int remainingChars = maxCharsBudget;

    if (summaryOverlaps) {
      final summaryText = 'Earlier conversation recap: ${existingSummary.trim()}';
      final clipped = summaryText.length > 900 ? summaryText.substring(0, 900) : summaryText;
      result.add({'role': 'assistant', 'content': clipped});
      remainingChars -= clipped.length;
    }

    final recentStart = max(0, validTurns.length - maxRecentMessages);
    final olderTurns = validTurns.sublist(0, recentStart);
    final recentTurns = validTurns.sublist(recentStart);

    // Select up to 2 relevant older turns matching keywords from currentQuery
    // (queryKeywords computed above for topic-isolation gating)
    if (olderTurns.isNotEmpty && queryKeywords.isNotEmpty) {
      final scoredOlder = <({ChatMessage msg, int score})>[];
      for (final msg in olderTurns) {
        final lower = msg.text.toLowerCase();
        var overlap = 0;
        for (final kw in queryKeywords) {
          if (lower.contains(kw)) overlap++;
        }
        if (overlap > 0) {
          scoredOlder.add((msg: msg, score: overlap));
        }
      }
      scoredOlder.sort((a, b) => b.score.compareTo(a.score));
      for (final entry in scoredOlder.take(2)) {
        final clipped = _clipTurn(entry.msg.text, 500);
        if (remainingChars - clipped.length > 1200) {
          result.add({
            'role': entry.msg.isUser ? 'user' : 'assistant',
            'content': clipped,
          });
          remainingChars -= clipped.length;
        }
      }
    }

    // Add recent turns from newest backwards, then reverse into chronological order
    final recentSelected = <Map<String, String>>[];
    for (var i = recentTurns.length - 1; i >= 0; i--) {
      final msg = recentTurns[i];
      final clipped = _clipTurn(msg.text, 1200);
      if (remainingChars - clipped.length < 0 && recentSelected.isNotEmpty) {
        break;
      }
      recentSelected.add({
        'role': msg.isUser ? 'user' : 'assistant',
        'content': clipped,
      });
      remainingChars -= clipped.length;
    }

    result.addAll(recentSelected.reversed);
    return result;
  }

  /// Builds a concise incremental summary for long conversations (> 8 non-seed messages)
  /// so older turns remain searchable in context without resending unbounded histories.
  static String? buildRollingSummaryIfNeeded(List<ChatMessage> messages) {
    final valid = messages
        .where((m) =>
            !m.isStreaming &&
            !m.isError &&
            m.text.trim().isNotEmpty &&
            !_isWelcomeSeedMessage(m.text))
        .toList();
    if (valid.length < 8) return null;

    final earlier = valid.sublist(0, valid.length - 4);
    final topics = <String>[];
    for (final m in earlier.where((m) => m.isUser)) {
      final clean = m.text.replaceAll(RegExp(r'\s+'), ' ').trim();
      if (clean.isNotEmpty) {
        topics.add(clean.length > 80 ? '${clean.substring(0, 77)}...' : clean);
      }
    }
    if (topics.isEmpty) return null;
    final joined = 'User previously explored: ${topics.take(6).join(' | ')}';
    return joined.length > 600 ? '${joined.substring(0, 597)}...' : joined;
  }

  static bool _isWelcomeSeedMessage(String text) {
    return text.contains('I am your Nutrient Earth intelligence assistant') ||
        text.contains('Starting a fresh intelligence dialogue.');
  }

  static Set<String> _extractKeywords(String query) {
    const stopwords = {
      'what', 'when', 'where', 'which', 'with', 'about', 'does', 'have',
      'from', 'that', 'this', 'they', 'their', 'explain', 'compare', 'tell',
    };
    return query
        .toLowerCase()
        .split(RegExp(r'[^a-z0-9]+'))
        .where((w) => w.length >= 4 && !stopwords.contains(w))
        .toSet();
  }

  static String _clipTurn(String text, int maxChars) {
    final clean = text.trim();
    if (clean.length <= maxChars) return clean;
    return '${clean.substring(0, maxChars - 3)}...';
  }
}
