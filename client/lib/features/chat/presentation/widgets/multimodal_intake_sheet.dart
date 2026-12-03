// ==============================================================================
// Nutrient Earth — Shared Multimodal Intake Modal Sheet
// Genuine Image (Blur/Exposure checked via ImageQualityService), Audio, Video,
// Document PDF, and Barcode capture for both Screen 18 and Intelligence Workspace.
// ==============================================================================

import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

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
    builder: (ctx) => _MultimodalIntakeSheet(mode: mode),
  );
}

class _MultimodalIntakeSheet extends StatefulWidget {
  final MultimodalIntakeMode mode;

  const _MultimodalIntakeSheet({required this.mode});

  @override
  State<_MultimodalIntakeSheet> createState() => _MultimodalIntakeSheetState();
}

class _MultimodalIntakeSheetState extends State<_MultimodalIntakeSheet> {
  final TextEditingController _promptController = TextEditingController();
  bool _isPicking = false;
  Uint8List? _bytes;
  String? _fileName;
  String? _mimeType;
  UserInputType _detectedType = UserInputType.text;
  InputSourceType _sourceType = InputSourceType.userText;
  ImageQualityAssessment? _imageQuality;
  String? _validationError;

  @override
  void dispose() {
    _promptController.dispose();
    super.dispose();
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

      ImageQualityAssessment? quality;
      UserInputType inputType;
      InputSourceType sourceType;
      String mime;
      String? error;

      if (ext == 'jpg' || ext == 'jpeg' || ext == 'png' || ext == 'webp') {
        inputType = UserInputType.image;
        sourceType = InputSourceType.galleryUpload;
        mime = ext == 'png' ? 'image/png' : (ext == 'webp' ? 'image/webp' : 'image/jpeg');
        quality = await ImageQualityService.assessDecodedImageQuality(bytes);
      } else if (ext == 'pdf') {
        inputType = UserInputType.documentPdf;
        sourceType = InputSourceType.filePicker;
        mime = 'application/pdf';
      } else if (ext == 'mp4' || ext == 'webm') {
        final videoCheck = VideoUploadIngestionService.validateVideoPayload(bytes);
        if (!videoCheck.isValid) {
          inputType = ext == 'webm' ? UserInputType.audio : UserInputType.videoUpload;
          sourceType = InputSourceType.filePicker;
          mime = ext == 'webm' ? 'audio/webm' : 'video/mp4';
          if (ext == 'mp4') error = videoCheck.errorMessage;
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
        _validationError = error;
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
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.9,
      ),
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
                    ? 'Upload a downloaded audio recording (MP3, WAV, M4A, OGG) or dictate/type your inquiry.'
                    : 'Upload a meal/supplement label photo (checked for blur & exposure), lab PDF, video, or barcode.',
                style: const TextStyle(fontSize: 13, color: NETokens.textSecondary, height: 1.4),
              ),
              const SizedBox(height: 14),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: NETokens.primary,
                  minimumSize: const Size.fromHeight(46),
                  side: const BorderSide(color: NETokens.borderDefault),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                onPressed: _isPicking ? null : _pickFile,
                icon: Icon(
                  isVoiceMode ? Icons.audio_file_outlined : Icons.upload_file_rounded,
                  size: 18,
                ),
                label: Text(
                  _isPicking
                      ? 'Opening file chooser...'
                      : (_fileName != null
                          ? 'Selected: $_fileName (${(_bytes!.length / 1024).toStringAsFixed(1)} KB)'
                          : (isVoiceMode ? 'Select Audio File (.mp3, .wav, .m4a, .ogg)' : 'Choose Image, PDF, Video, or Audio File')),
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
                      onPressed: _submit,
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
