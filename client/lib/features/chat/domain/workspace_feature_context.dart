// ==============================================================================
// Nutrient Earth — Structured Feature Context for Unified Conversation Workspace
// Attaches selected domain context (Health readings, Botanical plants/studies,
// Daily Actions, Daily Articles, Personal Profile) into the single central
// conversation stream while preserving provenance and topic boundaries.
// ==============================================================================

import '../../../core/domain/personalization/user_profile_context.dart';
import '../../../core/domain/workspace/workspace_models.dart';
import '../../../core/services/learn_repository.dart';

enum FeatureContextSource {
  healthReading('Health Reading'),
  healthRecord('Health Record'),
  botanicalPlant('Botanical Library'),
  botanicalStudy('Botanical Study'),
  dailyAction('Daily Action'),
  dailyArticle('Daily Article'),
  profile('Profile');

  final String badgeLabel;
  const FeatureContextSource(this.badgeLabel);
}

class WorkspaceFeatureContext {
  final FeatureContextSource source;
  final String title;
  final String subtitle;
  final String promptContext;
  final List<String> suggestedCategories;

  const WorkspaceFeatureContext({
    required this.source,
    required this.title,
    required this.subtitle,
    required this.promptContext,
    this.suggestedCategories = const [],
  });

  Map<String, dynamic> toJson() => {
        'source': source.name,
        'title': title,
        'subtitle': subtitle,
        'promptContext': promptContext,
        'suggestedCategories': suggestedCategories,
      };

  factory WorkspaceFeatureContext.fromJson(Map<String, dynamic> json) {
    final sourceName = json['source']?.toString() ?? '';
    final source = FeatureContextSource.values.firstWhere(
      (s) => s.name == sourceName,
      orElse: () => FeatureContextSource.profile,
    );
    return WorkspaceFeatureContext(
      source: source,
      title: json['title']?.toString() ?? source.badgeLabel,
      subtitle: json['subtitle']?.toString() ?? '',
      promptContext: json['promptContext']?.toString() ?? '',
      suggestedCategories:
          ((json['suggestedCategories'] as List<dynamic>?) ?? const [])
              .map((e) => e.toString())
              .toList(),
    );
  }

  factory WorkspaceFeatureContext.fromHealthReading({
    required String metricName,
    required String formattedValue,
    required String windowLabel,
    String? sourceName,
    String? freshnessLabel,
    int recordCount = 0,
    String? lastSyncedLabel,
  }) {
    final provenanceParts = <String>[
      windowLabel,
      if (sourceName != null && sourceName.trim().isNotEmpty) sourceName.trim(),
      if (freshnessLabel != null && freshnessLabel.trim().isNotEmpty)
        freshnessLabel.trim(),
      if (recordCount > 0) '$recordCount records',
      if (lastSyncedLabel != null && lastSyncedLabel.trim().isNotEmpty)
        lastSyncedLabel.trim(),
    ];
    final provenance = provenanceParts.join(' · ');
    return WorkspaceFeatureContext(
      source: FeatureContextSource.healthReading,
      title: '$metricName: $formattedValue',
      subtitle: provenance,
      promptContext: 'Selected Health Reading Context:\n'
          '- Metric: $metricName\n'
          '- Measured Value: $formattedValue\n'
          '- Time Window: $windowLabel\n'
          '- Source & Provenance: $provenance\n'
          'Do not treat a single measurement as a clinical diagnosis. Explain clearly what the reading shows, typical interpretive factors, limitations, and how it relates to any stored user goals.',
      suggestedCategories: const [WorkspaceCategory.sleepAndBiometrics],
    );
  }

  factory WorkspaceFeatureContext.fromHealthRecord({
    required UserProfileContext? profile,
  }) {
    final summaryParts = <String>[
      if (profile != null && profile.primaryGoals.isNotEmpty)
        'Goals: ${profile.primaryGoals.join(', ')}',
      if (profile != null &&
          profile.dietaryPreference.trim().isNotEmpty &&
          profile.dietaryPreference.toLowerCase() != 'unspecified')
        'Diet: ${profile.dietaryPreference}',
      if (profile != null && profile.allergies.isNotEmpty)
        'Allergies: ${profile.allergies.join(', ')}',
      if (profile != null && profile.knownConditions.isNotEmpty)
        'Recorded focus/conditions: ${profile.knownConditions.join(', ')}',
    ];
    return WorkspaceFeatureContext(
      source: FeatureContextSource.healthRecord,
      title: 'Personal Health Record',
      subtitle: 'User-provided onboarding & profile record',
      promptContext: 'Selected Health Record Context (user-provided, non-diagnostic):\n'
          '${summaryParts.isEmpty ? 'No health record attributes saved yet.' : summaryParts.join('\n')}',
      suggestedCategories: const [WorkspaceCategory.personalHealth],
    );
  }

  factory WorkspaceFeatureContext.fromBotanicalPlant({
    required String commonName,
    required String scientificName,
    String? regionalNames,
    String? traditionalUse,
    String? preparationProtocol,
    String? nutritionalSignature,
  }) {
    final cleanSub = scientificName.trim().isNotEmpty
        ? scientificName.trim()
        : (regionalNames?.trim() ?? 'Botanical profile');
    final buf = StringBuffer()
      ..writeln('Selected Botanical Context:')
      ..writeln('- Common Name: $commonName')
      ..writeln('- Scientific / Botanical Name: $scientificName');
    if (regionalNames != null && regionalNames.trim().isNotEmpty) {
      buf.writeln('- Regional Names: $regionalNames');
    }
    if (traditionalUse != null && traditionalUse.trim().isNotEmpty) {
      buf.writeln('- Traditional Culinary / Historical Use: $traditionalUse');
    }
    if (preparationProtocol != null && preparationProtocol.trim().isNotEmpty) {
      buf.writeln('- Reported Preparation: $preparationProtocol');
    }
    if (nutritionalSignature != null &&
        nutritionalSignature.trim().isNotEmpty) {
      buf.writeln('- Reported Composition: $nutritionalSignature');
    }
    buf.writeln(
      'Explain evidence-based safety considerations, allergies/contraindications, interactions, and uncertainty clearly without treating traditional use as clinical proof of safety or efficacy.',
    );
    return WorkspaceFeatureContext(
      source: FeatureContextSource.botanicalPlant,
      title: commonName,
      subtitle: cleanSub,
      promptContext: buf.toString().trim(),
      suggestedCategories: const [WorkspaceCategory.herbsAndRemedies],
    );
  }

  factory WorkspaceFeatureContext.fromBotanicalStudy({
    required String title,
    required String evidenceClass,
    String? queryTopic,
    String? pubYear,
    String? pmid,
    String? doi,
    String? journalTitle,
    String? abstractText,
  }) {
    final meta = <String>[
      if (evidenceClass.isNotEmpty) evidenceClass,
      if (pubYear != null && pubYear.isNotEmpty) pubYear,
      if (pmid != null && pmid.isNotEmpty) 'PMID $pmid',
      if (doi != null && doi.isNotEmpty) 'DOI $doi',
      if (journalTitle != null && journalTitle.isNotEmpty) journalTitle,
    ].join(' · ');
    final excerpt = (abstractText ?? '').trim();
    final boundedAbstract =
        excerpt.length > 650 ? '${excerpt.substring(0, 647)}...' : excerpt;
    return WorkspaceFeatureContext(
      source: FeatureContextSource.botanicalStudy,
      title: queryTopic != null && queryTopic.trim().isNotEmpty
          ? '$queryTopic: $title'
          : title,
      subtitle: meta.isNotEmpty ? meta : 'Scholarly Botanical Record',
      promptContext: 'Selected Botanical Study Provenance:\n'
          '${queryTopic != null && queryTopic.trim().isNotEmpty ? '- Searched Plant/Topic: $queryTopic\n' : ''}'
          '- Title: $title\n'
          '- Evidence Type & Citation Metadata: ${meta.isNotEmpty ? meta : 'Not specified'}\n'
          '${boundedAbstract.isNotEmpty ? '- Abstract Excerpt: $boundedAbstract\n' : ''}'
          'Address safety, human vs preclinical/in-vitro distinction, interactions, contraindications, and evidence limits honestly.',
      suggestedCategories: const [
        WorkspaceCategory.herbsAndRemedies,
        WorkspaceCategory.researchAndScience,
      ],
    );
  }

  factory WorkspaceFeatureContext.fromDailyAction({
    required String taskTitle,
    String? timeString,
    String? note,
    String? statusLabel,
    List<String> goals = const [],
  }) {
    final sub = [
      if (timeString != null && timeString.trim().isNotEmpty) timeString.trim(),
      if (statusLabel != null && statusLabel.trim().isNotEmpty)
        statusLabel.trim(),
    ].join(' · ');
    return WorkspaceFeatureContext(
      source: FeatureContextSource.dailyAction,
      title: taskTitle,
      subtitle: sub.isNotEmpty ? sub : 'Daily Action',
      promptContext: 'Selected Daily Action Context:\n'
          '- Task: $taskTitle\n'
          '${timeString != null && timeString.isNotEmpty ? '- Scheduled Window: $timeString\n' : ''}'
          '${note != null && note.isNotEmpty ? '- Task Rationale Note: $note\n' : ''}'
          '${goals.isNotEmpty ? '- User Goals: ${goals.join(', ')}\n' : ''}'
          'Explain why this habit was recommended, the supporting physiology/evidence, how it connects to the user\'s goals, and practical adjustments.',
      suggestedCategories: const [WorkspaceCategory.personalHealth],
    );
  }

  factory WorkspaceFeatureContext.fromDailyArticle({
    required LearnItem item,
  }) {
    return WorkspaceFeatureContext(
      source: FeatureContextSource.dailyArticle,
      title: item.title,
      subtitle: '${item.categoryTag} · ${item.provenanceLabel}',
      promptContext: 'Selected Daily Article Context:\n'
          '- Title: ${item.title}\n'
          '- Category: ${item.categoryTag}\n'
          '- Provenance: ${item.provenanceLabel}\n'
          '- Summary: ${item.description}\n'
          '${item.keyTakeaways.isNotEmpty ? '- Key Takeaways: ${item.keyTakeaways.join(' | ')}\n' : ''}'
          '- Limitations: ${item.effectiveStudyLimitations}',
      suggestedCategories: const [WorkspaceCategory.researchAndScience],
    );
  }

  factory WorkspaceFeatureContext.fromProfile({
    required UserProfileContext profile,
  }) {
    return WorkspaceFeatureContext(
      source: FeatureContextSource.profile,
      title: 'Personal Profile & Goals',
      subtitle: profile.primaryGoals.isNotEmpty
          ? profile.primaryGoals.join(', ')
          : 'Saved profile preferences',
      promptContext: 'Selected Profile Overview Context:\n'
          '- Goals: ${profile.primaryGoals.isEmpty ? 'None saved' : profile.primaryGoals.join(', ')}\n'
          '- Diet: ${profile.dietaryPreference.isEmpty ? 'Not set' : profile.dietaryPreference}\n'
          '- Activity: ${profile.activityLevel.isEmpty ? 'Not set' : profile.activityLevel}\n'
          '- Sleep: ${profile.sleepQuality.isEmpty ? 'Not set' : profile.sleepQuality}',
      suggestedCategories: const [WorkspaceCategory.personalHealth],
    );
  }
}
