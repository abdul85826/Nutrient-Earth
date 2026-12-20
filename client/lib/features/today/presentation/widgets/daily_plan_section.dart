import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../../core/design_system/tokens/ne_tokens.dart';
import '../../domain/daily_plan_scheduler.dart';
import '../../state/today_state.dart';

class DailyPlanSection extends StatefulWidget {
  final List<DailyPlanTask> tasks;
  final String counterLabel;
  final ValueChanged<int> onToggleTask;
  final ValueChanged<int>? onSkipTask;
  final ValueChanged<int>? onRescheduleTask;
  final ValueChanged<int>? onDeleteTask;
  final VoidCallback? onWhyRoutineTap;
  final ValueChanged<DailyPlanTask>? onViewEvidenceTap;
  final ValueChanged<DailyPlanTask>? onWhyTaskTap;
  final String? goalLabel;
  final bool isLoading;
  final String? errorMessage;
  final VoidCallback? onRetryTap;
  final VoidCallback? onGeneratePlanTap;
  final VoidCallback? onAddTaskTap;
  final DateTime? evaluatedAt;

  const DailyPlanSection({
    super.key,
    required this.tasks,
    required this.counterLabel,
    required this.onToggleTask,
    this.onSkipTask,
    this.onRescheduleTask,
    this.onDeleteTask,
    this.onWhyRoutineTap,
    this.onViewEvidenceTap,
    this.onWhyTaskTap,
    this.goalLabel,
    this.isLoading = false,
    this.errorMessage,
    this.onRetryTap,
    this.onGeneratePlanTap,
    this.onAddTaskTap,
    this.evaluatedAt,
  });

  @override
  State<DailyPlanSection> createState() => _DailyPlanSectionState();
}

class _DailyPlanSectionState extends State<DailyPlanSection> {
  bool _focusOnly = false;

  @override
  Widget build(BuildContext context) {
    final trimmedGoal = widget.goalLabel?.trim() ?? '';
    final summary = DailyPlanScheduler.evaluate(
      widget.tasks,
      now: widget.evaluatedAt,
    );
    final visibleViews = _focusOnly ? summary.focusViews : summary.views;

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(NETokens.radiusXl),
        border: Border.all(color: const Color(0xFFD5E2D8)),
        boxShadow: NETokens.cardShadow,
      ),
      padding: const EdgeInsets.all(18.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header Bar
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Row(
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: const BoxDecoration(
                        color: NETokens.emerald,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        'Your daily plan',
                        style: GoogleFonts.newsreader(
                          fontSize: 21,
                          fontWeight: FontWeight.w700,
                          color: NETokens.primary,
                          letterSpacing: -0.3,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
              if (widget.onAddTaskTap != null) ...[
                IconButton(
                  key: const Key('daily_plan_add_btn'),
                  tooltip: 'Add daily habit',
                  visualDensity: VisualDensity.compact,
                  onPressed: widget.onAddTaskTap,
                  icon: const Icon(Icons.add_circle_outline_rounded,
                      size: 20, color: NETokens.emerald),
                ),
              ],
              const SizedBox(width: 4),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: const Color(0xFFEEF5F0),
                  borderRadius: BorderRadius.circular(NETokens.radiusFull),
                  border: Border.all(color: const Color(0xFFD5E2D8)),
                ),
                child: Text(
                  widget.counterLabel,
                  style: GoogleFonts.manrope(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: NETokens.emerald,
                  ),
                ),
              ),
            ],
          ),
          if (widget.tasks.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                ChoiceChip(
                  key: const Key('daily_plan_filter_all'),
                  label: Text('Full day (${summary.views.length})'),
                  selected: !_focusOnly,
                  onSelected: (_) => setState(() => _focusOnly = false),
                  labelStyle: GoogleFonts.manrope(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: !_focusOnly ? Colors.white : NETokens.primary,
                  ),
                  selectedColor: NETokens.deepGreen,
                  backgroundColor: const Color(0xFFF3F7F4),
                  side: const BorderSide(color: Color(0xFFD5E2D8)),
                  visualDensity: VisualDensity.compact,
                ),
                ChoiceChip(
                  key: const Key('daily_plan_filter_focus'),
                  label: Text('Now & Next (${summary.focusViews.length})'),
                  selected: _focusOnly,
                  onSelected: (_) => setState(() => _focusOnly = true),
                  labelStyle: GoogleFonts.manrope(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: _focusOnly ? Colors.white : NETokens.primary,
                  ),
                  selectedColor: NETokens.deepGreen,
                  backgroundColor: const Color(0xFFF3F7F4),
                  side: const BorderSide(color: Color(0xFFD5E2D8)),
                  visualDensity: VisualDensity.compact,
                ),
                if (summary.missedCount > 0)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFEF3C7),
                      borderRadius: BorderRadius.circular(NETokens.radiusFull),
                      border: Border.all(color: const Color(0xFFFDE68A)),
                    ),
                    child: Text(
                      '${summary.missedCount} missed window',
                      style: GoogleFonts.manrope(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFF92400E),
                      ),
                    ),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 12),
          const Divider(color: Color(0xFFECEFEA), height: 1),

          if (widget.errorMessage != null) ...[
            Container(
              margin: const EdgeInsets.only(top: 12),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFFEF2F2),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFFECACA)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.error_outline_rounded,
                      size: 18, color: NETokens.error),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      widget.errorMessage!,
                      style: GoogleFonts.manrope(
                        fontSize: 12.5,
                        color: NETokens.error,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  if (widget.onRetryTap != null)
                    TextButton(
                      onPressed: widget.onRetryTap,
                      child: const Text('Retry'),
                    ),
                ],
              ),
            ),
          ],

          if (widget.isLoading && widget.tasks.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 28),
              child: Center(
                child: CircularProgressIndicator(
                  strokeWidth: 2.2,
                  color: NETokens.emerald,
                ),
              ),
            )
          else if (widget.tasks.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'No daily habits generated yet',
                    textAlign: TextAlign.center,
                    style: GoogleFonts.manrope(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: NETokens.primary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    trimmedGoal.isNotEmpty
                        ? 'Generate a daily routine tailored to $trimmedGoal or add your own habit.'
                        : 'Generate a daily routine tailored to your goals or add your own habit.',
                    textAlign: TextAlign.center,
                    style: GoogleFonts.manrope(
                      fontSize: 12.5,
                      color: NETokens.textSecondary,
                      height: 1.4,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 10,
                    runSpacing: 8,
                    children: [
                      if (widget.onGeneratePlanTap != null)
                        FilledButton.icon(
                          key: const Key('daily_plan_generate_btn'),
                          style: FilledButton.styleFrom(
                            backgroundColor: NETokens.deepGreen,
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(24),
                            ),
                          ),
                          onPressed: widget.onGeneratePlanTap,
                          icon: const Icon(Icons.auto_awesome_rounded, size: 16),
                          label: const Text('Generate from goals'),
                        ),
                      if (widget.onAddTaskTap != null)
                        OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: NETokens.deepGreen,
                            side: const BorderSide(color: Color(0xFFD5E2D8)),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(24),
                            ),
                          ),
                          onPressed: widget.onAddTaskTap,
                          icon: const Icon(Icons.add_rounded, size: 16),
                          label: const Text('Add habit'),
                        ),
                    ],
                  ),
                ],
              ),
            )
          else if (visibleViews.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Column(
                children: [
                  Text(
                    'No remaining habits right now — all current tasks are completed or skipped.',
                    textAlign: TextAlign.center,
                    style: GoogleFonts.manrope(
                      fontSize: 12.5,
                      color: NETokens.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: () => setState(() => _focusOnly = false),
                    child: const Text('View full day schedule'),
                  ),
                ],
              ),
            )
          else
            ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: visibleViews.length,
              separatorBuilder: (context, index) => const Divider(
                color: Color(0xFFF1EBE0),
                height: 1,
              ),
              itemBuilder: (context, idx) {
                final view = visibleViews[idx];
                return _buildTaskRow(view);
              },
            ),
          const SizedBox(height: 10),
          const Divider(color: Color(0xFFF1EBE0), height: 1),
          const SizedBox(height: 10),

          // Footer
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            runSpacing: 6,
            children: [
              InkWell(
                onTap: widget.onWhyRoutineTap,
                child: Text.rich(
                  TextSpan(
                    text: 'Why this routine fits your goals ',
                    style: GoogleFonts.manrope(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: NETokens.emerald,
                    ),
                    children: const [
                      WidgetSpan(
                        alignment: PlaceholderAlignment.middle,
                        child: Icon(Icons.arrow_forward_rounded, size: 14, color: NETokens.emerald),
                      ),
                    ],
                  ),
                ),
              ),
              if (trimmedGoal.isNotEmpty)
                Text(
                  'Goal: $trimmedGoal',
                  style: GoogleFonts.manrope(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: NETokens.textMuted,
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildTaskRow(ScheduledDailyTaskView view) {
    final task = view.task;
    final index = view.index;
    final isNow = view.bucket == DailyPlanTimeBucket.now;
    final isMissed = view.bucket == DailyPlanTimeBucket.missed;
    final isSkipped = view.bucket == DailyPlanTimeBucket.skipped;
    final isRescheduled = task.status == DailyPlanTaskStatus.rescheduled;

    if (isNow) {
      // Highlighted Active NOW Card Container (strictly at most one NOW task)
      return Container(
        key: Key('daily_task_now_$index'),
        margin: const EdgeInsets.symmetric(vertical: 4.0),
        padding: const EdgeInsets.all(12.0),
        decoration: BoxDecoration(
          color: const Color(0xFFF7FAF8),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: const Color(0xFFD5E2D8)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            InkWell(
              onTap: () => widget.onToggleTask(index),
              borderRadius: BorderRadius.circular(8),
              child: Row(
                children: [
                  Container(
                    width: 22,
                    height: 22,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      shape: BoxShape.circle,
                      border: Border.all(color: const Color(0xFF7D8F85), width: 2),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      task.title,
                      style: GoogleFonts.manrope(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: NETokens.primary,
                      ),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: const Color(0xFFE6F4EA),
                      borderRadius: BorderRadius.circular(NETokens.radiusFull),
                      border: Border.all(color: const Color(0xFFCEEAD6)),
                    ),
                    child: Text(
                      '${task.timeString} · NOW',
                      style: GoogleFonts.manrope(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFF137333),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (task.note.isNotEmpty) ...[
              const SizedBox(height: 6),
              Padding(
                padding: const EdgeInsets.only(left: 32.0),
                child: Text(
                  task.note,
                  style: GoogleFonts.manrope(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: NETokens.textSecondary,
                    height: 1.35,
                  ),
                ),
              ),
            ],
            const SizedBox(height: 6),
            Padding(
              padding: const EdgeInsets.only(left: 32.0),
              child: Wrap(
                spacing: 14,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  InkWell(
                    key: Key('daily_task_evidence_$index'),
                    onTap: () => widget.onViewEvidenceTap?.call(task),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'View evidence',
                          style: GoogleFonts.manrope(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: NETokens.emerald,
                          ),
                        ),
                        const SizedBox(width: 4),
                        const Icon(Icons.arrow_forward_rounded, size: 13, color: NETokens.emerald),
                      ],
                    ),
                  ),
                  if (widget.onWhyTaskTap != null)
                    InkWell(
                      key: Key('daily_task_why_$index'),
                      onTap: () => widget.onWhyTaskTap!(task),
                      child: Text(
                        'Why recommended?',
                        style: GoogleFonts.manrope(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: NETokens.deepGreen,
                        ),
                      ),
                    ),
                  if (widget.onRescheduleTask != null)
                    InkWell(
                      onTap: () => widget.onRescheduleTask!(index),
                      child: Text(
                        'Reschedule',
                        style: GoogleFonts.manrope(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: NETokens.textSecondary,
                        ),
                      ),
                    ),
                  if (widget.onSkipTask != null)
                    InkWell(
                      onTap: () => widget.onSkipTask!(index),
                      child: Text(
                        'Skip',
                        style: GoogleFonts.manrope(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: NETokens.textMuted,
                        ),
                      ),
                    ),
                  if (widget.onDeleteTask != null)
                    InkWell(
                      key: Key('daily_task_delete_$index'),
                      onTap: () async {
                          final confirmed = await showDialog<bool>(
                            context: context,
                            builder: (ctx) => AlertDialog(
                              title: const Text('Delete this task?'),
                              content: const Text('This daily habit will be removed from your plan.'),
                              actions: [
                                TextButton(
                                  onPressed: () => Navigator.of(ctx).pop(false),
                                  child: const Text('Cancel'),
                                ),
                                FilledButton(
                                  style: FilledButton.styleFrom(
                                    backgroundColor: NETokens.error,
                                    foregroundColor: Colors.white,
                                  ),
                                  onPressed: () => Navigator.of(ctx).pop(true),
                                  child: const Text('Delete'),
                                ),
                              ],
                            ),
                          );
                          if ((confirmed ?? false) && context.mounted) {
                            widget.onDeleteTask!(index);
                          }
                        },
                      child: Text(
                        'Delete',
                        style: GoogleFonts.manrope(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: NETokens.error,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    // Standard, missed, rescheduled, skipped, or completed task row
    return InkWell(
      onTap: () => widget.onToggleTask(index),
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10.0, horizontal: 2.0),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Custom Checkbox Box
            Container(
              margin: const EdgeInsets.only(top: 2.0),
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                color: task.isCompleted ? NETokens.deepGreen : Colors.white,
                shape: BoxShape.circle,
                border: Border.all(
                  color: task.isCompleted
                      ? NETokens.deepGreen
                      : (isMissed
                          ? const Color(0xFFD97706)
                          : const Color(0xFFCBD5E1)),
                  width: 1.5,
                ),
              ),
              child: task.isCompleted
                  ? const Icon(
                      Icons.check_rounded,
                      size: 15,
                      color: Colors.white,
                    )
                  : isSkipped
                      ? const Icon(
                          Icons.remove_rounded,
                          size: 14,
                          color: NETokens.textMuted,
                        )
                      : null,
            ),
            const SizedBox(width: 12),

            // Text Info
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Text(
                          task.title,
                          style: GoogleFonts.manrope(
                            fontSize: 13.5,
                            fontWeight: (task.isCompleted || isSkipped)
                                ? FontWeight.w500
                                : FontWeight.w600,
                            color: (task.isCompleted || isSkipped)
                                ? NETokens.textMuted
                                : NETokens.primary,
                            decoration: (task.isCompleted || isSkipped)
                                ? TextDecoration.lineThrough
                                : null,
                            decorationColor: NETokens.textMuted,
                            height: 1.25,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      if (isMissed)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFEF3C7),
                            borderRadius: BorderRadius.circular(NETokens.radiusFull),
                          ),
                          child: Text(
                            '${task.timeString} · Missed',
                            style: GoogleFonts.manrope(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              color: const Color(0xFF92400E),
                            ),
                          ),
                        )
                      else if (isSkipped)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF3F4F6),
                            borderRadius: BorderRadius.circular(NETokens.radiusFull),
                          ),
                          child: Text(
                            'Skipped',
                            style: GoogleFonts.manrope(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w600,
                              color: NETokens.textMuted,
                            ),
                          ),
                        )
                      else if (isRescheduled && !task.isCompleted)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                          decoration: BoxDecoration(
                            color: const Color(0xFFE0F2FE),
                            borderRadius: BorderRadius.circular(NETokens.radiusFull),
                          ),
                          child: Text(
                            'Moved · ${task.timeString}',
                            style: GoogleFonts.manrope(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              color: const Color(0xFF0369A1),
                            ),
                          ),
                        )
                      else
                        Text(
                          task.timeString,
                          style: GoogleFonts.manrope(
                            fontSize: 11,
                            fontWeight: FontWeight.w500,
                            color: NETokens.textMuted,
                          ),
                        ),
                    ],
                  ),
                  if (task.note.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(
                      task.note,
                      style: GoogleFonts.manrope(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w500,
                        color: (task.isCompleted || isSkipped)
                            ? NETokens.textMuted
                            : NETokens.textSecondary,
                        height: 1.2,
                      ),
                    ),
                  ],
                  if ((!task.isCompleted &&
                          !isSkipped &&
                          (isMissed ||
                              widget.onRescheduleTask != null ||
                              widget.onSkipTask != null)) ||
                      widget.onWhyTaskTap != null ||
                      widget.onViewEvidenceTap != null ||
                      widget.onDeleteTask != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 5),
                      child: Wrap(
                        spacing: 12,
                        runSpacing: 4,
                        children: [
                          if (widget.onWhyTaskTap != null)
                            InkWell(
                              key: Key('daily_task_why_$index'),
                              onTap: () => widget.onWhyTaskTap!(task),
                              child: Text(
                                'Why recommended?',
                                style: GoogleFonts.manrope(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: NETokens.deepGreen,
                                ),
                              ),
                            ),
                          if (widget.onViewEvidenceTap != null)
                            InkWell(
                              key: Key('daily_task_evidence_$index'),
                              onTap: () => widget.onViewEvidenceTap!(task),
                              child: Text(
                                'View evidence',
                                style: GoogleFonts.manrope(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: NETokens.emerald,
                                ),
                              ),
                            ),
                          if (!task.isCompleted &&
                              !isSkipped &&
                              widget.onRescheduleTask != null)
                            InkWell(
                              key: Key('daily_task_reschedule_$index'),
                              onTap: () => widget.onRescheduleTask!(index),
                              child: Text(
                                'Reschedule',
                                style: GoogleFonts.manrope(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: NETokens.emerald,
                                ),
                              ),
                            ),
                          if (!task.isCompleted &&
                              !isSkipped &&
                              widget.onSkipTask != null)
                            InkWell(
                              key: Key('daily_task_skip_$index'),
                              onTap: () => widget.onSkipTask!(index),
                              child: Text(
                                'Skip',
                                style: GoogleFonts.manrope(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: NETokens.textMuted,
                                ),
                              ),
                            ),
                          if (widget.onDeleteTask != null)
                            InkWell(
                              key: Key('daily_task_delete_$index'),
                              onTap: () async {
                          final confirmed = await showDialog<bool>(
                            context: context,
                            builder: (ctx) => AlertDialog(
                              title: const Text('Delete this task?'),
                              content: const Text('This daily habit will be removed from your plan.'),
                              actions: [
                                TextButton(
                                  onPressed: () => Navigator.of(ctx).pop(false),
                                  child: const Text('Cancel'),
                                ),
                                FilledButton(
                                  style: FilledButton.styleFrom(
                                    backgroundColor: NETokens.error,
                                    foregroundColor: Colors.white,
                                  ),
                                  onPressed: () => Navigator.of(ctx).pop(true),
                                  child: const Text('Delete'),
                                ),
                              ],
                            ),
                          );
                          if ((confirmed ?? false) && context.mounted) {
                            widget.onDeleteTask!(index);
                          }
                        },
                              child: Text(
                                'Delete',
                                style: GoogleFonts.manrope(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: NETokens.error,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
