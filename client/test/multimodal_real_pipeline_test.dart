import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:nutrient_earth_client/core/domain/ai_gateway/model_provider.dart';
import 'package:nutrient_earth_client/core/domain/ai_gateway/model_router.dart';
import 'package:nutrient_earth_client/core/domain/answer_contract/universal_intelligence_answer.dart';
import 'package:nutrient_earth_client/core/domain/input_gateway/universal_input_descriptor.dart';
import 'package:nutrient_earth_client/core/services/search/universal_intelligence_search_engine.dart';

class _FakeEdgeMultimodalProvider implements AIModelProvider {
  final bool shouldFail;
  final AIErrorCategory? failCategory;
  final List<AIModelRequest> recordedRequests = [];

  _FakeEdgeMultimodalProvider({
    this.shouldFail = false,
    this.failCategory,
  });

  @override
  String get providerId => 'supabase-edge-function';

  @override
  String get modelName => 'research-synthesizer';

  @override
  bool get supportsMultimodal => true;

  @override
  Future<AIModelResponse> generateResponse(AIModelRequest request) async {
    recordedRequests.add(request);
    if (shouldFail) {
      throw AIProviderException(
        providerId: providerId,
        modelName: modelName,
        category: failCategory ?? AIErrorCategory.aiProviderAuthenticationFailed,
        httpStatus: 401,
        sanitizedMessage: 'Authentication required for uploaded media.',
      );
    }

    if (request.multimodalAudioBase64 != null) {
      return const AIModelResponse(
        answerText:
            'Soaking split red lentils for 4 hours activates endogenous phytase and improves non-heme iron absorption.',
        providerId: 'groq-cloud',
        modelName: 'whisper-large-v3 + qwen/qwen3.8-27b',
        latencyMs: 120,
        httpStatus: 200,
        rawData: {
          'transcript': 'Does soaking red lentils improve iron absorption?',
        },
      );
    }

    if (request.multimodalDocumentBase64 != null) {
      return const AIModelResponse(
        answerText:
            'Uploaded PDF reports Serum Ferritin at 24 ng/mL (reference 30-150 ng/mL) and HbA1c at 5.3%.',
        providerId: 'google-gemini',
        modelName: 'gemini-3.5-flash-lite',
        latencyMs: 180,
        httpStatus: 200,
      );
    }

    if (request.multimodalVideoBase64 != null) {
      return const AIModelResponse(
        answerText:
            'The clip claims apple cider vinegar melts belly fat in 5 days; human trials show modest post-meal glycemic blunting, not rapid fat loss.',
        providerId: 'google-gemini',
        modelName: 'gemini-3.5-flash-lite',
        latencyMs: 210,
        httpStatus: 200,
      );
    }

    throw const AIProviderException(
      providerId: 'test',
      modelName: 'test',
      category: AIErrorCategory.aiProviderUnavailable,
      sanitizedMessage: 'No multimodal attachment supplied.',
    );
  }
}

void main() {
  Uint8List makeWavBytes() {
    final bytes = Uint8List(256);
    bytes.setRange(0, 4, [0x52, 0x49, 0x46, 0x46]); // RIFF
    bytes.setRange(8, 12, [0x57, 0x41, 0x56, 0x45]); // WAVE
    return bytes;
  }

  Uint8List makePdfBytes() {
    return Uint8List.fromList([0x25, 0x50, 0x44, 0x46, 0x2D, 0x31, 0x2E, 0x35, 0x0A, 0x25, 0xE2, 0xE3, 0xCF, 0xD3]);
  }

  Uint8List makeMp4Bytes() {
    final bytes = Uint8List(64);
    bytes.setRange(4, 8, [0x66, 0x74, 0x79, 0x70]); // ftyp
    bytes.setRange(8, 12, [0x69, 0x73, 0x6F, 0x6D]); // isom
    return bytes;
  }

  group('Real Multimodal Pipelines (Audio Whisper, PDF Document, Video Understanding)', () {
    test('Audio WAV payload routes through Whisper Edge provider and includes real transcript', () async {
      final edge = _FakeEdgeMultimodalProvider();
      final engine = DefaultUniversalIntelligenceSearchEngine(
        modelRouter: AIModelRouter(deepSeekProvider: edge),
      );

      final ans = await engine.executeSearch(
        inputDescriptor: UniversalInputDescriptor(
          id: 'aud_real_1',
          type: UserInputType.audio,
          source: InputSourceType.microphone,
          rawContent: 'Analyze uploaded audio recording',
          filePath: 'voice_question.wav',
          fileBytes: makeWavBytes(),
          mimeType: 'audio/wav',
          createdAt: DateTime.now(),
        ),
      );

      expect(edge.recordedRequests.length, 1);
      expect(edge.recordedRequests.first.multimodalAudioBase64, isNotNull);
      expect(edge.recordedRequests.first.multimodalAudioMimeType, 'audio/wav');
      expect(ans.responseType, UniversalResponseType.researchSynthesis);
      expect(ans.query, 'Does soaking red lentils improve iron absorption?');
      expect(ans.detailedExplanation, contains('Spoken Inquiry Transcript'));
      expect(ans.detailedExplanation, contains('phytase'));
    });

    test('PDF payload validates %PDF magic header and forwards real PDF bytes without mock citations', () async {
      final edge = _FakeEdgeMultimodalProvider();
      final engine = DefaultUniversalIntelligenceSearchEngine(
        modelRouter: AIModelRouter(deepSeekProvider: edge),
      );

      final validPdf = await engine.executeSearch(
        inputDescriptor: UniversalInputDescriptor(
          id: 'doc_real_1',
          type: UserInputType.documentPdf,
          source: InputSourceType.filePicker,
          rawContent: 'Summarize serum ferritin and HbA1c',
          filePath: 'lab_panel.pdf',
          fileBytes: makePdfBytes(),
          mimeType: 'application/pdf',
          createdAt: DateTime.now(),
        ),
      );

      expect(edge.recordedRequests.length, 1);
      expect(edge.recordedRequests.first.taskType, ModelTaskType.multimodalDocumentInquiry);
      expect(edge.recordedRequests.first.multimodalDocumentBase64, isNotNull);
      expect(validPdf.responseType, UniversalResponseType.researchSynthesis);
      expect(validPdf.detailedExplanation, contains('Serum Ferritin'));
      expect(validPdf.evidence.citations.any((c) => c.title.contains('Extracted Document Clinical Reference')), isFalse);

      final corruptPdf = await engine.executeSearch(
        inputDescriptor: UniversalInputDescriptor(
          id: 'doc_bad_1',
          type: UserInputType.documentPdf,
          source: InputSourceType.filePicker,
          rawContent: 'Read bad pdf',
          filePath: 'corrupt.pdf',
          fileBytes: Uint8List.fromList([0x00, 0x01, 0x02, 0x03, 0x04]),
          mimeType: 'application/pdf',
          createdAt: DateTime.now(),
        ),
      );
      expect(corruptPdf.responseType, UniversalResponseType.error);
      expect(corruptPdf.heroAnswer, contains('%PDF'));
    });

    test('Video MP4 payload forwards real video bytes and builds honest VideoUnderstandingArtifact without hardcoded mock', () async {
      final edge = _FakeEdgeMultimodalProvider();
      final engine = DefaultUniversalIntelligenceSearchEngine(
        modelRouter: AIModelRouter(deepSeekProvider: edge),
      );

      final validVid = await engine.executeSearch(
        inputDescriptor: UniversalInputDescriptor(
          id: 'vid_real_1',
          type: UserInputType.videoUpload,
          source: InputSourceType.filePicker,
          rawContent: 'Fact-check this clip',
          filePath: 'reel.mp4',
          fileBytes: makeMp4Bytes(),
          mimeType: 'video/mp4',
          createdAt: DateTime.now(),
        ),
      );

      expect(edge.recordedRequests.length, 1);
      expect(edge.recordedRequests.first.taskType, ModelTaskType.multimodalVideoInquiry);
      expect(edge.recordedRequests.first.multimodalVideoBase64, isNotNull);
      expect(validVid.responseType, UniversalResponseType.researchSynthesis);
      expect(validVid.videoAnalysis, isNotNull);
      expect(validVid.detailedExplanation, contains('glycemic blunting'));
      expect(validVid.evidence.citations.any((c) => c.authorsOrJournal == 'J Med Internet Res'), isFalse);

      final emptyVid = await engine.executeSearch(
        inputDescriptor: UniversalInputDescriptor(
          id: 'vid_bad_1',
          type: UserInputType.videoUpload,
          source: InputSourceType.filePicker,
          rawContent: 'Bad video',
          fileBytes: Uint8List(0),
          mimeType: 'video/mp4',
          createdAt: DateTime.now(),
        ),
      );
      expect(emptyVid.responseType, UniversalResponseType.error);
    });

    test('Unauthenticated 401 failure on uploaded media surfaces clear error without faking analysis', () async {
      final edge = _FakeEdgeMultimodalProvider(
        shouldFail: true,
        failCategory: AIErrorCategory.aiProviderAuthenticationFailed,
      );
      final engine = DefaultUniversalIntelligenceSearchEngine(
        modelRouter: AIModelRouter(deepSeekProvider: edge),
      );

      final unauthPdf = await engine.executeSearch(
        inputDescriptor: UniversalInputDescriptor(
          id: 'doc_unauth',
          type: UserInputType.documentPdf,
          source: InputSourceType.filePicker,
          rawContent: 'Analyze pdf',
          fileBytes: makePdfBytes(),
          mimeType: 'application/pdf',
          createdAt: DateTime.now(),
        ),
      );
      expect(unauthPdf.responseType, UniversalResponseType.error);
    });
  });
}
