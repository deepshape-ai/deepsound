/// Pure date/time helpers for recording timestamps and relative-time labels.
DateTime? recordingDateFromFileId(int? fileId) {
  if (fileId != null && fileId > 1000000000 && fileId < 20000000000) {
    return DateTime.fromMillisecondsSinceEpoch(fileId * 1000);
  }
  return null;
}

/// Formats [date] as `yyyy-MM-dd HH:mm`.
String formatRecordingDateTime(DateTime date) {
  String pad2(int value) => value.toString().padLeft(2, '0');
  final year = date.year.toString().padLeft(4, '0');
  return '$year-${pad2(date.month)}-${pad2(date.day)} '
      '${pad2(date.hour)}:${pad2(date.minute)}';
}

/// Formats elapsed time between [date] and [now] in Chinese, e.g. `5分钟以前`,
/// `3小时4分钟以前`, or `1天3小时以前`.
String? formatRelativeTimeAgo(DateTime date, {DateTime? now}) {
  final reference = now ?? DateTime.now();
  final diff = reference.difference(date);
  if (diff.isNegative) {
    return diff.abs() < const Duration(minutes: 1) ? '刚刚' : null;
  }
  if (diff.inMinutes < 1) {
    return '刚刚';
  }
  if (diff.inHours < 1) {
    return '${diff.inMinutes}分钟以前';
  }
  if (diff.inDays < 1) {
    final hours = diff.inHours;
    final minutes = diff.inMinutes % 60;
    return minutes > 0 ? '$hours小时$minutes分钟以前' : '$hours小时以前';
  }
  final days = diff.inDays;
  final hours = diff.inHours % 24;
  return hours > 0 ? '$days天$hours小时以前' : '$days天以前';
}
