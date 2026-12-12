import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../../core/design_system/tokens/ne_tokens.dart';
import '../../../../core/services/learn_repository.dart';

/// Daily Articles section: exactly five text-first article cards.
///
/// Articles come from [LearnRepository.fetchDailyArticles] (live Europe PMC
/// with a verified curated fallback). No images, videos, placeholder
/// previews, or additional article lists are rendered here.
class LearnTodaySection extends StatelessWidget {
  final List<LearnItem> items;
  final ValueChanged<LearnItem> onItemTap;

  /// Kept for source compatibility with existing callers. The daily
  /// section intentionally renders no "See all" affordance: it contains
  /// exactly the five daily article cards and nothing else.
  final VoidCallback? onSeeAllTap;

  /// When the current five-article set was generated (UTC), if known.
  final DateTime? articlesGeneratedAt;

  const LearnTodaySection({
    super.key,
    required this.items,
    required this.onItemTap,
    this.onSeeAllTap,
    this.articlesGeneratedAt,
  });

  @override
  Widget build(BuildContext context) {
    final displayItems = items
        .where((i) => i.type == LearnContentType.article)
        .take(5)
        .toList();

    return Container(
      decoration: BoxDecoration(
        color: NETokens.surface,
        borderRadius: BorderRadius.circular(NETokens.radiusXl),
        border: Border.all(color: NETokens.borderDefault),
        boxShadow: NETokens.cardShadow,
      ),
      padding: const EdgeInsets.all(18.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Daily articles',
            style: GoogleFonts.newsreader(
              fontSize: 22,
              fontWeight: FontWeight.w700,
              color: NETokens.primary,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            displayItems.isEmpty
                ? 'Evidence-backed articles matched to your goals.'
                : '${displayItems.length} evidence-backed article${displayItems.length == 1 ? '' : 's'} matched to your goals.',
            style: GoogleFonts.manrope(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: NETokens.textSecondary,
            ),
          ),
          const SizedBox(height: 14),
          for (var i = 0; i < displayItems.length; i++) ...[
            if (i > 0) const SizedBox(height: 10),
            _buildArticleCard(displayItems[i]),
          ],
          if (displayItems.isEmpty)
            Text(
              'No articles available right now.',
              style: GoogleFonts.manrope(
                fontSize: 12.5,
                color: NETokens.textSecondary,
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildArticleCard(LearnItem item) {
    return InkWell(
      onTap: () => onItemTap(item),
      borderRadius: BorderRadius.circular(NETokens.radiusLg),
      child: Container(
        width: double.infinity,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(NETokens.radiusLg),
          border: Border.all(color: NETokens.borderDefault),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFF0B2B26).withValues(alpha: 0.04),
              blurRadius: 6,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        padding: const EdgeInsets.all(14.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                  decoration: BoxDecoration(
                    color: const Color(0xFFC85A32),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    'ARTICLE',
                    style: GoogleFonts.manrope(
                      fontSize: 8,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                      letterSpacing: 0.4,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    item.categoryTag,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.manrope(
                      fontSize: 9,
                      fontWeight: FontWeight.w800,
                      color: const Color(0xFFC85A32),
                      letterSpacing: 0.5,
                    ),
                  ),
                ),
                Text(
                  item.readingTimeLabel,
                  style: GoogleFonts.manrope(
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                    color: NETokens.textMuted,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              item.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.newsreader(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: NETokens.primary,
                height: 1.25,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              item.description,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.manrope(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: NETokens.textSecondary,
                height: 1.35,
              ),
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.only(top: 8.0),
              decoration: const BoxDecoration(
                border: Border(top: BorderSide(color: Color(0xFFF1EBE0))),
              ),
              width: double.infinity,
              child: Text(
                item.provenanceLabel,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.manrope(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w600,
                  color: NETokens.textMuted,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
