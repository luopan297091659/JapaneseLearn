import 'dart:async';
import 'dart:io';

import 'package:flutter_tts/flutter_tts.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:just_audio/just_audio.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/app_config.dart';
import '../models/models.dart';
import '../services/api_service.dart';
import '../widgets/furigana_text.dart' show stripFuriganaMarkup;
import 'audio_manager.dart';
import 'japanese_text_utils.dart';

/// Keeps the original review order when vocabulary and grammar are mixed.
class SrsStudySequence {
  final List<SrsCardModel> cards;
  final int index;
  final bool automatic;
  const SrsStudySequence(this.cards, this.index, {this.automatic = false});

  void openNextRoute(BuildContext context, int target,
      {required bool automatic}) {
    final card = cards[target];
    final path = card.content is VocabularyModel
        ? '/vocabulary/${card.refId}'
        : '/grammar/${card.refId}';
    context.pushReplacement(path,
        extra: SrsStudySequence(cards, target, automatic: automatic));
  }
}

class StudyPlaybackSettings {
  static const _key = 'study_playback_count';
  static Future<int> read() async =>
      ((await SharedPreferences.getInstance()).getInt(_key) ?? 1).clamp(1, 10);
  static Future<void> save(int count) async {
    await (await SharedPreferences.getInstance())
        .setInt(_key, count.clamp(1, 10));
  }
}

class StudySpeech {
  final String text;
  final String? url;
  final bool chinese;
  const StudySpeech(this.text, {this.url, this.chinese = false});
}

List<StudySpeech> vocabularySpeech(VocabularyModel word) => [
      StudySpeech(ttsText(word.word, word.reading), url: word.audioUrl),
      StudySpeech(word.meaningZh, chinese: true),
      if (word.exampleSentences.isNotEmpty)
        for (final example in word.exampleSentences) ...[
          StudySpeech(
            example.reading?.trim().isNotEmpty == true
                ? example.reading!
                : example.sentence,
            url: example.audioUrl?.trim().isNotEmpty == true
                ? example.audioUrl
                : (identical(example, word.exampleSentences.first)
                    ? word.exampleAudioUrl
                    : null),
          ),
          StudySpeech(example.meaningZh ?? '', chinese: true),
        ]
      else ...[
        StudySpeech(word.exampleSentence ?? '', url: word.exampleAudioUrl),
        StudySpeech(word.exampleMeaningZh ?? '', chinese: true),
      ],
    ];

List<StudySpeech> grammarSpeech(GrammarLessonModel lesson) => [
      StudySpeech(stripFuriganaMarkup(lesson.pattern)),
      StudySpeech(lesson.titleZh ?? '', chinese: true),
      for (final example in lesson.examples) ...[
        StudySpeech(
          example.reading?.trim().isNotEmpty == true
              ? example.reading!
              : example.sentence,
          url: example.audioUrl,
        ),
        StudySpeech(example.meaningZh, chinese: true),
      ],
    ];

/// Runs one item at a time. A generation change cancels pending playback.
class AutomaticStudyPlayer {
  static const _iosSpeech = MethodChannel('kotabi/study_speech');
  final AudioPlayer _audio = AudioPlayer();
  final FlutterTts _tts = FlutterTts();
  final Map<(String, String), String> _renderedSpeech = {};
  int _generation = 0;
  bool _disposed = false;
  bool _rendering = false;

  Future<bool> _playRenderedIos(
      String text, String language, bool Function() active) async {
    final key = (language, text);
    String? path = _renderedSpeech[key];
    try {
      if (path == null) {
        _rendering = true;
        try {
          path = await _iosSpeech.invokeMethod<String>('render', {
            'text': text,
            'language': language,
          }).timeout(const Duration(minutes: 2));
        } finally {
          _rendering = false;
        }
        if (path == null) return false;
        if (!active()) {
          await _deleteSpeechFile(path);
          return false;
        }
        _renderedSpeech[key] = path;
        if (_renderedSpeech.length > 64) {
          final oldest = _renderedSpeech.keys.first;
          final oldPath = _renderedSpeech.remove(oldest);
          if (oldPath != null) await _deleteSpeechFile(oldPath);
        }
      }
      if (!active()) return false;
      await AudioManager.instance.requestPlay(_audio);
      if (!active()) return false;
      await _audio.setFilePath(path);
      if (!active()) return false;
      await _audio.play().timeout(const Duration(minutes: 3));
      return active();
    } catch (error) {
      debugPrint('iOS study speech playback failed: $error');
      if (_rendering || error is TimeoutException) {
        try { await _iosSpeech.invokeMethod<void>('cancel'); } catch (_) {}
      }
      return false;
    } finally {
      try { await _audio.stop(); } catch (_) {}
    }
  }

  Future<void> _deleteSpeechFile(String path) async {
    try { await File(path).delete(); } catch (_) {}
  }

  Future<void> prepareBackground() async {
    if (Platform.isIOS) {
      // Keep TTS on the same playback session as the background audio player.
      await _tts.setIosAudioCategory(
        IosTextToSpeechAudioCategory.playback,
        const [],
        IosTextToSpeechAudioMode.spokenAudio,
      );
      await _tts.autoStopSharedSession(false);
    }
    await _tts.setVolume(1.0);
  }

  Future<void> play(List<StudySpeech> items, int count) async {
    final generation = ++_generation;
    bool active() => !_disposed && generation == _generation;
    for (var repeat = 0; repeat < count && active(); repeat++) {
      for (final item in items) {
        if (!active()) return;
        if (item.text.trim().isEmpty && (item.url?.isEmpty ?? true)) continue;
        var played = false;
        final url = item.url;
        if (!item.chinese && url != null && url.isNotEmpty) {
          try {
            await AudioManager.instance.requestPlay(_audio);
            if (!active()) return;
            final fullUrl =
                url.startsWith('/') ? AppConfig.serverRoot + url : url;
            if (fullUrl.startsWith(AppConfig.serverRoot)) {
              final path = await apiService.downloadToTempFile(fullUrl);
              if (!active()) return;
              await _audio.setFilePath(path);
            } else {
              await _audio.setUrl(fullUrl);
            }
            if (!active()) return;
            await _audio.play().timeout(const Duration(minutes: 3));
            played = active();
            await _audio.stop();
          } catch (_) {
            await _audio.stop();
          }
        }
        if (played || !active() || item.text.trim().isEmpty) continue;
        if (Platform.isIOS) {
          final text = item.chinese
              ? item.text
              : normalizeJapaneseTtsText(item.text);
          if (await _playRenderedIos(
              text, item.chinese ? 'zh-CN' : 'ja-JP', active)) {
            continue;
          }
          if (!active()) return;
        }
        try {
          final language = item.chinese ? 'zh-CN' : 'ja-JP';
          // Skip unavailable languages, including devices without Chinese TTS.
          final available = Platform.isAndroid && item.chinese
              ? await _tts.isLanguageInstalled(language)
              : await _tts.isLanguageAvailable(language);
          if (available != true || !active()) continue;
          await AudioManager.instance.requestTts(_tts);
          if (!active()) return;
          await _tts.awaitSpeakCompletion(true);
          await _tts.setLanguage(language);
          await _tts.setSpeechRate(0.45);
          if (!active()) return;
          await _tts
              .speak(item.chinese
                  ? item.text
                  : normalizeJapaneseTtsText(item.text))
              .timeout(const Duration(minutes: 3));
        } catch (_) {
          // Continue with Japanese audio when the local TTS engine is absent.
        }
      }
      if (active()) {
        await Future<void>.delayed(const Duration(milliseconds: 700));
      }
    }
  }

  Future<void> stop() async {
    ++_generation;
    if (_disposed) return;
    if (Platform.isIOS && _rendering) {
      try { await _iosSpeech.invokeMethod<void>('cancel'); } catch (_) {}
    }
    try {
      await _audio.stop();
    } catch (_) {}
    try {
      await _tts.stop();
    } catch (_) {}
  }

  Future<void> dispose() async {
    await stop();
    try {
      await _tts.awaitSpeakCompletion(false);
    } catch (_) {}
    if (Platform.isIOS) {
      try {
        await _tts.autoStopSharedSession(true);
      } catch (_) {}
    }
    _disposed = true;
    ++_generation;
    await _audio.dispose();
    for (final path in _renderedSpeech.values) {
      await _deleteSpeechFile(path);
    }
    _renderedSpeech.clear();
  }
}
