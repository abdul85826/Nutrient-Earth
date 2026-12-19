// ==============================================================================
// Nutrient Earth — Persistent Next Action card + compact strip
//
// The card renders the deterministic NextAction derived by
// NextActionEngine (see domain/next_action_engine.dart). It only ever shows
// actions backed by the user's own tasks/goals/sync state — when the engine
// returns null the host renders nothing (no manufactured content).
// ==============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

import '../../../../core/design_system/tokens/ne_tokens.dart';
import '../../domain/next_action_engine.dart';
import '../../state/next_action_provider.dart';

class NextActionCard extends StatelessWidget {
  final NextAction action;
  final VoidCallback onPrimary;
  final VoidCallback onPostpone;
  final VoidCallback onDismiss;

  const NextActionCard({
    super.key,
    required this.action,
    required this.onPrimary,
    required this.onPostpone,
    required this.onDismiss,
  });

  Color get _urgencyColor {
    switch (action.urgency) {
      case NextActionUrgency.now:
        return NETokens.deepGreen;
      case NextActionUrgency.today:
        return NETokens.emerald;
      case NextActionUrgency.later:
        return NETokens.textSecondary;
      case NextActionUrgency.information:
        return NETokens.botanicalTeal;
    }
  }

  @override
  Widget build(BuildContext context) {
    final updatedLabel =
        'Updated ${DateFormat('HH:mm').format(action.updatedAt)}';
    return Semantics(
      container: true,
      label:
          'Next best action. ${action.urgencyLabel}. ${action.title}. ${action.whyNow}',
      child: Container(
        key: const Key('next_action_card'),
        width: double.infinity,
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
              children: [
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: _urgencyColor,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    action.urgencyLabel,
                    style: GoogleFonts.manrope(
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                      letterSpacing: 0.6,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  'NEXT BEST ACTION',
                  style: GoogleFonts.manrope(
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    color: NETokens.textMuted,
                    letterSpacing: 1.1,
                  ),
                ),
                const Spacer(),
                Text(
                  updatedLabel,
                  style: GoogleFonts.manrope(
                    fontSize: 10.5,
                    color: NETokens.textMuted,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              action.title,
              style: GoogleFonts.newsreader(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: NETokens.primary,
                height: 1.2,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              action.whyNow,
              style: GoogleFonts.manrope(
                fontSize: 12.5,
                color: NETokens.textSecondary,
                height: 1.4,
              ),
            ),
            if (action.evidenceLabel != null) ...[
              const SizedBox(height: 6),
              Row(
                children: [
                  const Icon(Icons.verified_outlined,
                      size: 14, color: NETokens.emerald),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      action.evidenceLabel!,
                      style: GoogleFonts.manrope(
                        fontSize: 11,
                        color: NETokens.textMuted,
                      ),
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: SizedBox(
                    height: 48,
                    child: FilledButton(
                      key: const Key('next_action_primary_btn'),
                      style: FilledButton.styleFrom(
                        backgroundColor: NETokens.deepGreen,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      onPressed: onPrimary,
                      child: Text(
                        action.actionLabel,
                        style: GoogleFonts.manrope(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  height: 48,
                  child: TextButton(
                    key: const Key('next_action_postpone_btn'),
                    onPressed: onPostpone,
                    child: const Text('Remind tomorrow'),
                  ),
                ),
                SizedBox(
                  height: 48,
                  child: IconButton(
                    key: const Key('next_action_dismiss_btn'),
                    tooltip: 'Dismiss this suggestion',
                    icon: const Icon(Icons.close_rounded, size: 20),
                    onPressed: onDismiss,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Compact one-line strip for non-Today main screens (Workspace/Health/
/// Botanical). Tap opens the full Today experience where the action lives.
class NextActionStrip extends ConsumerWidget {
  const NextActionStrip({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final action = ref.watch(nextActionProvider);
    if (action == null) return const SizedBox.shrink();
    return Semantics(
      button: true,
      label:
          'Next best action: ${action.title}. ${action.urgencyLabel}. Open Today.',
      child: InkWell(
        key: const Key('next_action_strip'),
        onTap: () => context.go('/today'),
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          decoration: BoxDecoration(
            color: const Color(0xFFEFF4EE),
            border: Border(
              bottom: BorderSide(color: NETokens.borderSubtle),
            ),
          ),
          child: Row(
            children: [
              const Icon(Icons.bolt_rounded, size: 16, color: NETokens.emerald),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  action.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.manrope(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: NETokens.primary,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                action.urgencyLabel,
                style: GoogleFonts.manrope(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  color: NETokens.emerald,
                ),
              ),
              const SizedBox(width: 4),
              const Icon(Icons.chevron_right_rounded,
                  size: 18, color: NETokens.textMuted),
            ],
          ),
        ),
      ),
    );
  }
}
