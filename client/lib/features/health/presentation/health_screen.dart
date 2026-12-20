// ==============================================================================
// Nutrient Earth — Unified Health destination
//
// Tab 1 (Continuous Readings): only metrics actually present in the synced
// health state are shown, each with value, unit, source, freshness, last
// sync time, and record count. Nothing is invented for missing data.
// Tab 2 (Personal Health Record): the authorized profile the user provided
// through onboarding/profile edits, with provenance captions. Onboarding
// answers are never presented as clinically verified diagnoses.
// ==============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

import '../../../core/design_system/tokens/ne_tokens.dart';
import '../../../core/domain/health/health_data_types.dart';
import '../../../core/domain/personalization/user_profile_context.dart';
import '../../../core/services/profile_repository.dart';
import '../../chat/domain/workspace_feature_context.dart';
import '../../chat/presentation/workspace_navigation_helper.dart';
import '../../health_sync/presentation/widgets/health_sync_card.dart';
import '../../health_sync/state/health_sync_state.dart';
import '../../today/presentation/widgets/next_action_card.dart';
import 'widgets/profile_completion_checklist.dart';

class HealthScreen extends ConsumerWidget {
  const HealthScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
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
            'Health',
            style: GoogleFonts.newsreader(
              fontSize: 20,
              fontWeight: FontWeight.w700,
              color: NETokens.primary,
            ),
          ),
          bottom: TabBar(
            labelColor: NETokens.primary,
            unselectedLabelColor: NETokens.textSecondary,
            indicatorColor: NETokens.emerald,
            labelStyle: GoogleFonts.manrope(
              fontSize: 13,
              fontWeight: FontWeight.w700,
            ),
            tabs: const [
              Tab(text: 'Continuous Readings'),
              Tab(text: 'Health Record'),
            ],
          ),
        ),
        body: const Column(
          children: [
            NextActionStrip(),
            Expanded(
              child: TabBarView(
                children: [
                  _ContinuousReadingsTab(),
                  _HealthRecordTab(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ContinuousReadingsTab extends ConsumerWidget {
  const _ContinuousReadingsTab();

  static const List<HealthDataType> _order = [
    HealthDataType.steps,
    HealthDataType.distance,
    HealthDataType.activeCalories,
    HealthDataType.heartRate,
    HealthDataType.restingHeartRate,
    HealthDataType.sleep,
    HealthDataType.workout,
    HealthDataType.weight,
    HealthDataType.height,
    HealthDataType.bloodOxygen,
    HealthDataType.bodyTemperature,
    HealthDataType.water,
  ];

  String _formatMetric(HealthDataType type, double value) {
    final nf = NumberFormat('#,###');
    switch (type) {
      case HealthDataType.steps:
        return nf.format(value.toInt());
      case HealthDataType.distance:
        return '${(value / 1000).toStringAsFixed(2)} km';
      case HealthDataType.activeCalories:
        return '${value.toStringAsFixed(0)} kcal';
      case HealthDataType.heartRate:
      case HealthDataType.restingHeartRate:
        return '${value.toStringAsFixed(0)} bpm';
      case HealthDataType.sleep:
      case HealthDataType.workout:
        final totalMinutes = value.round();
        final hours = totalMinutes ~/ 60;
        final minutes = totalMinutes % 60;
        return hours > 0 ? '${hours}h ${minutes}m' : '${minutes}m';
      case HealthDataType.weight:
        return '${value.toStringAsFixed(1)} kg';
      case HealthDataType.height:
        return '${value.toStringAsFixed(0)} cm';
      case HealthDataType.bloodOxygen:
        return '${value.toStringAsFixed(0)}%';
      case HealthDataType.bodyTemperature:
        return '${value.toStringAsFixed(1)}°C';
      case HealthDataType.water:
        return '${nf.format(value.toInt())} ml';
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sync = ref.watch(healthSyncStateProvider);
    final lastSyncLabel = sync.lastSyncedAt == null
        ? 'Not synced yet'
        : 'Last synced ${DateFormat('MMM d, HH:mm').format(sync.lastSyncedAt!)}';

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  sync.activePlatformName.isEmpty
                      ? 'Connected health data'
                      : sync.activePlatformName,
                  style: GoogleFonts.manrope(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: NETokens.primary,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Text(
                lastSyncLabel,
                style: GoogleFonts.manrope(
                  fontSize: 11.5,
                  color: NETokens.textMuted,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Readings appear only when a connected source actually provides them. Values are shown with their source and freshness — never estimated.',
            style: GoogleFonts.manrope(
              fontSize: 12,
              color: NETokens.textSecondary,
              height: 1.35,
            ),
          ),
          const SizedBox(height: 14),
          for (final type in _order) ...[
            if (sync.todayMetrics.containsKey(type) ||
                sync.latestMetrics.containsKey(type))
              _ReadingRow(
                type: type,
                todayValue: sync.todayMetrics[type],
                latestValue: sync.latestMetrics[type],
                source: sync.metricSources[type],
                freshness: sync.freshnessMap[type],
                recordCount: sync.categoryRecordCounts[type] ?? 0,
                formatter: _formatMetric,
                onAskMeaning: () {
                  final rawVal = sync.todayMetrics[type] ?? sync.latestMetrics[type]!;
                  final formatted = _formatMetric(type, rawVal);
                  final windowLabel =
                      sync.todayMetrics.containsKey(type) ? 'Today' : 'Latest';
                  WorkspaceNavigationHelper.askInWorkspace(
                    context,
                    ref,
                    query: 'What does my ${type.displayName} reading ($formatted) mean?',
                    featureContext: WorkspaceFeatureContext.fromHealthReading(
                      metricName: type.displayName,
                      formattedValue: formatted,
                      windowLabel: windowLabel,
                      sourceName: sync.metricSources[type],
                      freshnessLabel: sync.freshnessMap[type]?.displayName,
                      recordCount: sync.categoryRecordCounts[type] ?? 0,
                      lastSyncedLabel: lastSyncLabel,
                    ),
                  );
                },
                onStageQuestion: () {
                  final rawVal = sync.todayMetrics[type] ?? sync.latestMetrics[type]!;
                  final formatted = _formatMetric(type, rawVal);
                  final windowLabel =
                      sync.todayMetrics.containsKey(type) ? 'Today' : 'Latest';
                  WorkspaceNavigationHelper.stageContextInWorkspace(
                    context,
                    ref,
                    featureContext: WorkspaceFeatureContext.fromHealthReading(
                      metricName: type.displayName,
                      formattedValue: formatted,
                      windowLabel: windowLabel,
                      sourceName: sync.metricSources[type],
                      freshnessLabel: sync.freshnessMap[type]?.displayName,
                      recordCount: sync.categoryRecordCounts[type] ?? 0,
                      lastSyncedLabel: lastSyncLabel,
                    ),
                    draftPrompt: 'About my ${type.displayName} ($formatted): ',
                  );
                },
              ),
          ],
          if (sync.todayMetrics.isEmpty && sync.latestMetrics.isEmpty) ...[
            Container(
              key: const Key('health_readings_empty'),
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(NETokens.radiusMd),
                border: Border.all(color: NETokens.borderDefault),
              ),
              child: Text(
                'No readings yet. Connect Health Connect or Apple Health below to see your actual activity, heart, sleep, and body measurements here.',
                style: GoogleFonts.manrope(
                  fontSize: 13,
                  color: NETokens.textSecondary,
                  height: 1.4,
                ),
              ),
            ),
            const SizedBox(height: 14),
          ],
          const SizedBox(height: 14),
          const HealthSyncCard(),
        ],
      ),
    );
  }
}

class _ReadingRow extends StatelessWidget {
  final HealthDataType type;
  final double? todayValue;
  final double? latestValue;
  final String? source;
  final DataFreshnessStatus? freshness;
  final int recordCount;
  final String Function(HealthDataType, double) formatter;
  final VoidCallback onAskMeaning;
  final VoidCallback onStageQuestion;

  const _ReadingRow({
    required this.type,
    required this.todayValue,
    required this.latestValue,
    required this.source,
    required this.freshness,
    required this.recordCount,
    required this.formatter,
    required this.onAskMeaning,
    required this.onStageQuestion,
  });

  @override
  Widget build(BuildContext context) {
    final useToday = todayValue != null;
    final value = useToday ? todayValue! : latestValue!;
    final whenLabel = useToday ? 'Today' : 'Latest';
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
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
          InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: onAskMeaning,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  type.displayName,
                  style: GoogleFonts.manrope(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: NETokens.textSecondary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  formatter(type, value),
                  style: GoogleFonts.newsreader(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    color: NETokens.primary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '$whenLabel · ${source ?? 'Connected source'} · ${freshness?.displayName ?? 'Availability unknown'} · $recordCount records',
                  style: GoogleFonts.manrope(
                    fontSize: 11,
                    color: NETokens.textMuted,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              TextButton.icon(
                key: Key('health_ask_${type.name}'),
                onPressed: onAskMeaning,
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  minimumSize: const Size(0, 34),
                  foregroundColor: NETokens.deepGreen,
                  backgroundColor: const Color(0xFFEAF0EC),
                ),
                icon: const Icon(Icons.psychology_alt_outlined, size: 15),
                label: Text(
                  'Ask what this means',
                  style: GoogleFonts.manrope(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              TextButton(
                key: Key('health_stage_${type.name}'),
                onPressed: onStageQuestion,
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  minimumSize: const Size(0, 34),
                  foregroundColor: NETokens.textSecondary,
                ),
                child: Text(
                  'Ask custom question',
                  style: GoogleFonts.manrope(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _HealthRecordTab extends ConsumerWidget {
  const _HealthRecordTab();

  String _humanize(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return 'Not provided';
    final spaced = trimmed.replaceAll('_', ' ');
    return spaced.isEmpty
        ? spaced
        : '${spaced[0].toUpperCase()}${spaced.substring(1)}';
  }

  String _dietLabel(String raw) {
    final lower = raw.trim().toLowerCase();
    if (lower.isEmpty || lower == 'unspecified') return 'Not provided';
    if (lower == 'none' || lower == 'omnivorous' || lower == 'balanced') {
      return 'Omnivorous / Balanced';
    }
    return _humanize(raw);
  }

  ({String kind, String value}) _decodeCondition(String raw) {
    const prefixes = {
      'Concern:': 'Focus areas',
      'Focus:': 'Focus areas',
      'Difficulty:': 'Everyday obstacles',
      'Allergy:': 'Allergies',
      'Intolerance:': 'Intolerances',
      'Avoid:': 'Foods to avoid',
      'Custom Focus:': 'Other focus',
      'Diabetes Context:': 'Diabetes context',
      'Impact Pattern:': 'Daily impact',
      'Weight:': 'Body measurements',
    };
    for (final entry in prefixes.entries) {
      if (raw.startsWith(entry.key)) {
        return (
          kind: entry.value,
          value: raw.substring(entry.key.length).trim(),
        );
      }
    }
    return (kind: 'Recorded conditions & focus', value: raw);
  }

  Widget _section(
    BuildContext context,
    String title,
    List<Widget> children,
  ) {
    return Container(
      width: double.infinity,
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
          Text(
            title,
            style: GoogleFonts.manrope(
              fontSize: 13,
              fontWeight: FontWeight.w800,
              color: NETokens.primary,
            ),
          ),
          const SizedBox(height: 8),
          ...children,
        ],
      ),
    );
  }

  Widget _row(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 150,
            child: Text(
              label,
              style: GoogleFonts.manrope(
                fontSize: 12,
                color: NETokens.textMuted,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: GoogleFonts.manrope(
                fontSize: 12.5,
                color: NETokens.primary,
                height: 1.3,
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profileAsync = ref.watch(currentProfileProvider);
    return profileAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, _) => ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            'Could not load your health record right now. Your saved information has not been changed.',
            style: GoogleFonts.manrope(fontSize: 13, color: NETokens.error),
          ),
        ],
      ),
      data: (profile) {
        if (profile == null) {
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text(
                'No health record is saved yet. Complete your profile to start building it — you can skip optional questions and add them later.',
                style: GoogleFonts.manrope(
                  fontSize: 13,
                  color: NETokens.textSecondary,
                  height: 1.4,
                ),
              ),
            ],
          );
        }
        final age = profile.ageOn(DateTime.now()) ?? profile.age;
        final decoded = profile.knownConditions.map(_decodeCondition).toList();
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
          children: [
            ProfileCompletionChecklist(
              profile: profile,
              onNavigate: (route) =>
                  context.push('$route?returnTo=/health'),
            ),
            const SizedBox(height: 12),
            _section(context, 'Personal profile', [
              _row('Name', profile.hasKnownDisplayName ? profile.displayName : 'Not provided'),
              _row('Age', age > 0 ? '$age years' : 'Not provided'),
              _row('Biological sex', _humanize(profile.biologicalSex)),
              _row(
                'Height',
                profile.heightCm != null
                    ? '${profile.heightCm!.round()} cm'
                    : 'Not provided',
              ),
              _row(
                'Weight',
                profile.weightSkippedMarker
                    ? 'Skipped for now'
                    : (profile.weightKg != null
                        ? '${profile.weightKg} kg'
                        : 'Not provided'),
              ),
            ]),
            _section(context, 'Goals & lifestyle', [
              _row(
                'Main goals',
                profile.primaryGoals.isEmpty
                    ? 'Not provided'
                    : profile.primaryGoals.join(', '),
              ),
              _row('Dietary pattern', _dietLabel(profile.dietaryPreference)),
              _row('Daily activity', _humanize(profile.activityLevel)),
              _row('Eating routine', _humanize(profile.eatingRoutine)),
              _row('Sleep', _humanize(profile.sleepQuality)),
              _row(
                'Evidence depth',
                _humanize(profile.knowledgeLevel),
              ),
            ]),
            _section(context, 'Conditions & context you reported', [
              if (decoded.isEmpty)
                _row('Conditions & focus', 'None recorded'),
              for (final entry in decoded)
                _row(entry.kind, entry.value),
              _row(
                'Allergies',
                profile.allergies.isEmpty
                    ? (decoded.any((e) => e.value == 'None reported')
                        ? 'None reported'
                        : 'Not provided')
                    : profile.allergies.join(', '),
              ),
              if (profile.difficulties.isNotEmpty)
                _row('Everyday obstacles', profile.difficulties.join(', ')),
              if (profile.difficultiesNote.trim().isNotEmpty)
                _row('Your note', profile.difficultiesNote.trim()),
            ]),
            Text(
              'Provenance: provided by you during onboarding or profile edits. These records are not clinically verified diagnoses.',
              style: GoogleFonts.manrope(
                fontSize: 11.5,
                color: NETokens.textMuted,
                height: 1.35,
              ),
            ),
            const SizedBox(height: 14),
            OutlinedButton.icon(
              key: const Key('health_record_ask_btn'),
              onPressed: () {
                WorkspaceNavigationHelper.askInWorkspace(
                  context,
                  ref,
                  query:
                      'How do my saved health record attributes inform my daily priorities, and what missing information would help personalize guidance?',
                  featureContext: WorkspaceFeatureContext.fromHealthRecord(
                    profile: profile,
                  ),
                );
              },
              style: OutlinedButton.styleFrom(
                foregroundColor: NETokens.deepGreen,
                backgroundColor: Colors.white,
                side: const BorderSide(color: NETokens.borderDefault),
                minimumSize: const Size(double.infinity, 44),
              ),
              icon: const Icon(Icons.psychology_alt_outlined, size: 18),
              label: const Text('Ask workspace about my health record'),
            ),
          ],
        );
      },
    );
  }
}

extension on UserProfileContext {
  bool get weightSkippedMarker =>
      knownConditions.contains('Weight: skipped for now');
}
