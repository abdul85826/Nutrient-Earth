import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../../core/design_system/tokens/ne_tokens.dart';

class ResearchSearchBar extends StatefulWidget {
  final ValueChanged<String> onSubmit;
  final VoidCallback? onCameraTap;
  final VoidCallback? onVoiceTap;
  final bool isLoading;
  final List<String> suggestions;

  const ResearchSearchBar({
    super.key,
    required this.onSubmit,
    this.onCameraTap,
    this.onVoiceTap,
    this.isLoading = false,
    this.suggestions = const [
      'Is my diet right for my goal?',
      'Improve my recovery',
      'How to get food right?',
    ],
  });

  @override
  State<ResearchSearchBar> createState() => _ResearchSearchBarState();
}

class _ResearchSearchBarState extends State<ResearchSearchBar> {
  final TextEditingController _controller = TextEditingController();
  final FocusNode _focusNode = FocusNode();

  void _handleSubmitted() {
    if (widget.isLoading) return;
    final text = _controller.text.trim();
    if (text.isNotEmpty) {
      widget.onSubmit(text);
      _controller.clear();
      _focusNode.unfocus();
    }
  }

  void _setSuggestion(String text) {
    if (widget.isLoading) return;
    _controller.text = text;
    widget.onSubmit(text);
    _focusNode.unfocus();
  }

  @override
  void dispose() {
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Heading
        Text(
          'Get answers. Know the evidence. Make better choices.',
          style: GoogleFonts.newsreader(
            fontSize: 25,
            fontWeight: FontWeight.w700,
            color: NETokens.primary,
            height: 1.15,
            letterSpacing: -0.4,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          'Understand what works for your goals, what suits you, and why.',
          style: GoogleFonts.manrope(
            fontSize: 13.5,
            fontWeight: FontWeight.w500,
            color: NETokens.textSecondary,
            height: 1.3,
          ),
        ),
        const SizedBox(height: 12),

        // Search Input Bar Container
        Container(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(NETokens.radiusFull),
            border: Border.all(color: const Color(0xFFD5E2D8), width: 1.2),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF0B2B26).withValues(alpha: 0.04),
                blurRadius: 8,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          padding: const EdgeInsets.only(left: 6.0, right: 6.0, top: 4.0, bottom: 4.0),
          child: Row(
            children: [
              // Camera button
              IconButton(
                icon: const Icon(Icons.camera_alt_outlined, color: NETokens.primary, size: 22),
                tooltip: 'Scan label or meal',
                onPressed: widget.onCameraTap,
              ),

              // Search TextField
              Expanded(
                child: TextField(
                  controller: _controller,
                  focusNode: _focusNode,
                  onTapOutside: (_) => _focusNode.unfocus(),
                  textInputAction: TextInputAction.search,
                  onSubmitted: (_) => _handleSubmitted(),
                  style: GoogleFonts.manrope(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: NETokens.primary,
                  ),
                  decoration: InputDecoration(
                    hintText: 'Ask about food, fitness...',
                    hintStyle: GoogleFonts.manrope(
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                      color: NETokens.textMuted,
                    ),
                    border: InputBorder.none,
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(vertical: 8.0, horizontal: 4.0),
                  ),
                ),
              ),

              // Voice microphone button
              IconButton(
                icon: const Icon(Icons.mic_none_rounded, color: NETokens.emerald, size: 22),
                tooltip: 'Voice inquiry',
                onPressed: widget.onVoiceTap,
              ),

              // Submit upward arrow button
              InkWell(
                onTap: widget.isLoading ? null : _handleSubmitted,
                borderRadius: BorderRadius.circular(NETokens.radiusFull),
                child: Container(
                  width: 34,
                  height: 34,
                  decoration: const BoxDecoration(
                    color: NETokens.deepGreen,
                    shape: BoxShape.circle,
                  ),
                  child: Center(
                    child: widget.isLoading
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                            ),
                          )
                        : const Icon(
                            Icons.arrow_upward_rounded,
                            color: Colors.white,
                            size: 18,
                          ),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),

        // Suggested Chips (profile-personalized when provided by the host)
        if (widget.suggestions.isNotEmpty)
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (var i = 0; i < widget.suggestions.length && i < 3; i++) ...[
                  _buildSuggestedChip(
                    widget.suggestions[i],
                    onTap: () => _setSuggestion(widget.suggestions[i]),
                  ),
                  if (i < widget.suggestions.length - 1) const SizedBox(width: 8),
                ],
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildSuggestedChip(String label, {required VoidCallback onTap}) {
    return InkWell(
      onTap: widget.isLoading ? null : onTap,
      borderRadius: BorderRadius.circular(NETokens.radiusFull),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12.0, vertical: 7.0),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(NETokens.radiusFull),
          border: Border.all(color: const Color(0xFFD5E2D8)),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFF0B2B26).withValues(alpha: 0.02),
              blurRadius: 4,
              offset: const Offset(0, 1),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.search_rounded, size: 14, color: NETokens.emerald),
            const SizedBox(width: 6),
            Text(
              label,
              style: GoogleFonts.manrope(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: NETokens.primary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
