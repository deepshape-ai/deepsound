import 'package:anker_recorder/state/recorder_controller.dart';
import 'package:anker_recorder/ui/screens/recording_detail_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

void main() {
  const reference = RecordingReference(path: '/tmp/1783917051.wav');

  Future<void> pump(WidgetTester tester, _Controller c) async {
    await tester.pumpWidget(
      ChangeNotifierProvider<RecorderController>.value(
        value: c,
        child: const MaterialApp(
          home: RecordingDetailScreen(reference: reference),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    'default recording detail uses backend transcription and editable local notes',
    (tester) async {
      final c = _Controller()..exportedPaths = [reference.path!];
      addTearDown(c.dispose);
      expect(c.autoTranscribe, isFalse);
      await pump(tester, c);
      expect(find.text('转写录音'), findsNothing);
      expect(find.text('上传录音至 Minutes'), findsOneWidget);
      expect(find.text('上传至 Minutes，由后端生成纪要和逐字稿'), findsOneWidget);
      await tester.tap(find.byTooltip('添加备注'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('recording-note-input')),
        '项目沟通\n跟进方案',
      );
      await tester.tap(find.text('保存备注'));
      await tester.pumpAndSettle();
      expect(c.note, '项目沟通\n跟进方案');
      expect(find.text(c.note), findsOneWidget);
      await tester.tap(find.byTooltip('修改备注'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('recording-note-input')),
        '未保存修改',
      );
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(c.note, '项目沟通\n跟进方案');
      await tester.tap(find.byTooltip('修改备注'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('recording-note-input')),
        '新的备注',
      );
      await tester.tap(find.text('保存备注'));
      await tester.pumpAndSettle();
      expect(c.note, '新的备注');
      await tester.tap(find.byTooltip('修改备注'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('recording-note-input')),
        '',
      );
      await tester.tap(find.text('保存备注'));
      await tester.pumpAndSettle();
      expect(c.note, isEmpty);
      expect(find.byTooltip('添加备注'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('failed note save retains the draft for retry', (tester) async {
    final c = _Controller()
      ..exportedPaths = [reference.path!]
      ..failSave = true;
    addTearDown(c.dispose);
    await pump(tester, c);
    await tester.tap(find.byTooltip('添加备注'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('recording-note-input')),
      '保留草稿',
    );
    await tester.tap(find.text('保存备注'));
    await tester.pumpAndSettle();
    expect(find.text('备注未能保存，请重试'), findsOneWidget);
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('recording-note-input')))
          .controller!
          .text,
      '保留草稿',
    );
    c.failSave = false;
    await tester.tap(find.text('保存备注'));
    await tester.pumpAndSettle();
    expect(c.note, '保留草稿');
  });
}

class _Controller extends RecorderController {
  _Controller() : super(loadPersistedState: false);
  String note = '';
  bool failSave = false;
  @override
  String recordingNoteFor(RecordingReference reference) => note;
  @override
  Future<void> setRecordingNote(
    RecordingReference reference,
    String value,
  ) async {
    if (failSave) throw StateError('disk full');
    note = value.trim();
    notifyListeners();
  }
}
