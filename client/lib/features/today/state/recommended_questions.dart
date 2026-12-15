import '../../../core/domain/personalization/user_profile_context.dart';

/// Deterministic, profile-derived recommended questions for the Today
/// search bar. Recommendations come only from the user's own goals and
/// stated conditions/difficulties; with no meaningful context a small
/// generic fallback set is used. Selection rotates daily (by date +
/// profile) so the same questions are not shown indefinitely, and the
/// result is always de-duplicated (max 3).
List<String> recommendedQuestionsForProfile(
  UserProfileContext? profile, {
  DateTime? now,
}) {
  const fallback = [
    'How can I start eating healthier?',
    'What habits improve long-term health?',
    'How do I set a realistic nutrition goal?',
  ];
  if (profile == null) return fallback;

  final signals = <String>[
    ...profile.primaryGoals,
    ...profile.knownConditions,
    ...profile.difficulties,
  ].join(' ').toLowerCase();
  if (signals.trim().isEmpty) return fallback;

  final pools = <String>[];
  void addPool(bool matches, List<String> questions) {
    if (matches) pools.addAll(questions);
  }

  addPool(
    signals.contains('muscle') ||
        signals.contains('strength') ||
        signals.contains('protein') ||
        signals.contains('performance') ||
        signals.contains('athlet'),
    const [
      'How can I improve protein distribution across the day?',
      'What recovery habits should I prioritize for muscle gain?',
      'Which strength-training approach suits my goals?',
      'How much protein do studies suggest for muscle building?',
    ],
  );
  addPool(
    signals.contains('sleep') || signals.contains('insomnia'),
    const [
      'What habits can improve my sleep quality?',
      'How does evening caffeine affect sleep?',
      'Which recovery indicators should I monitor?',
      'What does evidence say about magnesium and sleep?',
    ],
  );
  addPool(
    signals.contains('weight') ||
        signals.contains('metabolic') ||
        signals.contains('diabetes') ||
        signals.contains('blood sugar') ||
        signals.contains('obes'),
    const [
      'How can I improve satiety while managing weight?',
      'What nutritional habits support sustainable progress?',
      'Which eating patterns best support blood-sugar control?',
      'How can I reduce cravings between meals?',
    ],
  );
  addPool(
    signals.contains('gut') ||
        signals.contains('digest') ||
        signals.contains('ibs') ||
        signals.contains('microbiome'),
    const [
      'Which foods support a healthy gut microbiome?',
      'How can I improve digestion day to day?',
      'What does evidence say about fibre for gut health?',
    ],
  );
  addPool(
    signals.contains('heart') ||
        signals.contains('cholesterol') ||
        signals.contains('blood pressure') ||
        signals.contains('cardiovascular'),
    const [
      'Which dietary patterns support heart health?',
      'How can I lower cholesterol through diet?',
      'What does evidence say about sodium and blood pressure?',
    ],
  );
  addPool(
    signals.contains('energy') ||
        signals.contains('fatigue') ||
        signals.contains('brain') ||
        signals.contains('focus') ||
        signals.contains('cognit'),
    const [
      'What habits help sustain energy through the day?',
      'Which nutrients support cognitive performance?',
      'How does sleep affect next-day focus?',
    ],
  );

  final unique = <String>[];
  for (final q in pools) {
    if (!unique.contains(q)) unique.add(q);
  }
  if (unique.isEmpty) return fallback;

  final daySeed = now ?? DateTime.now();
  final dayOfYear = int.parse(
    '${daySeed.year}${daySeed.difference(DateTime(daySeed.year)).inDays}',
  );
  final seed = dayOfYear + profile.userId.hashCode;
  final start = unique.length <= 3 ? 0 : seed.abs() % unique.length;
  final picked = <String>[];
  var i = start;
  while (picked.length < 3 && picked.length < unique.length) {
    final q = unique[i % unique.length];
    if (!picked.contains(q)) picked.add(q);
    i++;
  }
  return picked;
}
