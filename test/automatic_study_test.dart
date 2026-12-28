import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:Kotabi/models/models.dart';
import 'package:Kotabi/utils/automatic_study.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('playback count defaults to one and is limited to ten', () async {
    SharedPreferences.setMockInitialValues({});
    expect(await StudyPlaybackSettings.read(), 1);
    await StudyPlaybackSettings.save(15);
    expect(await StudyPlaybackSettings.read(), 10);
    await StudyPlaybackSettings.save(0);
    expect(await StudyPlaybackSettings.read(), 1);
  });

  test('vocabulary sequence alternates Japanese and Chinese content', () {
    const word = VocabularyModel(
      id: '1',
      word: '猫',
      reading: 'ねこ',
      meaningZh: '猫',
      partOfSpeech: 'noun',
      jlptLevel: 'N5',
      audioUrl: '/word.mp3',
      exampleSentences: [
        VocabularyExampleModel(
          sentence: '猫がいる。',
          meaningZh: '有一只猫。',
          audioUrl: '/example.mp3',
        )
      ],
    );
    final speech = vocabularySpeech(word);
    expect(speech.map((s) => s.chinese), [false, true, false, true]);
    expect(speech.first.url, '/word.mp3');
    expect(speech[2].url, '/example.mp3');
    expect(speech.last.text, '有一只猫。');
  });

  test('example uses reading and legacy audio when its own audio is missing',
      () {
    const word = VocabularyModel(
      id: '2',
      word: '猫',
      reading: 'ねこ',
      meaningZh: '猫',
      partOfSpeech: 'noun',
      jlptLevel: 'N5',
      exampleAudioUrl: '/legacy.mp3',
      exampleSentences: [
        VocabularyExampleModel(
          sentence: '猫がいる。',
          reading: 'ねこがいる。',
          meaningZh: '有一只猫。',
        )
      ],
    );
    final example = vocabularySpeech(word)[2];
    expect(example.text, 'ねこがいる。');
    expect(example.url, '/legacy.mp3');
  });
}
