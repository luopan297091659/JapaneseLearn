import 'package:flutter_test/flutter_test.dart';
import 'package:Kotabi/models/models.dart';
import 'package:Kotabi/services/study_background_service.dart';

void main() {
  const word = VocabularyModel(
    id: 'word',
    word: '猫',
    reading: 'ねこ',
    meaningZh: '猫',
    partOfSpeech: 'noun',
    jlptLevel: 'N5',
  );
  const lesson = GrammarLessonModel(
    id: 'grammar',
    title: 'です',
    pattern: 'です',
    jlptLevel: 'N5',
    examples: [],
  );

  test('cached entries and mixed SRS cards retain their content and order',
      () async {
    final entries = [
      StudyQueueEntry.vocabulary(word.id, cached: word),
      StudyQueueEntry.card(const SrsCardModel(
        id: 'card',
        cardType: 'grammar',
        refId: 'grammar',
        repetitions: 0,
        easeFactor: 2.5,
        intervalDays: 0,
        dueDate: '',
        isGraduated: false,
        content: lesson,
      )),
    ];
    expect(await entries[0].load(), same(word));
    expect(await entries[1].load(), same(lesson));
    expect(entries.map((entry) => entry.id), ['word', 'grammar']);
  });
}
