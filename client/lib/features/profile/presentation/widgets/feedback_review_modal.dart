// ==============================================================================
// Nutrient Earth — User Feedback & Research Request History Modal
// Scoped strictly to authenticated user's own submissions in public.user_intelligence_feedback.
// Never exposes cross-user or administrative controls to ordinary users.
// ==============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

import '../../../../core/design_system/components/back_priority.dart';
import '../../../../core/design_system/tokens/ne_tokens.dart';
import '../../../../core/services/feedback_repository.dart';

class FeedbackReviewModal extends ConsumerStatefulWidget {
  final String userId;

  /// Attached by the hosting DraggableScrollableSheet for drag-to-dismiss.
  final ScrollController? scrollController;

  const FeedbackReviewModal({
    super.key,
    required this.userId,
    this.scrollController,
  });

  static Future<void> show(
    BuildContext context, {
    required String userId,
  }) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => KeyboardFirstPopScope(
        child: DraggableScrollableSheet(
          initialChildSize: 0.88,
          minChildSize: 0.4,
          maxChildSize: 0.97,
          expand: false,
          builder: (_, scrollController) => FeedbackReviewModal(
            userId: userId,
            scrollController: scrollController,
          ),
        ),
      ),
    );
  }

  @override
  ConsumerState<FeedbackReviewModal> createState() => _FeedbackReviewModalState();
}

class _FeedbackReviewModalState extends ConsumerState<FeedbackReviewModal> {
  final TextEditingController _inputCtrl = TextEditingController();
  List<FeedbackRecord> _items = const [];
  bool _isLoading = true;
  bool _isSubmitting = false;
  String? _error;
  String _selectedFilter = 'all';
  String _submitCategory = 'research_request';
  int _submitRating = 1;

  static const _categories = <String, String>{
    'all': 'All',
    'research_request': 'Research Request',
    'daily_plan': 'Daily Plan',
    'today_banner': 'Today Screen',
    'bug_ui': 'Issue / UX',
    'general': 'General',
  };

  @override
  void initState() {
    super.initState();
    _loadHistory();
  }

  @override
  void dispose() {
    _inputCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadHistory() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final list = await ref
          .read(feedbackRepositoryProvider)
          .getFeedbackHistory(userId: widget.userId);
      if (!mounted) return;
      setState(() {
        _items = list;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _error = 'Unable to load feedback history: $e';
      });
    }
  }

  Future<void> _submit() async {
    final text = _inputCtrl.text.trim();
    if (text.isEmpty || _isSubmitting) return;
    setState(() {
      _isSubmitting = true;
      _error = null;
    });
    try {
      final created = await ref.read(feedbackRepositoryProvider).submitFeedback(
            userId: widget.userId,
            feedbackText: text,
            rating: _submitRating,
            category: _submitCategory,
          );
      if (!mounted) return;
      _inputCtrl.clear();
      setState(() {
        _items = [created, ..._items.where((r) => r.id != created.id)];
        _isSubmitting = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isSubmitting = false;
        _error = 'Could not submit feedback: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _selectedFilter == 'all'
        ? _items
        : _items.where((r) => r.category == _selectedFilter).toList();

    return Container(
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        top: 16,
        bottom: MediaQuery.of(context).viewInsets.bottom + 24,
      ),
      decoration: const BoxDecoration(
        color: NETokens.background,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              width: 40,
              height: 4,
              margin: const EdgeInsets.only(bottom: 12),
              decoration: BoxDecoration(
                color: const Color(0xFFCCD7D0),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          Text(
            'Your Feedback & Topic Requests',
            style: GoogleFonts.newsreader(
              fontSize: 20,
              fontWeight: FontWeight.w700,
              color: NETokens.primary,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Track what you have asked the Nutrient Earth research & product team to review.',
            style: GoogleFonts.manrope(fontSize: 12.5, color: NETokens.textSecondary),
          ),
          const SizedBox(height: 12),

          // Composer Box
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0xFFD5E2D8)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        key: const Key('feedback_category_select'),
                        value: _submitCategory,
                        decoration: const InputDecoration(
                          labelText: 'Category',
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                        items: _categories.entries
                            .where((e) => e.key != 'all')
                            .map((e) => DropdownMenuItem(
                                  value: e.key,
                                  child: Text(e.value, style: const TextStyle(fontSize: 12.5)),
                                ))
                            .toList(),
                        onChanged: (v) {
                          if (v != null) setState(() => _submitCategory = v);
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    ToggleButtons(
                      isSelected: [_submitRating == 1, _submitRating == -1],
                      borderRadius: BorderRadius.circular(10),
                      constraints: const BoxConstraints(minWidth: 38, minHeight: 36),
                      onPressed: (idx) => setState(() => _submitRating = idx == 0 ? 1 : -1),
                      children: const [
                        Icon(Icons.thumb_up_outlined, size: 16),
                        Icon(Icons.thumb_down_outlined, size: 16),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                TextField(
                  key: const Key('feedback_modal_input'),
                  controller: _inputCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    hintText: 'Request a nutrient study, report a plan timing issue, or share feedback...',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerRight,
                  child: FilledButton(
                    key: const Key('feedback_modal_submit_btn'),
                    style: FilledButton.styleFrom(
                      backgroundColor: NETokens.deepGreen,
                      foregroundColor: Colors.white,
                    ),
                    onPressed: _isSubmitting ? null : _submit,
                    child: _isSubmitting
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                          )
                        : const Text('Submit Feedback'),
                  ),
                ),
              ],
            ),
          ),

          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(
              _error!,
              style: const TextStyle(color: NETokens.error, fontSize: 12, fontWeight: FontWeight.w600),
            ),
          ],

          const SizedBox(height: 10),
          SizedBox(
            height: 34,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: _categories.entries.map((entry) {
                final selected = _selectedFilter == entry.key;
                return Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(
                    label: Text(entry.value, style: const TextStyle(fontSize: 11.5)),
                    selected: selected,
                    onSelected: (_) => setState(() => _selectedFilter = entry.key),
                  ),
                );
              }).toList(),
            ),
          ),
          const SizedBox(height: 8),

          Flexible(
            child: _isLoading
                ? const Center(child: CircularProgressIndicator(color: NETokens.deepGreen))
                : filtered.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(20),
                          child: Text(
                            'No submitted feedback in this category yet.',
                            style: GoogleFonts.manrope(fontSize: 13, color: NETokens.textSecondary),
                          ),
                        ),
                      )
                    : ListView.separated(
                        controller: widget.scrollController,
                        shrinkWrap: true,
                        itemCount: filtered.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 8),
                        itemBuilder: (_, idx) {
                          final r = filtered[idx];
                          final catLabel = _categories[r.category] ?? r.category;
                          return Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: const Color(0xFFD5E2D8)),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFEAF0EC),
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: Text(
                                        catLabel,
                                        style: const TextStyle(
                                          fontSize: 10.5,
                                          fontWeight: FontWeight.w700,
                                          color: NETokens.deepGreen,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Icon(
                                      r.rating == -1 ? Icons.thumb_down : Icons.thumb_up,
                                      size: 13,
                                      color: r.rating == -1 ? NETokens.error : NETokens.emerald,
                                    ),
                                    const Spacer(),
                                    Text(
                                      DateFormat('d MMM, h:mm a').format(r.createdAt.toLocal()),
                                      style: const TextStyle(fontSize: 10.5, color: NETokens.textMuted),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  r.feedbackText,
                                  style: GoogleFonts.manrope(fontSize: 13, color: NETokens.primary),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  r.statusLabel,
                                  style: const TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w600,
                                    color: Color(0xFF166534),
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
          ),
        ],
      ),
    );
  }
}
