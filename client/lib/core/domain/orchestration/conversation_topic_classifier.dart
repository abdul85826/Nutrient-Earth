// ==============================================================================
// Nutrient Earth — Conversation Topic Classifier
// Deterministic, dependency-free distinction between a genuine follow-up
// (anaphoric / elliptical: "What about its long-term safety?", "Why?",
// "How do I take it?") and a self-contained new question ("What is
// vitamin D?", "How does sleep affect recovery?").
//
// Single source of truth used by the search engine, query decomposition,
// adaptive planner and chat history windowing so a previous topic can
// never be silently injected into an unrelated new question.
// Default is STANDALONE: only strong anaphora/ellipsis signals qualify.
// ==============================================================================

class ConversationTopicClassifier {
  ConversationTopicClassifier._();

  static final RegExp _pronounWord =
      RegExp(r"\b(it|its|that|this|them|those|these|they)\b");

  static final RegExp _whatAboutPronoun = RegExp(
      r'^(what about|how about)\s+(it|its|that|this|them|those|these)\b');

  static final RegExp _subjectPronoun = RegExp(
      r'^(is|does|do|can|could|should|was|were|are|will|has|have)\s+(it|that|this|they)\b');

  static final RegExp _itsNoun = RegExp(
      r"\bits\s+(safety|safe|long|side|risk|risks|benefit|benefits|effect|effects|"
      r'cost|price|dosage|dose|nutri\w*|calori\w*|uses?|works?|harm\w*)\b');

  static final RegExp _fragmentStart = RegExp(
      r'^(dosage|side effects|benefits|risks?|safety|how much|how many|when to take|how to take)\b');

  /// Words that, when they directly follow "how much/how many", name the
  /// query's own subject ("How much protein is in eggs?") making it standalone.
  static const Set<String> _nutrientAfterQuantity = {
    'protein', 'calories', 'calorie', 'kcal', 'energy', 'iron', 'calcium',
    'fiber', 'fibre', 'fat', 'carbs', 'carbohydrates', 'sugar', 'potassium',
    'magnesium', 'zinc', 'vitamin', 'water', 'sleep', 'exercise', 'weight',
  };

  static const Set<String> _bareContinuations = {
    'why',
    'how',
    'how so',
    'tell me more',
    'explain more',
    'compare them',
    'more',
    'what else',
    'go on',
    'continue',
    'and then',
  };

  static final RegExp _greetingOnly = RegExp(
      r'^(hi+|hii+|hey+|hello+|hola|namaste|howdy|yo|sup|good\s+(morning|afternoon|evening)|thanks|thank you)$');

  /// True only for greetings/thanks with no substantive content.
  static bool isGreetingOrThanks(String query) {
    final cleaned = _clean(query);
    return _greetingOnly.hasMatch(cleaned);
  }

  static String _clean(String query) => query
      .trim()
      .toLowerCase()
      .replaceAll(RegExp(r'[?!.\s]+$'), '')
      .replaceAll(RegExp(r'\s+'), ' ');

  /// Whether [query] genuinely refers to the preceding topic and therefore
  /// may receive prior-turn context. Self-contained questions that name
  /// their own subject return false, even if they start with
  /// what/how/is and end with '?'.
  static bool isGenuineFollowUp(String query) {
    final cleaned = _clean(query);
    if (cleaned.isEmpty) return false;
    if (_greetingOnly.hasMatch(cleaned)) return false;
    if (_bareContinuations.contains(cleaned)) return true;

    final words = cleaned.split(' ').where((w) => w.isNotEmpty).toList();
    if (words.isEmpty) return false;

    // "What about its long-term safety?" / "How about that?"
    if (_whatAboutPronoun.hasMatch(cleaned)) return true;

    // "Is it safe?" / "Does it matter?" / "Can it be reused?"
    if (_subjectPronoun.hasMatch(cleaned)) return true;

    // "What are its side effects?" (possessive with missing subject)
    if (words.length <= 10 && _itsNoun.hasMatch(cleaned)) return true;

    // "Which one is safer?" (short, no named alternatives)
    if (cleaned.startsWith('which one') && words.length <= 7) return true;

    // Fragment continuations: "dosage?", "side effects", "how much should I take?"
    if (words.length <= 6 && _fragmentStart.hasMatch(cleaned)) {
      if ((cleaned.startsWith('how much') || cleaned.startsWith('how many')) &&
          words.length > 2 &&
          _nutrientAfterQuantity.contains(words[2])) {
        return false; // Names its own subject: "How much protein …?"
      }
      return true;
    }

    final hasPronoun = _pronounWord.hasMatch(cleaned);

    // Elliptical "and …" continuations.
    if (words.first == 'and' || words.first == 'also') {
      if (hasPronoun) return true;
      if (words.length <= 3) return true;
      const tailSignals = {'safety', 'safer', 'long-term', 'else', 'more'};
      if (tailSignals.contains(words.last)) return true;
      return false;
    }

    // Short pronoun-bearing queries: "How do I take it?", "Tell me more about it"
    if (hasPronoun && words.length <= 7) return true;

    return false;
  }

  /// Whether prior-turn context (history window / summary / referenced
  /// entity) may be attached to [query]. Falls back to lexical topic
  /// overlap so same-topic standalone questions keep light continuity.
  static bool mayUsePriorContext(String query, Iterable<String> priorTexts) {
    if (isGenuineFollowUp(query)) return true;
    final keywords = query
        .toLowerCase()
        .split(RegExp(r'[^a-z0-9]+'))
        .where((w) => w.length >= 4)
        .toSet();
    if (keywords.isEmpty) return false;
    for (final text in priorTexts) {
      final lower = text.toLowerCase();
      if (keywords.any(lower.contains)) return true;
    }
    return false;
  }
}
