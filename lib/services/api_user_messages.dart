import 'segmind_video_face_swap_service.dart';
import 'temporary_image_host.dart';

/// Short, actionable copy for UI [SnackBar]s and error cards.
String userMessageForUpload(Object error) {
  if (error is TemporaryImageHostException) {
    final m = error.message.toLowerCase();
    if (m.contains('failed (4') || m.contains('failed (5')) {
      return 'Upload failed (server error). Check your connection and try again.';
    }
    if (m.contains('did not return a url')) {
      return 'Host did not return a link. Try again in a moment.';
    }
    if (m.contains('upload failed')) {
      return 'Could not upload the file. Try a smaller file or retry.';
    }
  }
  return error.toString();
}


String userMessageForSegmind(Object error) {
  if (error is SegmindApiException) {
    final code = error.statusCode;
    final msg = (error.message ?? '').toLowerCase();
    final body = error.body.toLowerCase();

    if (code == 401) {
      return 'Segmind rejected the API key. Check x-api-key in the app.';
    }
    if (code == 403) {
      return 'Segmind denied this request (forbidden or insufficient credits).';
    }
    if (code == 406) {
      return 'Not enough Segmind credits for this request.';
    }
    if (code == 429) {
      return 'Segmind rate limit reached. Wait a bit and try again.';
    }
    if (code == 400) {
      return 'Segmind could not process the request. Check your image/video URLs and parameters.';
    }
    if (code >= 500) {
      return 'Segmind is having issues. Try again in a few minutes.';
    }
    if (body.contains('credit') || msg.contains('credit')) {
      return 'Credits or billing issue on Segmind. Check your account.';
    }
    if (body.contains('face') || msg.contains('face')) {
      return 'Face swap needs a clear face in the image and video. Try different sources.';
    }
    if (error.message != null && error.message!.isNotEmpty) {
      return error.message!;
    }
  }
  return error.toString();
}
