/// Stable web association, independent of local transcription and file names.
class MinutesTranscriptLink {
  static const host = 'minutes.deepshape.cn';
  static final _id = RegExp(r'^[A-Za-z0-9_-]+$');

  static Uri parse(String value) {
    final uri = Uri.tryParse(value.trim());
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host != host ||
        uri.userInfo.isNotEmpty ||
        (uri.hasPort && uri.port != 443) ||
        uri.pathSegments.length != 2 ||
        uri.pathSegments.first != 't' ||
        !_id.hasMatch(uri.pathSegments.last)) {
      throw const FormatException(
        '请输入 https://minutes.deepshape.cn/t/ 开头的稿件链接',
      );
    }
    // Store no query/fragment that could carry credentials or transient state.
    return Uri.https(host, '/t/${uri.pathSegments.last}');
  }

  static Uri fromReceipt(String id, Uri url) {
    try {
      return parse(url.toString());
    } on FormatException {
      if (!_id.hasMatch(id)) rethrow;
      return Uri.https(host, '/t/$id');
    }
  }

  static String? jobIdFrom(Uri? link) {
    if (link == null) return null;
    try {
      return parse(link.toString()).pathSegments.last;
    } on FormatException {
      return null;
    }
  }
}
