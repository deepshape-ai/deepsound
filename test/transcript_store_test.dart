import 'package:anker_recorder/state/transcript_store.dart';
import 'package:anker_recorder/state/recording.dart';
import 'package:anker_recorder/ai/speech_provider.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('recording notes round-trip without becoming transcript text', () {
    const note = '客户会议\n下次跟进：周五';
    final decoded = TranscriptStore.decode(
      TranscriptStore.encode(
        byPath: const {},
        byFileId: const {},
        aliasesByPath: const {},
        aliasesByFileId: const {},
        notes: const {'file:1783917051': note},
      ),
    );
    expect(decoded.notes, {'file:1783917051': note});
    expect(decoded.byFileId, isEmpty);
    expect(TranscriptStore.decode({}).notes, isEmpty);
    expect(
      TranscriptStore.decode({
        'notes': {'file:1': 4, 'file:2': '  ', 'file:3': ' valid '},
      }).notes,
      {'file:3': 'valid'},
    );
  });
  test(
    'Minutes links survive JSON persistence and legacy data stays compatible',
    () {
      const url = 'https://minutes.deepshape.cn/t/20261130-4ed569fa';
      final encoded = TranscriptStore.encode(
        byPath: const {},
        byFileId: const {},
        aliasesByPath: const {},
        aliasesByFileId: const {},
        minutesLinks: const {'file:1783917051': url},
      );
      expect(TranscriptStore.decode(encoded).minutesLinks, {
        'file:1783917051': url,
      });
      expect(TranscriptStore.decode({'version': 2}).minutesLinks, isEmpty);
      final malformed = TranscriptStore.decode({
        'minutesLinks': {
          'file:1': 'https://evil.example/t/x',
          'file:2': 'https://minutes.deepshape.cn/',
          'file:3': '$url?temporary=1#text',
          'file:4': 123,
        },
      });
      expect(malformed.minutesLinks, {'file:3': url});
    },
  );
  test('legacy transcript data loads with empty speaker aliases', () {
    final data = TranscriptStore.decode({
      'byPath': {'/tmp/123.wav': '说话人 1：你好'},
      'byFileId': {'123': '说话人 1：你好'},
    });

    expect(data.byPath['/tmp/123.wav'], '说话人 1：你好');
    expect(data.byFileId[123], '说话人 1：你好');
    expect(data.aliasesByPath, isEmpty);
    expect(data.aliasesByFileId, isEmpty);
  });

  test('speaker aliases round-trip through transcript JSON data', () {
    final encoded = TranscriptStore.encode(
      byPath: const {'/tmp/123.wav': '说话人 1：你好'},
      byFileId: const {123: '说话人 1：你好'},
      aliasesByPath: const {
        '/tmp/123.wav': {'1': '张三'},
      },
      aliasesByFileId: const {
        123: {'1': '张三'},
      },
    );
    final data = TranscriptStore.decode(encoded);

    expect(data.aliasesByPath['/tmp/123.wav'], {'1': '张三'});
    expect(data.aliasesByFileId[123], {'1': '张三'});
  });

  test(
    'provider and revision-bound translation round-trip with legacy source',
    () {
      final data = TranscriptStore.decode(
        TranscriptStore.encode(
          byPath: const {'/tmp/123.wav': 'Original'},
          byFileId: const {123: 'Original'},
          aliasesByPath: const {},
          aliasesByFileId: const {},
          metadata: const {
            'file:123': TranscriptMetadata(
              provider: SttProvider.apple,
              sourceLanguage: 'en-US',
              revision: 2,
            ),
          },
          translations: const {
            'file:123': RecordingTranslation(
              text: '译文',
              sourceLanguage: 'en-US',
              targetLanguage: 'zh',
              provider: SttProvider.apple,
              sourceRevision: 2,
            ),
          },
        ),
      );
      expect(data.byFileId[123], 'Original');
      expect(data.metadata['file:123']!.provider, SttProvider.apple);
      expect(data.translations['file:123']!.sourceRevision, 2);
      expect(data.translations['file:123']!.text, '译文');
      final malformed = TranscriptStore.decode({
        'translations': {
          'file:123': {'text': 5},
        },
      });
      expect(malformed.translations, isEmpty);
    },
  );
}
