// ==============================================================================
// Nutrient Earth — Shared Multimodal Intake Modal Sheet
// Genuine Image (Blur/Exposure checked via ImageQualityService), Audio, Video,
// Document PDF, and Barcode capture for both Screen 18 and Intelligence Workspace.
// ==============================================================================

import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

import '../../../../core/design_system/components/back_priority.dart';
import '../../../../core/design_system/tokens/ne_tokens.dart';
import '../../../../core/domain/answer_contract/universal_intelligence_answer.dart';
import '../../../../core/domain/input_gateway/universal_input_descriptor.dart';
import '../../../../core/services/multimodal/image_quality_service.dart';
import '../../../../core/services/multimodal/video_upload_ingestion_service.dart';

enum MultimodalIntakeMode {
  mediaOrDocument,
  audioOrVoice,
}

class MultimodalSubmissionPayload {
  final String promptText;
  final UserInputType inputType;
  final InputSourceType sourceType;
  final Uint8List? fileBytes;
  final String? fileName;
  final String? mimeType;
  final ImageQualityAssessment? imageQuality;

  const MultimodalSubmissionPayload({
    required this.promptText,
    required this.inputType,
    required this.sourceType,
    this.fileBytes,
    this.fileName,
    this.mimeType,
    this.imageQuality,
  });
}

Future<MultimodalSubmissionPayload?> showMultimodalIntakeSheet(
  BuildContext context, {
  MultimodalIntakeMode mode = MultimodalIntakeMode.mediaOrDocument,
}) {
  return showModalBottomSheet<MultimodalSubmissionPayload>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => KeyboardFirstPopScope(
      child: DraggableScrollableSheet(
        initialChildSize: 0.9,
        minChildSize: 0.4,
        maxChildSize: 0.97,
        expand: false,
        builder: (ctx, scrollController) =>
            _MultimodalIntakeSheet(mode: mode, scrollController: scrollController),
      ),
    ),
  );
}

class _MultimodalIntakeSheet extends StatefulWidget {
  final MultimodalIntakeMode mode;

  /// Attached by the hosting DraggableScrollableSheet for drag-to-dismiss.
  final ScrollController? scrollController;

  const _MultimodalIntakeSheet({required this.mode, this.scrollController});

  @override
  State<_MultimodalIntakeSheet> createState() => _MultimodalIntakeSheetState();
}

class _MultimodalIntakeSheetState extends State<_MultimodalIntakeSheet> {
  static const int _maxUploadBytes = 15 * 1024 * 1024; // Aligned with 15 MiB health-reports storage limit
  static const int _maxImageBytes = 10 * 1024 * 1024;
  static const int _maxPdfBytes = 12 * 1024 * 1024;

  final TextEditingController _promptController = TextEditingController();
  final ImagePicker _imagePicker = ImagePicker();
  final AudioRecorder _audioRecorder = AudioRecorder();

  bool _isPicking = false;
  bool _isRecording = false;
  Duration _recordDuration = Duration.zero;
  Timer? _recordTimer;
  String? _activeRecordingPath;

  Uint8List? _bytes;
  String? _fileName;
  String? _mimeType;
  UserInputType _detectedType = UserInputType.text;
  InputSourceType _sourceType = InputSourceType.userText;
  ImageQualityAssessment? _imageQuality;
  String? _validationError;

  @override
  void dispose() {
    _recordTimer?.cancel();
    unawaited(_audioRecorder.dispose());
    if (_activeRecordingPath != null) {
      try {
        final leftover = File(_activeRecordingPath!);
        if (leftover.existsSync()) leftover.deleteSync();
      } catch (_) {}
    }
    _promptController.dispose();
    super.dispose();
  }

  Future<void> _captureImage(ImageSource source) async {
    if (_isPicking || _isRecording) return;
    setState(() {
      _isPicking = true;
      _validationError = null;
    });

    try {
      final XFile? picked = await _imagePicker.pickImage(
        source: source,
        maxWidth: 2048,
        imageQuality: 88,
      );
      if (!mounted) return;
      if (picked == null) {
        setState(() => _isPicking = false);
        return;
      }

      final bytes = await picked.readAsBytes();
      if (!mounted) return;
      if (bytes.isEmpty) {
        setState(() {
          _isPicking = false;
          _validationError = 'Captured photo contained zero readable bytes.';
        });
        return;
      }
      if (bytes.length > _maxImageBytes) {
        setState(() {
          _isPicking = false;
          _validationError = 'Captured image exceeds the 10 MB image upload limit.';
        });
        return;
      }

      final ext = picked.name.split('.').last.toLowerCase();
      final mime = ext == 'png'
          ? 'image/png'
          : (ext == 'webp' ? 'image/webp' : 'image/jpeg');
      final quality = await ImageQualityService.assessDecodedImageQuality(bytes);

      if (!mounted) return;
      setState(() {
        _isPicking = false;
        _bytes = bytes;
        _fileName = picked.name.isNotEmpty
            ? picked.name
            : 'camera_${DateTime.now().millisecondsSinceEpoch}.jpg';
        _mimeType = mime;
        _detectedType = UserInputType.image;
        _sourceType = source == ImageSource.camera
            ? InputSourceType.cameraCapture
            : InputSourceType.galleryUpload;
        _imageQuality = quality;
        _validationError = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isPicking = false;
        _validationError = source == ImageSource.camera
            ? 'Camera capture is unavailable on this device or permission was denied. You can choose an image file instead.'
            : 'Could not read selected image: $e';
      });
    }
  }

  Future<void> _toggleAudioRecording() async {
    if (_isRecording) {
      _recordTimer?.cancel();
      try {
        final recordedPath = await _audioRecorder.stop();
        final path = recordedPath ?? _activeRecordingPath;
        if (!mounted) return;
        if (path == null || path.isEmpty) {
          setState(() {
            _isRecording = false;
            _validationError = 'Recording stopped without producing an audio file.';
          });
          return;
        }
        final file = File(path);
        final bytes = await file.readAsBytes();
        try {
          if (await file.exists()) await file.delete();
        } catch (_) {}
        if (!mounted) return;
        if (bytes.length < 64) {
          setState(() {
            _isRecording = false;
            _validationError = 'Recording was too short. Hold and speak at least 1 second.';
          });
          return;
        }
        setState(() {
          _isRecording = false;
          _bytes = bytes;
          _fileName = 'voice_inquiry_${DateTime.now().millisecondsSinceEpoch}.wav';
          _mimeType = 'audio/wav';
          _detectedType = UserInputType.audio;
          _sourceType = InputSourceType.microphone;
          _imageQuality = null;
          _validationError = null;
        });
      } catch (e) {
        if (!mounted) return;
        setState(() {
          _isRecording = false;
          _validationError = 'Failed to finalize voice recording: $e';
        });
      }
      return;
    }

    if (kIsWeb) {
      setState(() {
        _validationError =
            'Direct WAV mic capture runs natively on mobile/desktop. On Web, select an audio file (.mp3/.wav/.m4a/.ogg) or type your question below.';
      });
      return;
    }

    setState(() => _validationError = null);
    try {
      final hasPermission = await _audioRecorder.hasPermission();
      if (!mounted) return;
      if (!hasPermission) {
        setState(() {
          _validationError =
              'Microphone permission was denied. Please enable microphone access or upload an audio file.';
        });
        return;
      }

      final tempDir = await getTemporaryDirectory();
      final outPath =
          '${tempDir.path}${Platform.pathSeparator}ne_voice_${DateTime.now().millisecondsSinceEpoch}.wav';
      _activeRecordingPath = outPath;

      await _audioRecorder.start(
        const RecordConfig(
          encoder: AudioEncoder.wav,
          sampleRate: 16000,
          numChannels: 1,
        ),
        path: outPath,
      );

      if (!mounted) return;
      setState(() {
        _isRecording = true;
        _recordDuration = Duration.zero;
        _bytes = null;
        _fileName = null;
        _imageQuality = null;
      });

      _recordTimer?.cancel();
      _recordTimer = Timer.periodic(const Duration(seconds: 1), (t) {
        if (!mounted || !_isRecording) {
          t.cancel();
          return;
        }
        final next = _recordDuration + const Duration(seconds: 1);
        setState(() => _recordDuration = next);
        if (next.inSeconds >= 60) {
          unawaited(_toggleAudioRecording());
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isRecording = false;
        _validationError = 'Unable to start microphone recording: $e';
      });
    }
  }

  Future<void> _pickFile() async {
    if (_isPicking) return;
    setState(() {
      _isPicking = true;
      _validationError = null;
    });

    try {
      final extensions = widget.mode == MultimodalIntakeMode.audioOrVoice
          ? ['mp3', 'wav', 'm4a', 'ogg', 'webm']
          : ['jpg', 'jpeg', 'png', 'webp', 'pdf', 'mp3', 'wav', 'm4a', 'webm', 'mp4'];

      final result = await FilePicker.platform.pickFiles(
        withData: true,
        type: FileType.custom,
        allowedExtensions: extensions,
      );

      if (!mounted) return;
      if (result == null || result.files.isEmpty) {
        setState(() => _isPicking = false);
        return;
      }

      final file = result.files.first;
      final bytes = file.bytes;
      final name = file.name;
      final ext = (file.extension ?? name.split('.').last).toLowerCase();

      if (bytes == null || bytes.isEmpty) {
        setState(() {
          _isPicking = false;
          _validationError = 'Selected file "$name" had zero readable bytes.';
        });
        return;
      }
      if (bytes.length > _maxUploadBytes) {
        setState(() {
          _isPicking = false;
          _validationError = 'Selected file "$name" exceeds the 15 MB upload limit.';
        });
        return;
      }

      ImageQualityAssessment? quality;
      UserInputType inputType;
      InputSourceType sourceType;
      String mime;

      if (ext == 'jpg' || ext == 'jpeg' || ext == 'png' || ext == 'webp') {
        if (bytes.length > _maxImageBytes) {
          setState(() {
            _isPicking = false;
            _validationError = 'Selected image "$name" exceeds the 10 MB image upload limit.';
          });
          return;
        }
        inputType = UserInputType.image;
        sourceType = InputSourceType.galleryUpload;
        mime = ext == 'png' ? 'image/png' : (ext == 'webp' ? 'image/webp' : 'image/jpeg');
        quality = await ImageQualityService.assessDecodedImageQuality(bytes);
      } else if (ext == 'pdf') {
        if (bytes.length > _maxPdfBytes) {
          setState(() {
            _isPicking = false;
            _validationError = 'Selected PDF "$name" exceeds the 12 MB document upload limit.';
          });
          return;
        }
        inputType = UserInputType.documentPdf;
        sourceType = InputSourceType.filePicker;
        mime = 'application/pdf';
      } else if (ext == 'mp4' || ext == 'webm') {
        final videoCheck = VideoUploadIngestionService.validateVideoPayload(bytes);
        if (!videoCheck.isValid) {
          if (ext == 'mp4') {
            setState(() {
              _isPicking = false;
              _validationError = videoCheck.errorMessage ?? 'Unsupported MP4 video payload.';
            });
            return;
          }
          inputType = UserInputType.audio;
          sourceType = InputSourceType.filePicker;
          mime = 'audio/webm';
        } else {
          inputType = UserInputType.videoUpload;
          sourceType = InputSourceType.filePicker;
          mime = 'video/${videoCheck.containerFormat}';
        }
      } else {
        inputType = UserInputType.audio;
        sourceType = InputSourceType.audioFile;
        mime = ext == 'wav' ? 'audio/wav' : (ext == 'm4a' ? 'audio/mp4' : 'audio/$ext');
      }

      setState(() {
        _isPicking = false;
        _bytes = bytes;
        _fileName = name;
        _mimeType = mime;
        _detectedType = inputType;
        _sourceType = sourceType;
        _imageQuality = quality;
        _validationError = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isPicking = false;
        _validationError = 'Unable to pick file on this device: $e';
      });
    }
  }

  void _submit() {
    if (_validationError != null && _bytes != null) {
      return;
    }
    final text = _promptController.text.trim();
    if (_bytes == null && text.isEmpty) {
      setState(() {
        _validationError = widget.mode == MultimodalIntakeMode.audioOrVoice
            ? 'Please upload an audio clip or type/dictate your spoken inquiry.'
            : 'Please select an image/audio/PDF file or enter a question/barcode.';
      });
      return;
    }

    var effectiveType = _detectedType;
    var effectiveSource = _sourceType;
    var prompt = text;

    if (_bytes == null && text.isNotEmpty) {
      if (RegExp(r'^\d{8,14}$').hasMatch(text)) {
        effectiveType = UserInputType.barcode;
        effectiveSource = InputSourceType.barcodeScanner;
      } else if (widget.mode == MultimodalIntakeMode.audioOrVoice) {
        effectiveType = UserInputType.audio;
        effectiveSource = InputSourceType.microphone;
      } else {
        effectiveType = UserInputType.text;
        effectiveSource = InputSourceType.userText;
      }
    } else if (_bytes != null && prompt.isEmpty) {
      prompt = _detectedType == UserInputType.image
          ? 'Inspect uploaded image: $_fileName'
          : _detectedType == UserInputType.audio
              ? 'Analyze uploaded audio inquiry: $_fileName'
              : _detectedType == UserInputType.documentPdf
                  ? 'Analyze uploaded lab/research PDF: $_fileName'
                  : 'Analyze uploaded video: $_fileName';
    }

    Navigator.of(context).pop(
      MultimodalSubmissionPayload(
        promptText: prompt,
        inputType: effectiveType,
        sourceType: effectiveSource,
        fileBytes: _bytes,
        fileName: _fileName,
        mimeType: _mimeType,
        imageQuality: _imageQuality,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isVoiceMode = widget.mode == MultimodalIntakeMode.audioOrVoice;

    return Container(
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        top: 16,
        bottom: MediaQuery.of(context).viewInsets.bottom + 20,
      ),
      decoration: const BoxDecoration(
        color: NETokens.background,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: SafeArea(
        child: SingleChildScrollView(
          controller: widget.scrollController,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 38,
                  height: 4,
                  decoration: BoxDecoration(
                    color: NETokens.borderDefault,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Icon(
                    isVoiceMode ? Icons.mic_rounded : Icons.perm_media_rounded,
                    color: NETokens.emerald,
                    size: 24,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      isVoiceMode ? 'Voice & Audio Research Input' : 'Multimodal Inspection (Photo, PDF, Audio)',
                      style: const TextStyle(
                        fontFamily: 'Fraunces',
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: NETokens.primary,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                isVoiceMode
                    ? 'Record a spoken question directly with your microphone or upload an audio file (MP3, WAV, M4A, OGG).'
                    : 'Capture a live camera photo or upload a meal/label photo, lab PDF, short MP4/WebM clip, audio, or barcode.',
                style: const TextStyle(fontSize: 13, color: NETokens.textSecondary, height: 1.4),
              ),
              const SizedBox(height: 14),
              if (isVoiceMode) ...[
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _isRecording ? const Color(0xFFBA1A1A) : NETokens.deepGreen,
                    foregroundColor: Colors.white,
                    minimumSize: const Size.fromHeight(46),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: _isPicking ? null : _toggleAudioRecording,
                  icon: Icon(_isRecording ? Icons.stop_rounded : Icons.mic_rounded, size: 20),
                  label: Text(
                    _isRecording
                        ? 'Stop Recording (${_recordDuration.inMinutes}:${(_recordDuration.inSeconds % 60).toString().padLeft(2, '0')})'
                        : 'Record Voice Inquiry',
                  ),
                ),
                const SizedBox(height: 10),
              ] else ...[
                Row(
                  children: [
                    Expanded(
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: NETokens.deepGreen,
                          foregroundColor: Colors.white,
                          minimumSize: const Size.fromHeight(44),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        onPressed: _isPicking ? null : () => _captureImage(ImageSource.camera),
                        icon: const Icon(Icons.camera_alt_rounded, size: 18),
                        label: const Text('Take Photo'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: NETokens.primary,
                          minimumSize: const Size.fromHeight(44),
                          side: const BorderSide(color: NETokens.borderDefault),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        onPressed: _isPicking ? null : () => _captureImage(ImageSource.gallery),
                        icon: const Icon(Icons.photo_library_outlined, size: 18),
                        label: const Text('Photo Library'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
              ],
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: NETokens.primary,
                  minimumSize: const Size.fromHeight(46),
                  side: const BorderSide(color: NETokens.borderDefault),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                onPressed: (_isPicking || _isRecording) ? null : _pickFile,
                icon: Icon(
                  isVoiceMode ? Icons.audio_file_outlined : Icons.upload_file_rounded,
                  size: 18,
                ),
                label: Text(
                  _isPicking
                      ? 'Opening file chooser...'
                      : (_fileName != null
                          ? 'Selected: $_fileName (${(_bytes!.length / 1024).toStringAsFixed(1)} KB)'
                          : (isVoiceMode ? 'Select Audio File (.mp3, .wav, .m4a, .ogg)' : 'Upload PDF, Video, or Audio File')),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (_imageQuality != null) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: _imageQuality!.isSuitableForTask
                        ? const Color(0xFFECFDF5)
                        : const Color(0xFFFFF7ED),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: _imageQuality!.isSuitableForTask
                          ? const Color(0xFFA7F3D0)
                          : const Color(0xFFFED7AA),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            _imageQuality!.isSuitableForTask
                                ? Icons.verified_rounded
                                : Icons.blur_on_rounded,
                            size: 18,
                            color: _imageQuality!.isSuitableForTask
                                ? const Color(0xFF047857)
                                : const Color(0xFFC2410C),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _imageQuality!.isSuitableForTask
                                  ? 'Image Clarity Verified (Sharp)'
                                  : 'Image Quality Alert (Blur Score: ${_imageQuality!.blurScore.toStringAsFixed(2)})',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: _imageQuality!.isSuitableForTask
                                    ? const Color(0xFF065F46)
                                    : const Color(0xFF9A3412),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _imageQuality!.diagnosticNotes,
                        style: const TextStyle(fontSize: 12, color: NETokens.textSecondary),
                      ),
                    ],
                  ),
                ),
              ],
              if (_validationError != null) ...[
                const SizedBox(height: 8),
                Text(
                  _validationError!,
                  style: const TextStyle(fontSize: 12, color: Color(0xFFBA1A1A), fontWeight: FontWeight.w600),
                ),
              ],
              const SizedBox(height: 12),
              TextField(
                controller: _promptController,
                minLines: 2,
                maxLines: 4,
                decoration: InputDecoration(
                  hintText: isVoiceMode
                      ? 'Optional transcript or spoken question...'
                      : 'Optional question, context, or 8-14 digit barcode...',
                  filled: true,
                  fillColor: Colors.white,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(color: NETokens.borderInput),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: TextButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('Cancel', style: TextStyle(color: NETokens.textMuted)),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: NETokens.deepGreen,
                        foregroundColor: Colors.white,
                        minimumSize: const Size.fromHeight(46),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      onPressed: _isRecording ? null : _submit,
                      child: Text(_bytes != null ? 'Analyze Attachment' : 'Run Research'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
