// ==============================================================================
// Regression: Search & Conversation Context Contamination
// Scenario: "Hi" -> select PTFE/non-stick recommendation -> unrelated
// questions ("What is vitamin D?", "How does sleep affect recovery?") must
// NOT receive cookware answers, while genuine follow-ups
// ("What about its long-term safety?") retain cookware context.
// Verifies actual backend request context (captured AIModelRequest query +
// history), not just UI text.
// ==============================================================================

import 'package:flutter_test/flutter_test.dart';
import 'package:nutrient_earth_client/core/domain/ai_gateway/model_provider.dart';
import 'package:nutrient_earth_client/core/domain/ai_gateway/model_router.dart';
import 'package:nutrient_earth_client/core/domain/input_gateway/universal_input_descriptor.dart';
import 'package:nutrient_earth_client/core/domain/orchestration/adaptive_execution_planner.dart';
import 'package:nutrient_earth_client/core/domain/orchestration/conversation_topic_classifier.dart';
import 'package:nutrient_earth_client/core/services/search/query_decomposition_service.dart';
import 'package:nutrient_earth_client/core/services/search/universal_intelligence_search_engine.dart';
import 'package:nutrient_earth_client/core/services/workspace/conversation_intelligence_service.dart';
import 'package:nutrient_earth_client/features/chat/domain/chat_message.dart';

class _CapturingRouter extends AIModelRouter {
  final List<AIModelRequest> requests = [];

  @override
  Future<AIModelResponse> routeAndExecute(
    AIModelRequest request, {
    String? userId,
  }) async {
    requests.add(request);
    return AIModelResponse(
      answerText: 'Captured answer about: ${request.query}',
      providerId: 'fake-router',
      modelName: 'fake-model',
      latencyMs: 1,
    );
  }
}

ChatMessage _msg(String text, {required bool isUser}) => ChatMessage(
      id: 'm-${text.hashCode}',
      conversationId: 'c1',
      role: isUser ? ChatRole.user : ChatRole.assistant,
      text: text,
      timestamp: DateTime(2026, 1, 1),
    );

void main() {
  group('ConversationTopicClassifier', () {
    test('standalone questions are never follow-ups', () {
      for (final q in [
        'Hi',
        'What is vitamin D?',
        'How does sleep affect recovery?',
        'How much protein is in eggs?',
        'What about protein?',
        'Should I take magnesium?',
        'Compare cast iron vs teflon',
        'Is PTFE non-stick cookware safe?',
      ]) {
        expect(ConversationTopicClassifier.isGenuineFollowUp(q), isFalse,
            reason: q);
      }
    });

    test('rapid topic switching and ambiguous elliptical questions classify correctly', () {
      // Rapid switching: each standalone names its own subject.
      for (final q in [
        'What is vitamin D?',
        'How does sleep affect recovery?',
        'What about protein for breakfast?',
        'How much iron is in spinach?',
        'Should I drink coffee before training?',
      ]) {
        expect(ConversationTopicClassifier.isGenuineFollowUp(q), isFalse,
            reason: q);
      }
      // Ambiguous-looking but subject-free continuations stay follow-ups.
      for (final q in [
        'What about that?',
        'Tell me about it',
        'And its risks?',
        'How about this one?',
      ]) {
        expect(ConversationTopicClassifier.isGenuineFollowUp(q), isTrue,
            reason: q);
      }
      // Named-topic "what about X" is a new standalone subtopic.
      expect(ConversationTopicClassifier.isGenuineFollowUp('What about dinner?'),
          isFalse);
    });

    test('genuine anaphoric/elliptical follow-ups are detected', () {
      for (final q in [
        'What about its long-term safety?',
        'Is it safe?',
        'Why?',
        'How do I take it?',
        'What are its side effects?',
        'Which one is safer?',
        'Tell me more',
        'How much should I take?',
        'And for breakfast?',
      ]) {
        expect(ConversationTopicClassifier.isGenuineFollowUp(q), isTrue,
            reason: q);
      }
    });
  });

  group('QueryDecompositionService topic isolation', () {
    test('"What is vitamin D?" after teflon turn is not rewritten', () {
      final d = QueryDecompositionService.decompose(
        query: 'What is vitamin D?',
        priorTurnQuery: 'Is teflon non-stick cookware safe?',
        priorReferencedEntity: 'teflon',
      );
      expect(d.normalizedQuery, equals('What is vitamin D?'));
      expect(d.primaryEntity, equals('vitamin d'));
      expect(d.normalizedQuery.toLowerCase(), isNot(contains('teflon')));
    });

    test('"How does sleep affect recovery?" after teflon turn keeps no entity', () {
      final d = QueryDecompositionService.decompose(
        query: 'How does sleep affect recovery?',
        priorTurnQuery: 'Is teflon non-stick cookware safe?',
        priorReferencedEntity: 'teflon',
      );
      expect(d.normalizedQuery, equals('How does sleep affect recovery?'));
      expect(d.primaryEntity, isNull);
    });

    test('genuine follow-up receives prior entity', () {
      final d = QueryDecompositionService.decompose(
        query: 'What about its long-term safety?',
        priorTurnQuery: 'Is teflon non-stick cookware safe?',
        priorReferencedEntity: 'teflon',
      );
      expect(d.normalizedQuery.toLowerCase(), contains('teflon'));
    });

    test('anaphoric dosage follow-up still resolves (existing contract)', () {
      final d = QueryDecompositionService.decompose(
        query: 'how much should I take?',
        priorReferencedEntity: 'ashwagandha',
      );
      expect(d.subQuestions.first.queryText, contains('ashwagandha'));
    });
  });

  group('AdaptiveExecutionPlanner topic isolation', () {
    test('standalone how-question does not inherit prior entity', () {
      final plan = AdaptiveExecutionPlanner.createPlan(
        query: 'How does sleep affect recovery?',
        priorTurnQuery: 'compare cast iron vs teflon',
        priorReferencedEntity: 'teflon',
      );
      expect(plan.understanding.isFollowUp, isFalse);
      expect(plan.understanding.resolvedQuery.toLowerCase(),
          isNot(contains('teflon')));
    });

    test('bare "why?" remains a follow-up', () {
      final plan = AdaptiveExecutionPlanner.createPlan(
        query: 'why?',
        priorTurnQuery: 'compare cast iron vs teflon',
        priorReferencedEntity: 'cast iron cookware',
      );
      expect(plan.understanding.isFollowUp, isTrue);
      expect(plan.understanding.resolvedQuery, contains('cast iron cookware'));
    });
  });

  group('Chat bounded history window topic isolation', () {
    final history = [
      _msg('Is teflon non-stick cookware safe?', isUser: true),
      _msg('PTFE coatings are generally permitted below 260°C.', isUser: false),
    ];

    test('standalone vitamin D question gets empty history and no summary', () {
      final bounded = ConversationIntelligenceService.buildBoundedContextWindow(
        messages: history,
        currentQuery: 'What is vitamin D?',
        existingSummary: 'User previously explored: teflon cookware safety',
      );
      expect(bounded, isEmpty);
    });

    test('standalone sleep question gets empty history', () {
      final bounded = ConversationIntelligenceService.buildBoundedContextWindow(
        messages: history,
        currentQuery: 'How does sleep affect recovery?',
        existingSummary: 'User previously explored: teflon cookware safety',
      );
      expect(bounded, isEmpty);
    });

    test('genuine cookware follow-up retains history', () {
      final bounded = ConversationIntelligenceService.buildBoundedContextWindow(
        messages: history,
        currentQuery: 'What about its long-term safety?',
        existingSummary: 'User previously explored: teflon cookware safety',
      );
      expect(bounded, isNotEmpty);
      expect(
        bounded.any((m) => (m['content'] ?? '').toLowerCase().contains('teflon')),
        isTrue,
      );
    });

    test('new conversation (welcome seed only) yields empty history', () {
      final bounded = ConversationIntelligenceService.buildBoundedContextWindow(
        messages: [
          _msg('Hello there. Starting a fresh intelligence dialogue.', isUser: false),
        ],
        currentQuery: 'What is vitamin D?',
      );
      expect(bounded, isEmpty);
    });
  });

  group('Search engine backend request context (captured AIModelRequest)', () {
    test('cookware -> standalone questions stay clean; cookware follow-up retains topic', () async {
      final router = _CapturingRouter();
      final engine = DefaultUniversalIntelligenceSearchEngine(modelRouter: router);

      // 1. Greeting
      final hi = await engine.executeSearch(
        inputDescriptor: UniversalInputDescriptor.fromText('Hi'),
        conversationSessionId: 'sess-topic-1',
      );
      // Greeting may be answered by the conversational greeter or routed
      // through the (captured) model — either way it is a natural greeting
      // with no prior-topic content.
      final hiProbe = router.requests.isNotEmpty
          ? router.requests.last.query
          : hi.heroAnswer;
      expect(
        hi.heroAnswer.toLowerCase().contains('hello') ||
            hiProbe.trim().toLowerCase() == 'hi',
        isTrue,
        reason: 'greeting answered conversationally: ${hi.heroAnswer}',
      );

      // 2. Recommendation selection: PTFE/non-stick cookware question.
      await engine.executeSearch(
        inputDescriptor: UniversalInputDescriptor.fromText(
            'Is PTFE non-stick cookware (teflon) safe to use every day?'),
        conversationSessionId: 'sess-topic-1',
      );

      // 3. Independent question: vitamin D.
      router.requests.clear();
      final vitD = await engine.executeSearch(
        inputDescriptor: UniversalInputDescriptor.fromText('What is vitamin D?'),
        conversationSessionId: 'sess-topic-1',
      );
      final vitDProbe = router.requests.isNotEmpty
          ? router.requests.last.query
          : '${vitD.heroAnswer} ${vitD.detailedExplanation}';
      expect(vitDProbe.toLowerCase(), isNot(contains('teflon')));
      expect(vitDProbe.toLowerCase(), isNot(contains('ptfe')));
      if (router.requests.isNotEmpty) {
        expect(router.requests.last.conversationHistory, isEmpty);
      }

      // 4. Independent question: sleep & recovery.
      router.requests.clear();
      final sleep = await engine.executeSearch(
        inputDescriptor:
            UniversalInputDescriptor.fromText('How does sleep affect recovery?'),
        conversationSessionId: 'sess-topic-1',
      );
      final sleepProbe = router.requests.isNotEmpty
          ? router.requests.last.query
          : '${sleep.heroAnswer} ${sleep.detailedExplanation}';
      expect(sleepProbe.toLowerCase(), isNot(contains('teflon')));
      expect(sleepProbe.toLowerCase(), isNot(contains('cookware')));
      if (router.requests.isNotEmpty) {
        expect(router.requests.last.conversationHistory, isEmpty);
      }

      // 5. Genuine follow-up within a cookware conversation retains topic.
      final router2 = _CapturingRouter();
      final engine2 =
          DefaultUniversalIntelligenceSearchEngine(modelRouter: router2);
      await engine2.executeSearch(
        inputDescriptor: UniversalInputDescriptor.fromText(
            'Is teflon non-stick cookware safe?'),
        conversationSessionId: 'sess-topic-2',
      );
      router2.requests.clear();
      final follow = await engine2.executeSearch(
        inputDescriptor: UniversalInputDescriptor.fromText(
            'What about its long-term safety?'),
        conversationSessionId: 'sess-topic-2',
      );
      final followProbe = router2.requests.isNotEmpty
          ? '${router2.requests.last.query} '
              '${router2.requests.last.conversationHistory.map((m) => m['content']).join(' ')}'
          : '${follow.heroAnswer} ${follow.detailedExplanation}';
      expect(
        followProbe.toLowerCase(),
        anyOf(contains('teflon'), contains('non-stick'), contains('cookware')),
        reason: 'follow-up must retain cookware context: $followProbe',
      );

      // 6. New conversation/session: no leakage from previous session.
      router2.requests.clear();
      final fresh = await engine2.executeSearch(
        inputDescriptor: UniversalInputDescriptor.fromText('What is vitamin D?'),
        conversationSessionId: 'sess-brand-new',
      );
      final freshProbe = router2.requests.isNotEmpty
          ? router2.requests.last.query
          : '${fresh.heroAnswer} ${fresh.detailedExplanation}';
      expect(freshProbe.toLowerCase(), isNot(contains('teflon')));
      if (router2.requests.isNotEmpty) {
        expect(router2.requests.last.conversationHistory, isEmpty);
      }
    });
  });
}
