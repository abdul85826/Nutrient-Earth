// ==============================================================================
// Nutrient Earth — Character Silhouette & Vitality Painter
// Renders the permanent, immutable character identity with procedural vitality:
// sinusoidal breathing, irregular natural blinks, facial expressions, and props.
// ==============================================================================

import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../domain/entities/avatar_identity.dart';
import '../../domain/entities/avatar_appearance.dart';
import '../../domain/entities/avatar_behaviour.dart';
import '../../domain/entities/world_state.dart';

class CharacterSilhouettePainter extends CustomPainter {
  final AvatarIdentity identity;
  final AvatarAppearance appearance;
  final AvatarBehaviour behaviour;
  final WorldState world;
  final double animationTimeSeconds;

  const CharacterSilhouettePainter({
    required this.identity,
    required this.appearance,
    required this.behaviour,
    required this.world,
    required this.animationTimeSeconds,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2.0;
    final cy = size.height / 2.0;

    // 1. Procedural Breathing Kinematics
    // Natural sinusoidal respiratory movement
    final double breathingPeriodSeconds = 60.0 / behaviour.breathingRateBpm;
    final double breathingPhase = (animationTimeSeconds % breathingPeriodSeconds) / breathingPeriodSeconds;
    // Inhalation is slightly shorter than exhalation (natural 1:1.3 ratio)
    final double breathCycle = math.sin(breathingPhase * 2.0 * math.pi);
    final double chestYOffset = -breathCycle * 1.8; // Chest expands upward by up to 1.8px
    final double shoulderWidthExpansion = breathCycle * 0.8;

    // 2. Procedural Natural Blinking Cycle
    // Blinks every ~4s with a 140ms duration
    final double blinkCycleDuration = behaviour.blinkFrequencySeconds;
    final double timeInBlinkCycle = animationTimeSeconds % blinkCycleDuration;
    bool isBlinking = timeInBlinkCycle < 0.14 && behaviour.gaze != EyeGazeState.softlyClosed;
    if (behaviour.gaze == EyeGazeState.softlyClosed) {
      isBlinking = true;
    }

    // 3. Head Tilt & Micro-Saccade
    final double headTiltRad = (behaviour.headTiltDegrees + math.sin(animationTimeSeconds * 0.3) * 0.8) * math.pi / 180.0;

    // Resolve Colors
    final Color skinColor = _parseColor(identity.skinToneHex, const Color(0xFFE0AC69));
    final Color shadowSkinColor = Color.lerp(skinColor, const Color(0xFF1B2C24), 0.22)!;
    final Color hairColor = _parseColor(identity.hairColorHex, const Color(0xFF1B1C19));
    final Color clothingColor = _parseColor(appearance.clothingColorHex, const Color(0xFF0B2B26));
    final Color eyeColor = _parseColor(identity.eyeColorHex, const Color(0xFF2C1E14));

    // 4. Draw Torso & Clothing
    _drawTorso(
      canvas: canvas,
      cx: cx,
      cy: cy,
      size: size,
      chestYOffset: chestYOffset,
      shoulderExpansion: shoulderWidthExpansion,
      clothingColor: clothingColor,
      clothing: appearance.clothing,
    );

    // 5. Draw Neck & Throat
    _drawNeck(
      canvas: canvas,
      cx: cx,
      cy: cy,
      chestYOffset: chestYOffset,
      skinColor: skinColor,
      shadowSkinColor: shadowSkinColor,
    );

    // 6. Draw Head & Face with Head Tilt
    canvas.save();
    canvas.translate(cx, cy - 8.0 + chestYOffset * 0.4);
    canvas.rotate(headTiltRad);

    _drawHeadAndFace(
      canvas: canvas,
      identity: identity,
      behaviour: behaviour,
      skinColor: skinColor,
      hairColor: hairColor,
      eyeColor: eyeColor,
      isBlinking: isBlinking,
      time: animationTimeSeconds,
    );

    canvas.restore();

    // 7. Draw Hand Attachments / Props
    _drawHandAttachments(
      canvas: canvas,
      cx: cx,
      cy: cy,
      size: size,
      appearance: appearance,
      time: animationTimeSeconds,
      chestYOffset: chestYOffset,
    );
  }

  void _drawTorso({
    required Canvas canvas,
    required double cx,
    required double cy,
    required Size size,
    required double chestYOffset,
    required double shoulderExpansion,
    required Color clothingColor,
    required ClothingType clothing,
  }) {
    final double leftShoulderX = cx - 36.0 * identity.shoulderWidthRatio - shoulderExpansion;
    final double rightShoulderX = cx + 36.0 * identity.shoulderWidthRatio + shoulderExpansion;
    final double shoulderY = cy + 22.0 + chestYOffset;

    final torsoPath = Path()
      ..moveTo(cx - 45.0, size.height + 4.0)
      ..lineTo(leftShoulderX, shoulderY + 4.0)
      ..quadraticBezierTo(leftShoulderX + 6.0, shoulderY - 4.0, cx - 14.0, shoulderY - 2.0)
      ..lineTo(cx + 14.0, shoulderY - 2.0)
      ..quadraticBezierTo(rightShoulderX - 6.0, shoulderY - 4.0, rightShoulderX, shoulderY + 4.0)
      ..lineTo(cx + 45.0, size.height + 4.0)
      ..close();

    final clothingPaint = Paint()..color = clothingColor;
    canvas.drawPath(torsoPath, clothingPaint);

    // Subtle clothing folds & collar styling
    final collarPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.15)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;

    if (clothing == ClothingType.organicKurta) {
      // Mandarin / Bandhgala vertical placket
      canvas.drawLine(Offset(cx, shoulderY - 2.0), Offset(cx, cy + 42.0), collarPaint);
      canvas.drawLine(Offset(cx - 10.0, shoulderY), Offset(cx, shoulderY + 8.0), collarPaint);
      canvas.drawLine(Offset(cx + 10.0, shoulderY), Offset(cx, shoulderY + 8.0), collarPaint);
    } else if (clothing == ClothingType.knitSweater) {
      // Cozy ribbed crew neck
      final crewPath = Path()
        ..moveTo(cx - 13.0, shoulderY - 3.0)
        ..quadraticBezierTo(cx, shoulderY + 8.0, cx + 13.0, shoulderY - 3.0);
      canvas.drawPath(crewPath, collarPaint..strokeWidth = 2.4);
    } else if (clothing == ClothingType.activeTee) {
      // Athletic sport crew & shoulder seam
      canvas.drawArc(
        Rect.fromCenter(center: Offset(cx, shoulderY), width: 24.0, height: 12.0),
        0.0,
        math.pi,
        false,
        collarPaint..strokeWidth = 1.5,
      );
    } else if (clothing == ClothingType.meditationRobes) {
      // Draped diagonal wrap robe
      canvas.drawLine(
        Offset(cx - 14.0, shoulderY - 2.0),
        Offset(cx + 16.0, cy + 44.0),
        collarPaint..strokeWidth = 1.8,
      );
      canvas.drawLine(
        Offset(cx + 14.0, shoulderY - 2.0),
        Offset(cx - 4.0, shoulderY + 18.0),
        collarPaint..strokeWidth = 1.4,
      );
    } else if (clothing == ClothingType.loungewear) {
      // Soft wide scoop neckline
      final scoopPath = Path()
        ..moveTo(cx - 14.0, shoulderY - 2.0)
        ..quadraticBezierTo(cx, shoulderY + 14.0, cx + 14.0, shoulderY - 2.0);
      canvas.drawPath(scoopPath, collarPaint..strokeWidth = 1.4);
    } else {
      // Linen shirt classic tailored neckline
      final vNeckPath = Path()
        ..moveTo(cx - 12.0, shoulderY - 2.0)
        ..quadraticBezierTo(cx, shoulderY + 12.0, cx + 12.0, shoulderY - 2.0);
      canvas.drawPath(vNeckPath, collarPaint);
    }

    // Layered outerwear (if selected)
    _drawOuterwearLayer(
      canvas: canvas,
      cx: cx,
      shoulderY: shoulderY,
      leftShoulderX: leftShoulderX,
      rightShoulderX: rightShoulderX,
      bottomY: size.height + 4.0,
    );
  }

  void _drawOuterwearLayer({
    required Canvas canvas,
    required double cx,
    required double shoulderY,
    required double leftShoulderX,
    required double rightShoulderX,
    required double bottomY,
  }) {
    if (appearance.outerwear == OuterwearType.none) return;
    final outerColor = _parseColor(
      appearance.outerwearColorHex,
      switch (appearance.outerwear) {
        OuterwearType.lightCardigan => const Color(0xFF4A6B5D),
        OuterwearType.thermalJacket => const Color(0xFF1F362E),
        OuterwearType.traditionalShawl => const Color(0xFF8B4A32),
        OuterwearType.rainWindbreaker => const Color(0xFF284852),
        OuterwearType.none => const Color(0xFF4A6B5D),
      },
    );
    final outerPaint = Paint()..color = outerColor.withValues(alpha: 0.92);

    if (appearance.outerwear == OuterwearType.traditionalShawl) {
      // Draped woven shawl across shoulders and torso
      final shawl = Path()
        ..moveTo(leftShoulderX, shoulderY + 4.0)
        ..quadraticBezierTo(cx - 8.0, shoulderY + 28.0, cx - 22.0, bottomY)
        ..lineTo(leftShoulderX - 6.0, bottomY)
        ..close();
      final rightShawl = Path()
        ..moveTo(rightShoulderX, shoulderY + 4.0)
        ..quadraticBezierTo(cx + 8.0, shoulderY + 24.0, cx + 18.0, bottomY)
        ..lineTo(rightShoulderX + 6.0, bottomY)
        ..close();
      canvas.drawPath(shawl, outerPaint);
      canvas.drawPath(rightShawl, outerPaint);
      return;
    }

    // Open cardigan, thermal jacket, or windbreaker lapels
    final leftPanel = Path()
      ..moveTo(cx - 43.0, bottomY)
      ..lineTo(leftShoulderX, shoulderY + 3.0)
      ..lineTo(cx - 12.0, shoulderY - 1.0)
      ..lineTo(cx - 7.0, bottomY)
      ..close();
    final rightPanel = Path()
      ..moveTo(cx + 43.0, bottomY)
      ..lineTo(rightShoulderX, shoulderY + 3.0)
      ..lineTo(cx + 12.0, shoulderY - 1.0)
      ..lineTo(cx + 7.0, bottomY)
      ..close();
    canvas.drawPath(leftPanel, outerPaint);
    canvas.drawPath(rightPanel, outerPaint);
  }

  void _drawNeck({
    required Canvas canvas,
    required double cx,
    required double cy,
    required double chestYOffset,
    required Color skinColor,
    required Color shadowSkinColor,
  }) {
    const double neckWidth = 16.0;
    const double neckHeight = 18.0;
    final neckRect = Rect.fromCenter(
      center: Offset(cx, cy + 12.0 + chestYOffset * 0.6),
      width: neckWidth,
      height: neckHeight,
    );

    // Base neck skin
    final neckPaint = Paint()..color = skinColor;
    canvas.drawRect(neckRect, neckPaint);

    // Ambient Occlusion shadow under jaw
    final shadowPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [shadowSkinColor.withValues(alpha: 0.65), Colors.transparent],
      ).createShader(neckRect);
    canvas.drawRect(neckRect, shadowPaint);
  }

  void _drawHeadAndFace({
    required Canvas canvas,
    required AvatarIdentity identity,
    required AvatarBehaviour behaviour,
    required Color skinColor,
    required Color hairColor,
    required Color eyeColor,
    required bool isBlinking,
    required double time,
  }) {
    // 1. Face Geometry
    double jawWidth = 18.5 * identity.jawWidthRatio;
    double headHeight = 25.0;
    double jawCurveFactor = 1.05;
    switch (identity.faceGeometry) {
      case FaceGeometryType.round:
        jawWidth *= 1.10;
        headHeight *= 0.94;
        jawCurveFactor = 1.12;
        break;
      case FaceGeometryType.angular:
        jawWidth *= 0.92;
        jawCurveFactor = 0.88;
        break;
      case FaceGeometryType.oblong:
        jawWidth *= 0.92;
        headHeight *= 1.10;
        break;
      case FaceGeometryType.square:
        jawWidth *= 1.04;
        jawCurveFactor = 1.18;
        break;
      case FaceGeometryType.oval:
        break;
    }

    final facePath = Path()
      ..moveTo(-jawWidth, -4.0)
      ..quadraticBezierTo(-jawWidth * jawCurveFactor, headHeight * 0.45, 0.0, headHeight)
      ..quadraticBezierTo(jawWidth * jawCurveFactor, headHeight * 0.45, jawWidth, -4.0)
      ..quadraticBezierTo(jawWidth, -headHeight * 0.9, 0.0, -headHeight)
      ..quadraticBezierTo(-jawWidth, -headHeight * 0.9, -jawWidth, -4.0)
      ..close();

    final facePaint = Paint()..color = skinColor;
    canvas.drawPath(facePath, facePaint);

    // 2. Eyes & Eyebrows
    final double eyeSpacing = 8.5 * identity.eyeSpacingRatio;
    const double eyeY = 1.0;

    _drawEye(canvas, -eyeSpacing, eyeY, isBlinking, eyeColor, true);
    _drawEye(canvas, eyeSpacing, eyeY, isBlinking, eyeColor, false);

    // Eyebrows
    final browPaint = Paint()
      ..color = hairColor.withValues(alpha: 0.85)
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 1.6;

    final double browArch = (behaviour.expression == FacialExpressionType.gentleCuriosity) ? -1.2 : 0.0;
    canvas.drawLine(Offset(-eyeSpacing - 5.0, eyeY - 4.5 + browArch), Offset(-eyeSpacing + 5.0, eyeY - 4.0), browPaint);
    canvas.drawLine(Offset(eyeSpacing - 5.0, eyeY - 4.0), Offset(eyeSpacing + 5.0, eyeY - 4.5 + browArch), browPaint);

    // 3. Nose (varies by NoseShapeType)
    final nosePaint = Paint()
      ..color = Color.lerp(skinColor, const Color(0xFF1B2C24), 0.18)!
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 1.3;
    final nosePath = Path();
    switch (identity.noseShape) {
      case NoseShapeType.button:
        nosePath
          ..moveTo(0.0, eyeY + 1.0)
          ..lineTo(0.0, eyeY + 5.0)
          ..quadraticBezierTo(2.0, eyeY + 6.5, 0.0, eyeY + 7.2);
        break;
      case NoseShapeType.aquiline:
        nosePath
          ..moveTo(0.0, eyeY - 0.5)
          ..quadraticBezierTo(2.0, eyeY + 3.0, 0.2, eyeY + 6.5)
          ..lineTo(-1.2, eyeY + 7.2);
        break;
      case NoseShapeType.broad:
        nosePath
          ..moveTo(0.0, eyeY)
          ..lineTo(0.0, eyeY + 6.2)
          ..moveTo(-2.4, eyeY + 6.8)
          ..quadraticBezierTo(0.0, eyeY + 7.6, 2.4, eyeY + 6.8);
        break;
      case NoseShapeType.refined:
        nosePath
          ..moveTo(0.0, eyeY)
          ..lineTo(0.0, eyeY + 6.0)
          ..lineTo(1.1, eyeY + 6.8);
        break;
      case NoseShapeType.straight:
        nosePath
          ..moveTo(0.0, eyeY)
          ..lineTo(0.0, eyeY + 6.5)
          ..lineTo(1.8, eyeY + 7.5);
        break;
    }
    canvas.drawPath(nosePath, nosePaint);

    // 4. Lips / Expression (combines MouthShapeType + active behaviour expression)
    final double lipWidth = switch (identity.mouthShape) {
      MouthShapeType.full => 5.2,
      MouthShapeType.defined => 4.2,
      MouthShapeType.gentleSmile => 5.0,
      MouthShapeType.neutral => 4.5,
    };
    final double lipStroke =
        identity.mouthShape == MouthShapeType.full ? 2.1 : 1.6;
    final lipPaint = Paint()
      ..color = Color.lerp(skinColor, const Color(0xFFB04A38), 0.35)!
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = lipStroke;

    double smileCurve = (behaviour.expression == FacialExpressionType.sereneContentment ||
            behaviour.expression == FacialExpressionType.calmAwake)
        ? 1.5
        : 0.3;
    if (identity.mouthShape == MouthShapeType.gentleSmile) {
      smileCurve += 0.8;
    } else if (identity.mouthShape == MouthShapeType.defined) {
      smileCurve = 0.6;
    }

    final lipPath = Path()
      ..moveTo(-lipWidth, eyeY + 14.0)
      ..quadraticBezierTo(0.0, eyeY + 14.0 + smileCurve, lipWidth, eyeY + 14.0);
    canvas.drawPath(lipPath, lipPaint);

    // Botanical Earrings (optional accessory rendered beside lower jaw)
    if (appearance.accessory == AccessoryType.botanicalEarrings) {
      final earringPaint = Paint()..color = const Color(0xFFD4AF37);
      canvas.drawCircle(Offset(-jawWidth - 1.5, eyeY + 7.0), 2.1, earringPaint);
      canvas.drawCircle(Offset(jawWidth + 1.5, eyeY + 7.0), 2.1, earringPaint);
    }

    // Minimalist Glasses (optional accessory over eyes)
    if (appearance.accessory == AccessoryType.minimalistGlasses) {
      final framePaint = Paint()
        ..color = const Color(0xFF1F2B26)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset(-eyeSpacing, eyeY), width: 11.0, height: 7.5),
          const Radius.circular(2.5),
        ),
        framePaint,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset(eyeSpacing, eyeY), width: 11.0, height: 7.5),
          const Radius.circular(2.5),
        ),
        framePaint,
      );
      canvas.drawLine(
        Offset(-eyeSpacing + 5.5, eyeY),
        Offset(eyeSpacing - 5.5, eyeY),
        framePaint,
      );
    }

    // 5. Permanent Hairstyle Rig + Headwear
    _drawHair(canvas, identity.hairIdentity, hairColor);
    _drawHeadwear(canvas, appearance.headwear);
  }

  void _drawEye(Canvas canvas, double x, double y, bool isBlinking, Color irisColor, bool isLeft) {
    if (isBlinking) {
      // Closed Eye (gentle curved line)
      final closedPaint = Paint()
        ..color = const Color(0xFF2C1E14)
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 1.3;
      final closedPath = Path()
        ..moveTo(x - 3.8, y)
        ..quadraticBezierTo(x, y + 1.2, x + 3.8, y);
      canvas.drawPath(closedPath, closedPaint);
      return;
    }

    final (double w, double h) = switch (identity.eyeShape) {
      EyeShapeType.round => (7.8, 5.8),
      EyeShapeType.wideAwake => (8.4, 6.0),
      EyeShapeType.deepSet => (7.2, 4.2),
      EyeShapeType.hooded => (7.6, 4.4),
      EyeShapeType.almond => (7.6, 4.8),
    };

    // Open Eye: Sclera
    final eyeBgPaint = Paint()..color = const Color(0xFFFBFBF9);
    final eyeRect = Rect.fromCenter(center: Offset(x, y), width: w, height: h);
    canvas.drawOval(eyeRect, eyeBgPaint);

    // Optional upper lid crease for hooded/deepSet eyes
    if (identity.eyeShape == EyeShapeType.hooded || identity.eyeShape == EyeShapeType.deepSet) {
      final lidPaint = Paint()
        ..color = const Color(0x552C1E14)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0;
      canvas.drawArc(
        Rect.fromCenter(center: Offset(x, y - 0.6), width: w + 0.6, height: h),
        math.pi,
        math.pi,
        false,
        lidPaint,
      );
    }

    // Iris
    final irisPaint = Paint()..color = irisColor;
    canvas.drawCircle(Offset(x, y), 2.1, irisPaint);

    // Pupil
    final pupilPaint = Paint()..color = Colors.black;
    canvas.drawCircle(Offset(x, y), 1.1, pupilPaint);

    // Corneal Specular Highlight (matching directional sun)
    final highlightPaint = Paint()..color = Colors.white;
    canvas.drawCircle(Offset(x + 0.7, y - 0.7), 0.6, highlightPaint);
  }

  void _drawHair(Canvas canvas, HairstyleIdentity style, Color hairColor) {
    final hairPaint = Paint()..color = hairColor;

    switch (style) {
      case HairstyleIdentity.wavyMedium:
        final hairPath = Path()
          ..moveTo(-21.0, 10.0)
          ..quadraticBezierTo(-23.0, -18.0, 0.0, -25.5)
          ..quadraticBezierTo(23.0, -18.0, 21.0, 10.0)
          ..quadraticBezierTo(16.0, 1.0, 14.0, -11.0)
          ..quadraticBezierTo(0.0, -17.0, -14.0, -11.0)
          ..quadraticBezierTo(-16.0, 1.0, -21.0, 10.0)
          ..close();
        canvas.drawPath(hairPath, hairPaint);
        break;

      case HairstyleIdentity.straightShort:
        final hairPath = Path()
          ..moveTo(-19.0, 2.0)
          ..quadraticBezierTo(-20.0, -20.0, 0.0, -24.0)
          ..quadraticBezierTo(20.0, -20.0, 19.0, 2.0)
          ..quadraticBezierTo(14.0, -8.0, 0.0, -14.0)
          ..quadraticBezierTo(-14.0, -8.0, -19.0, 2.0)
          ..close();
        canvas.drawPath(hairPath, hairPaint);
        break;

      case HairstyleIdentity.topKnot:
        final hairPath = Path()
          ..moveTo(-18.0, -2.0)
          ..quadraticBezierTo(-19.0, -21.0, 0.0, -24.0)
          ..quadraticBezierTo(19.0, -21.0, 18.0, -2.0)
          ..quadraticBezierTo(0.0, -14.0, -18.0, -2.0)
          ..close();
        canvas.drawPath(hairPath, hairPaint);
        canvas.drawCircle(const Offset(0.0, -28.0), 7.5, hairPaint);
        break;

      case HairstyleIdentity.curlyCoils:
        for (int i = -4; i <= 4; i++) {
          final dx = i * 4.6;
          final dy = -21.0 + (i.abs() * 2.2);
          canvas.drawCircle(Offset(dx, dy), 5.6, hairPaint);
        }
        canvas.drawCircle(const Offset(-19.5, -5.0), 5.0, hairPaint);
        canvas.drawCircle(const Offset(19.5, -5.0), 5.0, hairPaint);
        break;

      case HairstyleIdentity.braidedCrown:
        final crown = Path()
          ..moveTo(-19.0, -3.0)
          ..quadraticBezierTo(-20.0, -23.0, 0.0, -26.5)
          ..quadraticBezierTo(20.0, -23.0, 19.0, -3.0)
          ..quadraticBezierTo(0.0, -14.0, -19.0, -3.0)
          ..close();
        canvas.drawPath(crown, hairPaint);
        final braidHighlight = Paint()
          ..color = Colors.white.withValues(alpha: 0.14)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4;
        for (double x = -12.0; x <= 12.0; x += 6.0) {
          canvas.drawCircle(Offset(x, -18.0), 2.5, braidHighlight);
        }
        break;

      case HairstyleIdentity.croppedFade:
        final fadePath = Path()
          ..moveTo(-17.5, -6.0)
          ..quadraticBezierTo(-18.5, -21.0, 0.0, -23.5)
          ..quadraticBezierTo(18.5, -21.0, 17.5, -6.0)
          ..quadraticBezierTo(0.0, -15.5, -17.5, -6.0)
          ..close();
        canvas.drawPath(fadePath, hairPaint);
        break;

      case HairstyleIdentity.naturalCurls:
        for (int i = -3; i <= 3; i++) {
          canvas.drawCircle(Offset(i * 6.0, -19.5 + i.abs() * 2.5), 6.2, hairPaint);
        }
        canvas.drawCircle(const Offset(-20.0, -1.0), 5.4, hairPaint);
        canvas.drawCircle(const Offset(20.0, -1.0), 5.4, hairPaint);
        break;
    }
  }

  void _drawHeadwear(Canvas canvas, HeadwearType headwear) {
    if (headwear == HeadwearType.none) return;
    if (headwear == HeadwearType.sunShadeHat) {
      final brimPaint = Paint()..color = const Color(0xFFD7BE82);
      final crownPaint = Paint()..color = const Color(0xFFC5A96A);
      canvas.drawOval(
        Rect.fromCenter(center: const Offset(0.0, -18.5), width: 52.0, height: 10.0),
        brimPaint,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: const Offset(0.0, -25.0), width: 28.0, height: 12.0),
          const Radius.circular(6.0),
        ),
        crownPaint,
      );
    } else if (headwear == HeadwearType.merinoBeanie) {
      final beaniePaint = Paint()..color = const Color(0xFF385348);
      final cuffPaint = Paint()..color = const Color(0xFF283D34);
      canvas.drawArc(
        Rect.fromCenter(center: const Offset(0.0, -15.0), width: 38.0, height: 26.0),
        math.pi,
        math.pi,
        true,
        beaniePaint,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: const Offset(0.0, -15.0), width: 39.0, height: 6.5),
          const Radius.circular(3.0),
        ),
        cuffPaint,
      );
    }
  }

  void _drawHandAttachments({
    required Canvas canvas,
    required double cx,
    required double cy,
    required Size size,
    required AvatarAppearance appearance,
    required double time,
    required double chestYOffset,
  }) {
    if (appearance.rightHandAttachment != HandAttachmentType.none) {
      _drawPropAt(
        canvas: canvas,
        pos: Offset(cx + 28.0, cy + 32.0 + chestYOffset * 0.7),
        prop: appearance.rightHandAttachment,
        time: time,
      );
    }
    if (appearance.leftHandAttachment != HandAttachmentType.none) {
      _drawPropAt(
        canvas: canvas,
        pos: Offset(cx - 28.0, cy + 32.0 + chestYOffset * 0.7),
        prop: appearance.leftHandAttachment,
        time: time,
      );
    }
    if (appearance.accessory == AccessoryType.circadianSmartRing) {
      final ringPaint = Paint()
        ..color = const Color(0xFFD4AF37)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6;
      canvas.drawCircle(Offset(cx + 22.0, cy + 40.0 + chestYOffset), 3.0, ringPaint);
    }
  }

  void _drawPropAt({
    required Canvas canvas,
    required Offset pos,
    required HandAttachmentType prop,
    required double time,
  }) {
    switch (prop) {
      case HandAttachmentType.none:
        break;
      case HandAttachmentType.waterGlass:
        final glassRect = Rect.fromCenter(center: pos, width: 14.0, height: 20.0);
        canvas.drawRRect(
          RRect.fromRectAndRadius(glassRect, const Radius.circular(3.0)),
          Paint()..color = const Color(0x33FFFFFF),
        );
        final waterRect = Rect.fromLTRB(
          glassRect.left + 1.5,
          glassRect.top + 5.0,
          glassRect.right - 1.5,
          glassRect.bottom - 1.5,
        );
        canvas.drawRect(waterRect, Paint()..color = const Color(0x66166534));
        canvas.drawRRect(
          RRect.fromRectAndRadius(glassRect, const Radius.circular(3.0)),
          Paint()
            ..color = Colors.white.withValues(alpha: 0.7)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.0,
        );
        break;
      case HandAttachmentType.herbalTeaCup:
        final mugRect = Rect.fromCenter(center: pos, width: 16.0, height: 14.0);
        canvas.drawRRect(
          RRect.fromRectAndRadius(mugRect, const Radius.circular(4.0)),
          Paint()..color = const Color(0xFFF7F5EE),
        );
        final steamPaint = Paint()
          ..color = Colors.white.withValues(alpha: 0.35 + 0.15 * math.sin(time * 3.0))
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2;
        final steamPath = Path()
          ..moveTo(pos.dx - 2.0, pos.dy - 8.0)
          ..quadraticBezierTo(pos.dx - 4.0, pos.dy - 13.0, pos.dx - 1.0, pos.dy - 18.0)
          ..moveTo(pos.dx + 2.0, pos.dy - 8.0)
          ..quadraticBezierTo(pos.dx + 4.0, pos.dy - 14.0, pos.dx + 1.0, pos.dy - 19.0);
        canvas.drawPath(steamPath, steamPaint);
        break;
      case HandAttachmentType.leatherJournal:
        final journalRect = Rect.fromCenter(center: pos, width: 18.0, height: 24.0);
        canvas.drawRRect(
          RRect.fromRectAndRadius(journalRect, const Radius.circular(2.5)),
          Paint()..color = const Color(0xFF382315),
        );
        canvas.drawCircle(pos, 2.5, Paint()..color = const Color(0xFFD4AF37));
        break;
      case HandAttachmentType.freshFruit:
        canvas.drawCircle(pos, 7.0, Paint()..color = const Color(0xFFBA2D2D));
        canvas.drawOval(
          Rect.fromCenter(center: Offset(pos.dx + 3.0, pos.dy - 7.5), width: 6.0, height: 3.5),
          Paint()..color = const Color(0xFF3E7A4B),
        );
        break;
      case HandAttachmentType.scientificBook:
        final bookRect = Rect.fromCenter(center: pos, width: 18.0, height: 22.0);
        canvas.drawRRect(
          RRect.fromRectAndRadius(bookRect, const Radius.circular(2.0)),
          Paint()..color = const Color(0xFF1D4E42),
        );
        canvas.drawLine(
          Offset(pos.dx - 5.0, pos.dy - 10.0),
          Offset(pos.dx - 5.0, pos.dy + 10.0),
          Paint()
            ..color = Colors.white.withValues(alpha: 0.45)
            ..strokeWidth = 1.2,
        );
        break;
    }
  }

  static Color _parseColor(String? hex, Color fallback) {
    if (hex == null || hex.isEmpty) return fallback;
    try {
      final clean = hex.replaceAll('#', '');
      return Color(int.parse(clean.length == 6 ? 'FF$clean' : clean, radix: 16));
    } catch (_) {
      return fallback;
    }
  }

  @override
  bool shouldRepaint(covariant CharacterSilhouettePainter oldDelegate) {
    return oldDelegate.identity != identity ||
        oldDelegate.appearance != appearance ||
        oldDelegate.behaviour != behaviour ||
        oldDelegate.world != world ||
        (oldDelegate.animationTimeSeconds - animationTimeSeconds).abs() > 0.03;
  }
}
