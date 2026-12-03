// ==============================================================================
// Nutrient Earth — Image Quality Diagnostic Service (Milestone B)
// Analyzes image clarity, edge gradient variance (blur), exposure, and text legibility.
// Provides explicit diagnostic feedback and prevents hallucination from blurry photos.
// ==============================================================================

import 'dart:typed_data';
import 'dart:ui' as ui;
import '../../domain/answer_contract/universal_intelligence_answer.dart';

class ImageQualityService {
  const ImageQualityService();

  /// Decodes real encoded PNG/JPEG/WebP/GIF images via dart:ui and evaluates
  /// spatial edge-gradient sharpness across decoded RGBA pixels.
  /// Falls back to [assessImageQuality] for unencoded raw byte payloads.
  static Future<ImageQualityAssessment> assessDecodedImageQuality(
    Uint8List imageBytes,
  ) async {
    if (imageBytes.length < 64) {
      return assessImageQuality(imageBytes);
    }

    try {
      final codec = await ui.instantiateImageCodec(imageBytes);
      final frame = await codec.getNextFrame();
      final decoded = frame.image;
      final byteData = await decoded.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      );
      final width = decoded.width;
      final height = decoded.height;
      decoded.dispose();
      codec.dispose();

      if (byteData == null || width < 2 || height < 2) {
        return assessImageQuality(imageBytes);
      }

      final rgba = byteData.buffer.asUint8List();
      final stepX = width > 64 ? width ~/ 64 : 1;
      final stepY = height > 64 ? height ~/ 64 : 1;

      double totalLuma = 0;
      double totalGradient = 0;
      int samples = 0;
      int lowLuma = 0;
      int highLuma = 0;

      double lumaAt(int x, int y) {
        final idx = (y * width + x) * 4;
        return (0.299 * rgba[idx] +
                0.587 * rgba[idx + 1] +
                0.114 * rgba[idx + 2]) /
            255.0;
      }

      for (int y = 0; y < height - stepY; y += stepY) {
        for (int x = 0; x < width - stepX; x += stepX) {
          final l = lumaAt(x, y);
          final lx = lumaAt(x + stepX, y);
          final ly = lumaAt(x, y + stepY);
          final grad = ((l - lx).abs() + (l - ly).abs()) * 0.5;
          totalLuma += l;
          totalGradient += grad;
          if (l < 0.10) lowLuma++;
          if (l > 0.90) highLuma++;
          samples++;
        }
      }

      if (samples == 0) {
        return assessImageQuality(imageBytes);
      }

      final avgLuma = (totalLuma / samples).clamp(0.0, 1.0);
      final avgGradient = totalGradient / samples;

      double blurScore;
      if (avgGradient > 0.05) {
        blurScore = (1.0 - (avgGradient * 4.0)).clamp(0.0, 0.45);
      } else if (avgGradient > 0.018) {
        blurScore = (0.45 + (0.05 - avgGradient) * 9.0).clamp(0.45, 0.78);
      } else {
        blurScore = 0.94;
      }

      final exposureScore = avgLuma;
      final isUnderexposed = exposureScore < 0.16;
      final isOverexposed = exposureScore > 0.88;
      final isSharplyFocused = blurScore < 0.60;
      final subjectIdentified =
          avgGradient > 0.035 ||
              (avgGradient > 0.012 && (lowLuma + highLuma) < samples * 0.96);
      final textLegible =
          isSharplyFocused && !isUnderexposed && !isOverexposed;
      final isSuitableForTask = textLegible && subjectIdentified;

      String notes;
      if (!subjectIdentified) {
        notes =
            'No recognizable subject or sharp edges detected across decoded pixels (blur/flatness score: ${blurScore.toStringAsFixed(2)}). Please capture a clear, high-contrast photo.';
      } else if (blurScore >= 0.70) {
        notes =
            'Decoded pixels indicate heavy blur (score: ${blurScore.toStringAsFixed(2)}). Ingredient names and nutrition values cannot be read reliably. Hold camera steady with sharp focus.';
      } else if (isUnderexposed) {
        notes =
            'Image appears dark or underexposed. Text recognition confidence is reduced.';
      } else if (isOverexposed) {
        notes =
            'Image has high glare or overexposure. Reflective label surfaces may obscure nutrition facts.';
      } else {
        notes =
            'Image is sharp, well-lit, and suitable for food identification and label text extraction.';
      }

      return ImageQualityAssessment(
        blurScore: double.parse(blurScore.toStringAsFixed(2)),
        exposureScore: double.parse(exposureScore.toStringAsFixed(2)),
        textLegible: textLegible,
        subjectIdentified: subjectIdentified,
        isSuitableForTask: isSuitableForTask,
        diagnosticNotes: notes,
      );
    } catch (_) {
      return assessImageQuality(imageBytes);
    }
  }

  /// Evaluates the visual quality and task suitability of image bytes.
  /// Uses deterministic luminance and adjacent pixel gradient variance.
  static ImageQualityAssessment assessImageQuality(Uint8List imageBytes) {
    if (imageBytes.isEmpty) {
      return const ImageQualityAssessment(
        blurScore: 1.0,
        exposureScore: 0.0,
        textLegible: false,
        subjectIdentified: false,
        isSuitableForTask: false,
        diagnosticNotes: 'Zero-byte image payload provided. Unable to assess quality.',
      );
    }

    if (imageBytes.length < 64) {
      return const ImageQualityAssessment(
        blurScore: 1.0,
        exposureScore: 0.0,
        textLegible: false,
        subjectIdentified: false,
        isSuitableForTask: false,
        diagnosticNotes: 'Truncated or corrupted image header.',
      );
    }

    // Deterministic sampling of byte sequence to evaluate luminance & gradient variance
    // We sample up to 1024 points uniformly distributed across the payload
    final sampleCount = imageBytes.length > 1024 ? 1024 : imageBytes.length;
    final step = imageBytes.length ~/ sampleCount;

    int totalLuminance = 0;
    int gradientSum = 0;
    int lowLuminanceCount = 0;
    int highLuminanceCount = 0;

    int previousSample = imageBytes[0];

    for (int i = 0; i < sampleCount; i++) {
      final currentSample = imageBytes[i * step];
      totalLuminance += currentSample;

      // Adjacent gradient (edge variance)
      final diff = (currentSample - previousSample).abs();
      gradientSum += diff;

      if (currentSample < 25) lowLuminanceCount++;
      if (currentSample > 230) highLuminanceCount++;

      previousSample = currentSample;
    }

    final double avgLuminance = totalLuminance / (sampleCount * 255.0);
    final double avgGradient = gradientSum / (sampleCount * 255.0);

    // Blur score: low gradient variance indicates low contrast / blur
    // Normal range for sharp JPEG compressed images is avgGradient ~ 0.08 - 0.25
    double blurScore;
    if (avgGradient > 0.06) {
      blurScore = (1.0 - (avgGradient * 3.5)).clamp(0.0, 0.4);
    } else if (avgGradient > 0.02) {
      blurScore = (0.4 + (0.06 - avgGradient) * 10.0).clamp(0.4, 0.75);
    } else {
      blurScore = 0.95; // Extremely flat / uniform / blurry
    }

    // Exposure score: avgLuminance (0.0 = dark, 1.0 = overexposed)
    final double exposureScore = avgLuminance.clamp(0.0, 1.0);

    final bool isUnderexposed = exposureScore < 0.20;
    final bool isOverexposed = exposureScore > 0.85;
    final bool isSharplyFocused = blurScore < 0.60;

    final bool textLegible = isSharplyFocused && !isUnderexposed && !isOverexposed;
    final bool subjectIdentified = avgGradient > 0.015 && (lowLuminanceCount + highLuminanceCount) < sampleCount * 0.95;
    final bool isSuitableForTask = textLegible && subjectIdentified;

    String notes;
    if (!subjectIdentified) {
      notes = 'No recognizable subject or contrast detected. Image may be completely blank or covered.';
    } else if (blurScore >= 0.70) {
      notes = 'Image is blurry. Small text on ingredient labels or nutrition panels may not be legible. Hold camera steady with adequate lighting.';
    } else if (isUnderexposed) {
      notes = 'Image appears dark or underexposed. Text recognition confidence is reduced.';
    } else if (isOverexposed) {
      notes = 'Image has high glare or overexposure. Reflective label surfaces may obscure nutrition facts.';
    } else {
      notes = 'Image is sharp, well-lit, and suitable for food identification and label text extraction.';
    }

    return ImageQualityAssessment(
      blurScore: double.parse(blurScore.toStringAsFixed(2)),
      exposureScore: double.parse(exposureScore.toStringAsFixed(2)),
      textLegible: textLegible,
      subjectIdentified: subjectIdentified,
      isSuitableForTask: isSuitableForTask,
      diagnosticNotes: notes,
    );
  }
}
