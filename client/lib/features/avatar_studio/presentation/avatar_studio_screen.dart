// ==============================================================================
// AI Super Avatar Studio (separate feature screen)
//
// Lets a signed-in, consenting user describe a companion avatar. Generation
// runs server-side (avatar-studio Edge Function); the result is stored in
// the user's own Storage folder and linked to their profile. On any failure
// the screen says so honestly and offers Retry — it never substitutes a
// placeholder image, stock photo, or fabricated result.
// ==============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../core/design_system/tokens/ne_tokens.dart';
import '../../../core/services/profile_repository.dart';
import '../application/avatar_studio_service.dart';

class AvatarStudioScreen extends ConsumerStatefulWidget {
  const AvatarStudioScreen({super.key});

  @override
  ConsumerState<AvatarStudioScreen> createState() => _AvatarStudioScreenState();
}

class _AvatarStudioScreenState extends ConsumerState<AvatarStudioScreen> {
  final TextEditingController _promptController = TextEditingController();
  String _skinTone = '#E0AC69';
  bool _isGenerating = false;
  String? _error;
  AvatarStudioResult? _result;

  static const List<(String, String)> _skinTones = [
    ('#F6E3CE', 'Very light'),
    ('#EAC9A8', 'Light'),
    ('#E0AC69', 'Medium'),
    ('#C68642', 'Tan'),
    ('#8D5524', 'Brown'),
    ('#5C3836', 'Deep'),
  ];

  static const List<String> _ideas = [
    'Calm botanist companion in a deep-green linen shirt, holding a small herb sprig',
    'Cheerful morning guide in a cream sweater with a satchel of fresh produce',
    'Serene meditation companion in soft teal layers, eyes gently closed',
  ];

  Future<void> _generate() async {
    if (_isGenerating) return;
    final prompt = _promptController.text.trim();
    if (prompt.isEmpty) {
      setState(() => _error = 'Describe your avatar first — a sentence is enough.');
      return;
    }
    setState(() {
      _isGenerating = true;
      _error = null;
    });
    try {
      final result = await ref.read(avatarStudioServiceProvider).generate(
            prompt: prompt,
            skinTone: _skinTone,
          );
      if (!mounted) return;
      ref.invalidate(currentProfileProvider);
      setState(() {
        _result = result;
        _isGenerating = false;
      });
    } on AvatarStudioException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _isGenerating = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = 'Avatar generation failed. Please try again.';
        _isGenerating = false;
      });
    }
  }

  @override
  void dispose() {
    _promptController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final result = _result;
    return Scaffold(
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
              context.go('/profile');
            }
          },
        ),
        title: Text(
          'Avatar Studio',
          style: GoogleFonts.newsreader(
            fontSize: 20,
            fontWeight: FontWeight.w700,
            color: NETokens.primary,
          ),
        ),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Describe the companion you would like. Generation happens securely on Nutrient Earth servers — your image key never leaves the server.',
              style: GoogleFonts.manrope(
                fontSize: 13,
                color: NETokens.textSecondary,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 16),
            if (result != null && result.publicUrl != null) ...[
              ClipRRect(
                key: const Key('avatar_studio_result_image'),
                borderRadius: BorderRadius.circular(20),
                child: Image.network(
                  result.publicUrl!,
                  height: 280,
                  width: double.infinity,
                  fit: BoxFit.cover,
                  errorBuilder: (context, error, stackTrace) => Container(
                    height: 280,
                    color: const Color(0xFFEEF3EE),
                    child: const Center(
                      child: Text(
                        'Your avatar was generated and saved to your profile.\nIt will appear in your companion area shortly.',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Text(
                'Saved to your profile as your companion avatar.',
                style: GoogleFonts.manrope(
                  fontSize: 12,
                  color: NETokens.textMuted,
                ),
              ),
              const SizedBox(height: 18),
            ],
            Text(
              'Skin tone',
              style: GoogleFonts.manrope(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: NETokens.primary,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final (tone, label) in _skinTones)
                  ChoiceChip(
                    key: Key('avatar_studio_tone_$tone'),
                    label: Text(label),
                    selected: _skinTone == tone,
                    showCheckmark: false,
                    onSelected: (_) => setState(() => _skinTone = tone),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            TextField(
              key: const Key('avatar_studio_prompt_field'),
              controller: _promptController,
              maxLines: 3,
              maxLength: 500,
              enabled: !_isGenerating,
              decoration: InputDecoration(
                labelText: 'Describe your companion',
                hintText: 'e.g. Warm illustrated botanist guide in earthy linen…',
                filled: true,
                fillColor: Colors.white,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
            ),
            const SizedBox(height: 10),
            Text(
              'Ideas',
              style: GoogleFonts.manrope(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: NETokens.textMuted,
              ),
            ),
            const SizedBox(height: 6),
            for (final idea in _ideas)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: _isGenerating
                      ? null
                      : () => setState(() => _promptController.text = idea),
                  child: Text(idea),
                ),
              ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Container(
                key: const Key('avatar_studio_error'),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFFBEAEA),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFE3B4B4)),
                ),
                child: Text(
                  _error!,
                  style: GoogleFonts.manrope(
                    fontSize: 12.5,
                    color: NETokens.error,
                    height: 1.4,
                  ),
                ),
              ),
            ],
            const SizedBox(height: 18),
            SizedBox(
              height: 52,
              child: FilledButton(
                key: const Key('avatar_studio_generate_btn'),
                onPressed: _isGenerating ? null : _generate,
                style: FilledButton.styleFrom(
                  backgroundColor: NETokens.deepGreen,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                child: _isGenerating
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : Text(
                        result == null ? 'Generate avatar' : 'Generate another',
                        style: GoogleFonts.manrope(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
