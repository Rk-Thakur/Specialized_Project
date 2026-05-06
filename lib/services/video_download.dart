import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

/// Downloads a remote video to a temp file so native trimmer can open it.
Future<File> downloadVideoToTempFile(String url) async {
  final response = await http.get(Uri.parse(url));
  if (response.statusCode != 200) {
    throw Exception('Download failed (${response.statusCode})');
  }
  final dir = await getTemporaryDirectory();
  final path =
      '${dir.path}/video_edit_${DateTime.now().millisecondsSinceEpoch}.mp4';
  final file = File(path);
  await file.writeAsBytes(response.bodyBytes);
  return file;
}
