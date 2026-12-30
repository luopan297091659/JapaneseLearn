import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';

import '../models/models.dart';
import '../utils/automatic_study.dart';
import 'api_service.dart';

/// A queue entry can be loaded while the app is in the background.
class StudyQueueEntry {
  final String id;
  final Future<Object?> Function() load;

  const StudyQueueEntry(this.id, this.load);

  factory StudyQueueEntry.vocabulary(String id, {VocabularyModel? cached}) =>
      StudyQueueEntry(
          id, () async => cached ?? await apiService.getVocabularyById(id));

  factory StudyQueueEntry.grammar(String id, {GrammarLessonModel? cached}) =>
      StudyQueueEntry(
          id, () async => cached ?? await apiService.getGrammarLesson(id));

  factory StudyQueueEntry.card(SrsCardModel card) =>
      StudyQueueEntry(card.refId, () async => card.content);
}

typedef StudyTrackChanged = void Function(int index, Object content);

class _StudyRun {
  final Object owner;
  final player = AutomaticStudyPlayer();
  final silence = AudioPlayer(
    handleInterruptions: false,
    handleAudioSessionActivation: false,
  );
  final cancelled = Completer<void>();
  final done = Completer<void>();
  _StudyRun(this.owner);

  bool get isCancelled => cancelled.isCompleted;
  void cancel() {
    if (!isCancelled) cancelled.complete();
  }
}

/// Runs the entire queue independently of Flutter frames and navigation.
class StudyAudioHandler extends BaseAudioHandler {
  _StudyRun? _active;
  Object? _pendingOwner;
  int _request = 0;
  StreamSubscription<AudioInterruptionEvent>? _interruptions;
  StreamSubscription<void>? _noisy;

  Future<bool> run(
    Object owner,
    List<StudyQueueEntry> entries,
    int count,
    StudyTrackChanged? onTrack,
  ) async {
    final request = ++_request;
    _pendingOwner = owner;
    final previous = _active;
    if (previous != null) {
      previous.cancel();
      await previous.done.future;
    }
    if (request != _request) return false;
    _pendingOwner = null;
    final run = _StudyRun(owner);
    _active = run;
    AudioSession? session;
    AudioSessionConfiguration? previousConfiguration;
    try {
      session = await AudioSession.instance;
      previousConfiguration = session.configuration;
      await session.configure(AudioSessionConfiguration.speech());
      if (run.isCancelled || !await session.setActive(true)) return false;
      await run.player.prepareBackground();
      _interruptions = session.interruptionEventStream.listen((event) {
        if (event.begin) unawaited(cancel(owner));
      });
      _noisy = session.becomingNoisyEventStream
          .listen((_) => unawaited(cancel(owner)));
      // iOS can suspend an idle app between utterances. Keep a silent audio
      // track running only for the duration of the requested study session.
      await run.silence.setAsset('assets/audio/study_silence.wav');
      await run.silence.setLoopMode(LoopMode.one);
      if (run.isCancelled) return false;
      mediaItem.add(const MediaItem(id: 'study', title: '自动学习'));
      playbackState.add(PlaybackState(
        processingState: AudioProcessingState.ready,
        playing: true,
        controls: const [MediaControl.stop],
      ));
      unawaited(run.silence.play().catchError((Object error) {
        debugPrint('Study background audio failed: $error');
        run.cancel();
      }));
      var playedAny = false;
      for (var i = 0; i < entries.length && !run.isCancelled; i++) {
        final entry = entries[i];
        Object? content;
        try {
          content = await Future.any<Object?>([
            entry.load(),
            run.cancelled.future.then((_) => null),
          ]);
        } catch (error) {
          debugPrint('Study item could not be loaded: $error');
          continue;
        }
        if (run.isCancelled || content == null) break;
        final List<StudySpeech> speech;
        final String title;
        if (content is VocabularyModel) {
          speech = vocabularySpeech(content);
          title = content.word;
        } else if (content is GrammarLessonModel) {
          speech = grammarSpeech(content);
          title = content.title;
        } else {
          continue;
        }
        mediaItem.add(MediaItem(id: entry.id, title: title, album: '言旅自动学习'));
        onTrack?.call(i, content);
        await Future.any<void>([
          run.player.play(speech, count),
          run.cancelled.future,
        ]);
        if (!run.isCancelled) playedAny = true;
      }
      return !run.isCancelled && playedAny;
    } catch (error, stack) {
      debugPrint('Study background playback failed: $error\n$stack');
      return false;
    } finally {
      run.cancel();
      try {
        try {
          await run.player.dispose();
        } catch (error) {
          debugPrint('Study player cleanup failed: $error');
        }
        try {
          await run.silence.dispose();
        } catch (error) {
          debugPrint('Study audio cleanup failed: $error');
        }
        await _interruptions?.cancel();
        await _noisy?.cancel();
        _interruptions = null;
        _noisy = null;
        if (identical(_active, run)) {
          playbackState.add(PlaybackState(
            processingState: AudioProcessingState.idle,
            playing: false,
          ));
          mediaItem.add(null);
          try {
            await session?.setActive(false);
            if (previousConfiguration != null) {
              await session?.configure(previousConfiguration);
            }
          } catch (error) {
            debugPrint('Study audio session cleanup failed: $error');
          }
        }
      } finally {
        if (identical(_active, run)) _active = null;
        run.done.complete();
      }
    }
  }

  Future<void> cancel(Object owner) async {
    if (identical(_pendingOwner, owner)) {
      ++_request;
      _pendingOwner = null;
    }
    final run = _active;
    if (run == null || !identical(run.owner, owner)) return;
    run.cancel();
    await run.done.future;
  }

  @override
  Future<void> stop() async {
    final run = _active;
    if (run != null) await cancel(run.owner);
    await super.stop();
  }
}

Future<StudyAudioHandler>? _handler;

Future<StudyAudioHandler> _getHandler() {
  return _handler ??= AudioService.init(
    builder: StudyAudioHandler.new,
    config: const AudioServiceConfig(
      androidNotificationChannelId: 'com.kotabi.app.study_playback',
      androidNotificationChannelName: '自动学习播放',
      androidNotificationOngoing: true,
    ),
  ).catchError((Object error) {
    _handler = null;
    throw error;
  });
}

/// A screen owns its playback session and can stop it when dismissed.
class StudyBackgroundPlayer {
  int _generation = 0;
  StudyAudioHandler? _handler;
  Object? _owner;

  Future<bool> play(
    List<StudyQueueEntry> entries,
    int count, {
    StudyTrackChanged? onTrack,
  }) async {
    final generation = ++_generation;
    final owner = Object();
    _owner = owner;
    try {
      final handler = await _getHandler();
      if (generation != _generation) return false;
      _handler = handler;
      return await handler.run(owner, entries, count, onTrack);
    } catch (error) {
      debugPrint('Study audio service initialization failed: $error');
      return false;
    } finally {
      if (identical(_owner, owner)) _owner = null;
    }
  }

  Future<void> stop() async {
    ++_generation;
    final owner = _owner;
    _owner = null;
    if (owner != null) await _handler?.cancel(owner);
  }

  void dispose() => unawaited(stop());
}
