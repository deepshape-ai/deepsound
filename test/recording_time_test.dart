import 'package:anker_recorder/state/recording_time.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('recordingDateFromFileId', () {
    test('returns local DateTime for unix-second file ids', () {
      const id = 1783917051;
      expect(
        recordingDateFromFileId(id),
        DateTime.fromMillisecondsSinceEpoch(id * 1000),
      );
    });

    test('returns null for null or non-timestamp ids', () {
      expect(recordingDateFromFileId(null), isNull);
      expect(recordingDateFromFileId(102), isNull);
      expect(recordingDateFromFileId(1000000000), isNull);
      expect(recordingDateFromFileId(20000000000), isNull);
    });
  });

  group('formatRecordingDateTime', () {
    test('formats as yyyy-MM-dd HH:mm with zero-padding', () {
      final date = DateTime(2026, 3, 5, 9, 4);
      expect(formatRecordingDateTime(date), '2026-03-05 09:04');
    });
  });

  group('formatRelativeTimeAgo', () {
    final now = DateTime(2026, 11, 30, 10, 45, 0);

    test('returns 刚刚 within one minute and for minor future clock skew', () {
      expect(
        formatRelativeTimeAgo(now.subtract(const Duration(seconds: 40)), now: now),
        '刚刚',
      );
      expect(
        formatRelativeTimeAgo(now.add(const Duration(seconds: 30)), now: now),
        '刚刚',
      );
    });

    test('returns null when date is more than one minute in the future', () {
      expect(
        formatRelativeTimeAgo(now.add(const Duration(minutes: 2)), now: now),
        isNull,
      );
    });

    test('formats minutes, hours+minutes, and days+hours in Chinese', () {
      expect(
        formatRelativeTimeAgo(now.subtract(const Duration(minutes: 5)), now: now),
        '5分钟以前',
      );
      expect(
        formatRelativeTimeAgo(
          now.subtract(const Duration(hours: 3, minutes: 4)),
          now: now,
        ),
        '3小时4分钟以前',
      );
      expect(
        formatRelativeTimeAgo(now.subtract(const Duration(hours: 3)), now: now),
        '3小时以前',
      );
      expect(
        formatRelativeTimeAgo(
          now.subtract(const Duration(days: 1, hours: 3, minutes: 12)),
          now: now,
        ),
        '1天3小时以前',
      );
      expect(
        formatRelativeTimeAgo(now.subtract(const Duration(days: 2)), now: now),
        '2天以前',
      );
    });
  });
}
