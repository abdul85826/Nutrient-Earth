// ==============================================================================
// Nutrient Earth — Direct Ministry of AYUSH Research Portal Client
// Native REST Client for https://arp.ayush.gov.in/arp/getFilter_Search_data
// Parses authentic peer-reviewed & government-indexed AYUSH literature records
// without fabricating citations or falling back to mock entries.
// ==============================================================================

import 'package:crypto/crypto.dart';
import 'dart:convert';
import 'package:http/http.dart' as http;

import 'direct_source_client.dart';

class AyushPortalRecord {
  final int id;
  final String arpId;
  final String articleId;
  final String system;
  final String title;
  final String? journalDetailsText;
  final String landingUrl;
  final String rawSha256;

  const AyushPortalRecord({
    required this.id,
    required this.arpId,
    required this.articleId,
    required this.system,
    required this.title,
    this.journalDetailsText,
    required this.landingUrl,
    required this.rawSha256,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'arpId': arpId,
        'articleId': articleId,
        'system': system,
        'title': title,
        'journalDetailsText': journalDetailsText,
        'landingUrl': landingUrl,
        'rawSha256': rawSha256,
      };
}

class AyushSearchOutcome {
  final List<AyushPortalRecord> records;
  final bool sourceAvailable;
  final int? httpStatus;
  final int latencyMs;
  final String? errorMessage;

  const AyushSearchOutcome({
    required this.records,
    required this.sourceAvailable,
    this.httpStatus,
    this.latencyMs = 0,
    this.errorMessage,
  });
}

class DirectAyushClient extends DirectSourceClient {
  DirectAyushClient({http.Client? httpClient})
      : super(
          sourceId: 'AYUSH_RESEARCH_PORTAL',
          baseUrl: 'https://arp.ayush.gov.in/arp/',
          maxRequestsPerSecond: 2.0,
          connectTimeout: const Duration(seconds: 8),
          httpClient: httpClient,
        );

  @override
  Map<String, String> defaultHeaders() => {
        'Accept': 'application/json, text/plain, */*',
        'User-Agent': 'NutrientEarth-ResearchEngine/1.0 (evidence@nutrientearth.org)',
        'Referer': 'https://arp.ayush.gov.in/arp/research_advance_search',
        'X-Requested-With': 'XMLHttpRequest',
        'Origin': 'https://arp.ayush.gov.in',
        'Content-Type': 'application/x-www-form-urlencoded',
      };

  /// Executes a live search against the AYUSH Research Portal search endpoint.
  Future<AyushSearchOutcome> searchRecords(
    String query, {
    int pageLength = 5,
    int startPage = 0,
  }) async {
    final clean = query.trim();
    if (clean.isEmpty) {
      return const AyushSearchOutcome(
        records: [],
        sourceAvailable: true,
        httpStatus: 200,
      );
    }

    final stopwatch = Stopwatch()..start();
    try {
      await rateLimiter.acquire();
      final uri = Uri.parse('${baseUrl}getFilter_Search_data');
      final response = await _postForm(
        uri,
        body: {
          'startPage': startPage.toString(),
          'pageLength': pageLength.toString(),
          'Search': clean,
          'orderColunm': '1',
          'orderType': 'asc',
          'arp_id': '0',
          'artid': '0',
          'system_id': '0',
          'app_status': '1',
          'category': '0',
          'keyword_string': '',
          'jsonData': '',
        },
      );
      stopwatch.stop();

      if (response.statusCode != 200) {
        return AyushSearchOutcome(
          records: const [],
          sourceAvailable: false,
          httpStatus: response.statusCode,
          latencyMs: stopwatch.elapsedMilliseconds,
          errorMessage: 'AYUSH Portal returned HTTP ${response.statusCode}',
        );
      }

      final decoded = jsonDecode(response.body);
      if (decoded is! List) {
        return AyushSearchOutcome(
          records: const [],
          sourceAvailable: false,
          httpStatus: response.statusCode,
          latencyMs: stopwatch.elapsedMilliseconds,
          errorMessage: 'Unexpected non-list response from AYUSH Research Portal',
        );
      }

      final sha = sha256.convert(response.bodyBytes).toString();
      final parsedRecords = <AyushPortalRecord>[];

      for (final raw in decoded) {
        if (raw is! Map) continue;
        final row = Map<String, dynamic>.from(raw);
        final id = int.tryParse(row['id']?.toString() ?? '') ?? 0;
        final arpId = row['arp_id']?.toString() ?? '';
        final artid = row['artid']?.toString() ?? '';
        final system = row['system']?.toString() ?? 'AYUSH';
        final rawHtml = row['journal_details']?.toString() ?? '';

        final title = _extractTitle(rawHtml);
        if (title.isEmpty) continue;

        final plainDetails = _stripHtml(rawHtml);
        parsedRecords.add(
          AyushPortalRecord(
            id: id,
            arpId: arpId,
            articleId: artid,
            system: system,
            title: title,
            journalDetailsText: plainDetails,
            landingUrl: id > 0
                ? 'https://arp.ayush.gov.in/arp/View_Res_Landing_Url?rp6=$id'
                : 'https://arp.ayush.gov.in/arp/research_advance_search',
            rawSha256: sha,
          ),
        );
      }

      return AyushSearchOutcome(
        records: parsedRecords,
        sourceAvailable: true,
        httpStatus: response.statusCode,
        latencyMs: stopwatch.elapsedMilliseconds,
      );
    } catch (e) {
      stopwatch.stop();
      return AyushSearchOutcome(
        records: const [],
        sourceAvailable: false,
        latencyMs: stopwatch.elapsedMilliseconds,
        errorMessage: 'AYUSH Research Portal connection failed: $e',
      );
    }
  }

  Future<http.Response> _postForm(
    Uri uri, {
    required Map<String, String> body,
  }) async {
    return await rawHttpClient
        .post(uri, headers: defaultHeaders(), body: body)
        .timeout(connectTimeout);
  }

  static String _extractTitle(String html) {
    final titleAnchor = RegExp(
      r'class="[^"]*custom-dv-title[^"]*"[^>]*>(.*?)</a>',
      caseSensitive: false,
      dotAll: true,
    ).firstMatch(html);
    if (titleAnchor != null) {
      return _stripHtml(titleAnchor.group(1) ?? '');
    }
    final stripped = _stripHtml(html);
    return stripped.length > 160 ? stripped.substring(0, 160) : stripped;
  }

  static String _stripHtml(String html) {
    return html
        .replaceAll(RegExp(r'<[^>]*>'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }
}
