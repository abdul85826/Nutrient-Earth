import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../core/design_system/components/back_priority.dart';
import '../../../../core/design_system/tokens/ne_tokens.dart';
import '../../../../core/services/learn_repository.dart';

class LearnDetailModal extends StatelessWidget {
  final LearnItem item;
  final VoidCallback? onAskAiTap;

  /// Attached by the hosting DraggableScrollableSheet for drag-to-dismiss.
  final ScrollController? scrollController;

  const LearnDetailModal({
    super.key,
    required this.item,
    this.onAskAiTap,
    this.scrollController,
  });

  static Future<void> show(
    BuildContext context,
    LearnItem item, {
    VoidCallback? onAskAiTap,
  }) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => KeyboardFirstPopScope(
        child: DraggableScrollableSheet(
          initialChildSize: 0.88,
          minChildSize: 0.4,
          maxChildSize: 0.97,
          expand: false,
          builder: (context, scrollController) => LearnDetailModal(
            item: item,
            onAskAiTap: onAskAiTap,
            scrollController: scrollController,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isVideo = item.type == LearnContentType.video;

    return Container(
      decoration: const BoxDecoration(
        color: NETokens.background,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      padding: const EdgeInsets.only(top: 12.0),
      child: SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Drag Handle
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: NETokens.borderDefault,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 16),

            Flexible(
              child: SingleChildScrollView(
                controller: scrollController,
                padding: const EdgeInsets.symmetric(horizontal: 20.0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Media Header Banner (video only). Articles are
                    // text-first: no demo/placeholder imagery is shown.
                    if (isVideo)
                      Stack(
                        children: [
                          Container(
                            height: 160,
                            width: double.infinity,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(16),
                              color: const Color(0xFFEAE5D8),
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: Image.asset(
                              item.thumbnailAsset,
                              fit: BoxFit.cover,
                              errorBuilder: (context, error, stackTrace) => Container(
                                color: const Color(0xFFEAE5D8),
                                child: const Icon(Icons.play_circle_outline_rounded, size: 40, color: NETokens.primary),
                              ),
                            ),
                          ),
                          Positioned.fill(
                            child: Center(
                              child: Container(
                                width: 44,
                                height: 44,
                                decoration: BoxDecoration(
                                  color: const Color(0xFF051F20).withValues(alpha: 0.8),
                                  shape: BoxShape.circle,
                                ),
                                child: const Icon(
                                  Icons.play_arrow_rounded,
                                  color: Colors.white,
                                  size: 28,
                                ),
                              ),
                            ),
                          ),
                        ],
                      )
                    else
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(16),
                          color: const Color(0xFFEEF3EE),
                          border: Border.all(color: NETokens.borderDefault),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.menu_book_rounded,
                                size: 28, color: NETokens.primary),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                item.sourceName,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.manrope(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: NETokens.primary,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              item.readingTimeLabel,
                              style: GoogleFonts.manrope(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: NETokens.textMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    const SizedBox(height: 14),

                    // Badges
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: isVideo ? NETokens.emerald : const Color(0xFFC85A32),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            isVideo ? 'VIDEO • ${item.duration}' : 'ARTICLE',
                            style: GoogleFonts.manrope(
                              fontSize: 9,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                              letterSpacing: 0.5,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(4),
                            border: Border.all(color: NETokens.borderDefault),
                          ),
                          child: Text(
                            item.categoryTag,
                            style: GoogleFonts.manrope(
                              fontSize: 9,
                              fontWeight: FontWeight.w800,
                              color: isVideo ? NETokens.emerald : const Color(0xFFC85A32),
                            ),
                          ),
                        ),
                        const Spacer(),
                        Text(
                          item.publishedDate,
                          style: GoogleFonts.manrope(
                            fontSize: 11,
                            fontWeight: FontWeight.w500,
                            color: NETokens.textMuted,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),

                    // Title
                    Text(
                      item.title,
                      style: GoogleFonts.newsreader(
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                        color: NETokens.primary,
                        height: 1.25,
                      ),
                    ),
                    const SizedBox(height: 8),

                    // Source Attribution
                    Row(
                      children: [
                        const Icon(Icons.verified_outlined, size: 14, color: NETokens.emerald),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            item.provenanceLabel,
                            style: GoogleFonts.manrope(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: NETokens.textSecondary,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),

                    // Description Card
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: NETokens.borderDefault),
                      ),
                      child: Text(
                        item.description,
                        style: GoogleFonts.manrope(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w500,
                          color: NETokens.primary,
                          height: 1.4,
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),

                    // Key Takeaways
                    if (item.keyTakeaways.isNotEmpty) ...[
                      Text(
                        'EVIDENCE-BASED KEY TAKEAWAYS',
                        style: GoogleFonts.manrope(
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          color: NETokens.textSecondary,
                          letterSpacing: 0.8,
                        ),
                      ),
                      const SizedBox(height: 8),
                      for (final takeaway in item.keyTakeaways)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 6.0),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Padding(
                                padding: EdgeInsets.only(top: 4.0),
                                child: Icon(Icons.check_circle_outline_rounded,
                                    size: 15, color: NETokens.emerald),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  takeaway,
                                  style: GoogleFonts.manrope(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                    color: NETokens.primary,
                                    height: 1.35,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                    const SizedBox(height: 16),

                    // Study Limitations & Evidence Scope
                    Container(
                      key: const Key('learn_detail_limitations_box'),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFEF9EE),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: const Color(0xFFFDE68A)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Icon(
                                Icons.info_outline_rounded,
                                size: 15,
                                color: Color(0xFF92400E),
                              ),
                              const SizedBox(width: 6),
                              Text(
                                'STUDY LIMITATIONS & CONTEXT',
                                style: GoogleFonts.manrope(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w800,
                                  color: const Color(0xFF92400E),
                                  letterSpacing: 0.7,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 5),
                          Text(
                            item.effectiveStudyLimitations,
                            style: GoogleFonts.manrope(
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                              color: const Color(0xFF78350F),
                              height: 1.38,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                ),
              ),
            ),

            // Pinned Action Buttons (always visible on compact viewports)
            Container(
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 16),
              decoration: const BoxDecoration(
                color: NETokens.background,
                border: Border(
                  top: BorderSide(color: NETokens.borderDefault, width: 0.75),
                ),
              ),
              child: Row(
                children: [
                  if (item.externalSourceUri != null)
                    Expanded(
                      child: OutlinedButton.icon(
                        key: const Key('learn_detail_open_source_btn'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: NETokens.primary,
                          side: const BorderSide(color: NETokens.borderDefault),
                          backgroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 10),
                        ),
                        icon: const Icon(Icons.open_in_new_rounded, size: 16),
                        label: Text(
                          'Read Verified Study',
                          style: GoogleFonts.manrope(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        onPressed: () async {
                          final uri = item.externalSourceUri;
                          if (uri == null) return;
                          await launchUrl(uri, mode: LaunchMode.externalApplication);
                        },
                      ),
                    ),
                  if (item.externalSourceUri != null && onAskAiTap != null)
                    const SizedBox(width: 10),
                  if (onAskAiTap != null)
                    Expanded(
                      child: FilledButton.icon(
                        key: const Key('learn_detail_ask_ai_btn'),
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFF0B2B26),
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 10),
                        ),
                        icon: const Icon(Icons.auto_awesome_outlined, size: 16),
                        label: Text(
                          'Explore with AI',
                          style: GoogleFonts.manrope(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        onPressed: () {
                          Navigator.of(context).pop();
                          onAskAiTap!();
                        },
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
