import 'dart:async';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';

/// Uploads to Litterbox for a short-lived public URL. Works for images and videos.
///
/// [onProgress] reports bytes sent of the file body (after [total] is known).
Future<String> uploadXFileToPublicUrl(
  XFile file, {
  void Function(int sent, int total)? onProgress,
}) async {
  final uri = Uri.parse(
    'https://litterbox.catbox.moe/resources/internals/api.php',
  );
  final request = http.MultipartRequest('POST', uri);
  request.fields['reqtype'] = 'fileupload';
  request.fields['time'] = '24h';

  final name = file.name.isNotEmpty ? file.name : 'upload.bin';

  try {
    final total = await file.length();
    if (total > 0) {
      var accumulated = 0;
      final stream = file.openRead().transform(
        StreamTransformer<Uint8List, List<int>>.fromHandlers(
          handleData: (data, sink) {
            accumulated += data.length;
            onProgress?.call(accumulated, total);
            sink.add(data);
          },
        ),
      );
      request.files.add(
        http.MultipartFile(
          'fileToUpload',
          stream,
          total,
          filename: name,
        ),
      );
    } else {
      throw StateError('zero length');
    }
  } catch (_) {
    final bytes = await file.readAsBytes();
    onProgress?.call(bytes.length, bytes.length);
    request.files.add(
      http.MultipartFile(
        'fileToUpload',
        Stream.value(bytes),
        bytes.length,
        filename: name,
      ),
    );
  }

  final streamed = await request.send();
  final body = await streamed.stream.bytesToString();
  if (streamed.statusCode != 200) {
    throw TemporaryImageHostException(
      'Upload failed (${streamed.statusCode}): $body',
    );
  }
  final url = body.trim();
  if (!url.startsWith('http')) {
    throw TemporaryImageHostException('Upload did not return a URL: $body');
  }
  return url;
}

class TemporaryImageHostException implements Exception {
  TemporaryImageHostException(this.message);
  final String message;

  @override
  String toString() => message;
}
