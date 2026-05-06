import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

const String kSegmindVideoFaceSwapUrl =
    'https://api.segmind.com/v1/videofaceswap';
const String _kSegmindHistoryFileName = 'segmind_response_history.json';

/// Default Segmind `x-api-key` (override via [SegmindVideoFaceSwapService.apiKey] if needed).
const String kSegmindDefaultApiKey = 'SG_c21c6a8415195aa2';

class SegmindVideoFaceSwapService {
  SegmindVideoFaceSwapService({
    this.apiKey = kSegmindDefaultApiKey,
    http.Client? client,
  }) : _client = client ?? http.Client();

  final String apiKey;
  final http.Client _client;
  final List<SegmindResponseRecord> _responseHistory = <SegmindResponseRecord>[];

  List<SegmindResponseRecord> get responseHistory =>
      List<SegmindResponseRecord>.unmodifiable(_responseHistory);

  Future<void> loadResponseHistory() async {
    try {
      final file = await _historyFile();
      if (!await file.exists()) return;
      final text = await file.readAsString();
      final decoded = jsonDecode(text);
      if (decoded is! List) return;

      _responseHistory
        ..clear()
        ..addAll(
          decoded
              .whereType<Map>()
              .map((e) => SegmindResponseRecord.fromJson(Map<String, dynamic>.from(e))),
        );
    } catch (_) {
      // Ignore malformed history data and keep app usable.
    }
  }

  void clearResponseHistory() {
    _responseHistory.clear();
    unawaited(_persistResponseHistory());
  }

  void dispose() {
    _client.close();
  }

  /// POSTs to Segmind and writes decoded video bytes to an `.mp4` under app
  /// documents (`…/Documents/segmind_faceswap/`) so history can replay later.
  Future<File> videoFaceSwapToTempFile({
    required String sourceImgUrl,
    required String videoInputUrl,
    bool faceRestore = true,
    String inputFacesIndex = '0',
    String sourceFacesIndex = '0',
    num faceRestoreVisibility = 1,
    num codeformerWeight = 0.95,
    String detectGenderInput = 'no',
    String detectGenderSource = 'no',
    int frameLoadCap = 0,
    bool base64 = false,
  }) async {
    final uri = Uri.parse(kSegmindVideoFaceSwapUrl);
    final payload = <String, dynamic>{
      'source_img': sourceImgUrl,
      'video_input': videoInputUrl,
      'face_restore': faceRestore,
      'input_faces_index': inputFacesIndex,
      'source_faces_index': sourceFacesIndex,
      'face_restore_visibility': faceRestoreVisibility,
      'codeformer_weight': codeformerWeight,
      'detect_gender_input': detectGenderInput,
      'detect_gender_source': detectGenderSource,
      'frame_load_cap': frameLoadCap,
      'base_64': base64,
    };

    final response = await _client.post(
      uri,
      headers: {
        'Content-Type': 'application/json',
        'x-api-key': apiKey,
      },
      body: jsonEncode(payload),
    );

    if (response.statusCode < 200 || response.statusCode >= 300) {
      _addResponseRecord(
        SegmindResponseRecord(
          requestedAt: DateTime.now(),
          requestPayload: payload,
          statusCode: response.statusCode,
          contentType: response.headers['content-type'],
          errorBodyPreview: _shortBody(response.body),
        ),
      );
      throw SegmindApiException(
        statusCode: response.statusCode,
        body: response.body,
        message: _shortBody(response.body),
      );
    }

    final bytes = await _extractVideoBytes(response);
    final dir = await _savedFaceswapDirectory();
    final file = File(
      '${dir.path}/segmind_faceswap_${DateTime.now().millisecondsSinceEpoch}.mp4',
    );
    await file.writeAsBytes(bytes, flush: true);
    _addResponseRecord(
      SegmindResponseRecord(
        requestedAt: DateTime.now(),
        requestPayload: payload,
        statusCode: response.statusCode,
        contentType: response.headers['content-type'],
        outputFilePath: file.path,
      ),
    );
    return file;
  }

  String _shortBody(String body) {
    final t = body.trim();
    if (t.length <= 200) return t;
    return '${t.substring(0, 200)}…';
  }

  void _addResponseRecord(SegmindResponseRecord record) {
    _responseHistory.add(record);
    unawaited(_persistResponseHistory());
  }

  Future<File> _historyFile() async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/$_kSegmindHistoryFileName');
  }

  Future<Directory> _savedFaceswapDirectory() async {
    final root = await getApplicationDocumentsDirectory();
    final dir = Directory('${root.path}/segmind_faceswap');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<void> _persistResponseHistory() async {
    try {
      final file = await _historyFile();
      final rows = _responseHistory.map((e) => e.toJson()).toList(growable: false);
      await file.writeAsString(jsonEncode(rows), flush: true);
    } catch (_) {
      // Best-effort persistence; runtime flow should not fail here.
    }
  }
}

class SegmindResponseRecord {
  SegmindResponseRecord({
    required this.requestedAt,
    required this.requestPayload,
    required this.statusCode,
    this.contentType,
    this.outputFilePath,
    this.errorBodyPreview,
  });

  final DateTime requestedAt;
  final Map<String, dynamic> requestPayload;
  final int statusCode;
  final String? contentType;
  final String? outputFilePath;
  final String? errorBodyPreview;

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'requestedAt': requestedAt.toIso8601String(),
      'requestPayload': requestPayload,
      'statusCode': statusCode,
      'contentType': contentType,
      'outputFilePath': outputFilePath,
      'errorBodyPreview': errorBodyPreview,
    };
  }

  factory SegmindResponseRecord.fromJson(Map<String, dynamic> json) {
    final requestedAtRaw = json['requestedAt'];
    return SegmindResponseRecord(
      requestedAt: requestedAtRaw is String
          ? DateTime.tryParse(requestedAtRaw) ?? DateTime.fromMillisecondsSinceEpoch(0)
          : DateTime.fromMillisecondsSinceEpoch(0),
      requestPayload: (json['requestPayload'] is Map)
          ? Map<String, dynamic>.from(json['requestPayload'] as Map)
          : <String, dynamic>{},
      statusCode: (json['statusCode'] as num?)?.toInt() ?? 0,
      contentType: json['contentType'] as String?,
      outputFilePath: json['outputFilePath'] as String?,
      errorBodyPreview: json['errorBodyPreview'] as String?,
    );
  }
}

Future<Uint8List> _extractVideoBytes(http.Response response) async {
  final ctype = response.headers['content-type']?.toLowerCase() ?? '';
  final raw = response.bodyBytes;

  if (ctype.contains('video/') ||
      _looksLikeMp4(raw) ||
      _looksLikeWebM(raw)) {
    return Uint8List.fromList(raw);
  }

  final text = utf8.decode(raw, allowMalformed: true).trim();

  if (text.startsWith('{') || text.startsWith('[')) {
    try {
      final decoded = jsonDecode(text);
      if (decoded is Map<String, dynamic>) {
        for (final key in const [
          'output',
          'result',
          'video',
          'data',
          'hex',
          'file',
          'response',
          'output_video',
          'video_url',
          'url',
          'output_url',
        ]) {
          final v = decoded[key];
          if (v is String && v.isNotEmpty) {
            final b = await _decodeStringPayload(v);
            if (b != null) return b;
          }
        }
      }
    } catch (_) {
      // fall through to hex / base64
    }
  }

  final hexBytes = _tryDecodeHex(text);
  if (hexBytes != null) return hexBytes;

  try {
    final b64 = base64Decode(text);
    if (b64.length > 64) return Uint8List.fromList(b64);
  } catch (_) {}

  throw SegmindApiException(
    statusCode: response.statusCode,
    body: text.length > 500 ? '${text.substring(0, 500)}…' : text,
    message: 'Could not parse Segmind response as video, hex, or base64.',
  );
}

bool _looksLikeMp4(List<int> bytes) {
  if (bytes.length < 12) return false;
  return bytes[4] == 0x66 &&
      bytes[5] == 0x74 &&
      bytes[6] == 0x79 &&
      bytes[7] == 0x70;
}

bool _looksLikeWebM(List<int> bytes) {
  if (bytes.length < 4) return false;
  return bytes[0] == 0x1a && bytes[1] == 0x45 && bytes[2] == 0xdf && bytes[3] == 0xa3;
}

Future<Uint8List?> _decodeStringPayload(String value) async {
  final t = value.trim();
  if (t.startsWith('http://') || t.startsWith('https://')) {
    final r = await http.get(Uri.parse(t));
    if (r.statusCode < 200 || r.statusCode >= 300) return null;
    return Uint8List.fromList(r.bodyBytes);
  }
  final hex = _tryDecodeHex(t);
  if (hex != null) return hex;
  try {
    final b64 = base64Decode(t);
    if (b64.length > 64) return Uint8List.fromList(b64);
  } catch (_) {}
  return null;
}

Uint8List? _tryDecodeHex(String input) {
  var s = input.trim();
  if (s.startsWith('0x') || s.startsWith('0X')) {
    s = s.substring(2);
  }
  s = s.replaceAll(RegExp(r'\s'), '');
  if (s.length < 32 || s.length % 2 != 0) return null;
  if (!RegExp(r'^[0-9a-fA-F]+$').hasMatch(s)) return null;
  final out = Uint8List(s.length ~/ 2);
  for (var i = 0; i < out.length; i++) {
    out[i] = int.parse(s.substring(i * 2, i * 2 + 2), radix: 16);
  }
  return out;
}

class SegmindApiException implements Exception {
  SegmindApiException({
    required this.statusCode,
    required this.body,
    this.message,
  });

  final int statusCode;
  final String body;
  final String? message;

  @override
  String toString() =>
      'SegmindApiException($statusCode): ${message ?? body}';
}
