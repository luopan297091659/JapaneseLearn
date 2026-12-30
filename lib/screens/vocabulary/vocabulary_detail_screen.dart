import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:go_router/go_router.dart';
import '../../services/api_service.dart';
import '../../models/models.dart';
import '../../utils/japanese_text_utils.dart';
import '../../utils/tts_helper.dart';
import '../../utils/audio_manager.dart';
import '../../utils/automatic_study.dart';
import '../../services/study_background_service.dart';
import '../../widgets/furigana_text.dart';
import '../../widgets/retained_detail_content.dart';
import '../../widgets/automatic_study_button.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../config/app_config.dart';
import 'vocab_whiteboard_screen.dart';
import '../../widgets/report_dialog.dart';
import '../../utils/verb_conjugation.dart';

class VocabularyDetailScreen extends StatefulWidget {
  final String id;
  final List<String>? wordIds;
  final SrsStudySequence? sequence;
  final bool initialShowAnswer;
  const VocabularyDetailScreen({
    super.key,
    required this.id,
    this.wordIds,
    this.sequence,
    this.initialShowAnswer = true,
  });
  @override
  State<VocabularyDetailScreen> createState() => _VocabularyDetailScreenState();
}

class _VocabularyDetailScreenState extends State<VocabularyDetailScreen> {
  VocabularyModel? _vocab;
  bool _loading = true;
  String? _error;
  bool _addedToSrs = false;

  // 当前单词 ID（支持翻页后切换）
  late String _currentId;

  // 闪卡模式
  late bool _showAnswer;

  // SRS 卡片信息
  String? _srsCardId;
  int _srsRepetitions = 0;
  double _srsEaseFactor = 2.5;
  int _srsIntervalDays = 0;
  bool _srsSubmitting = false;

  // ── 音频播放器 ──────────────────────────────────────────────────────
  AudioPlayer? _wordPlayer;
  AudioPlayer? _examplePlayer;
  FlutterTts? _tts;
  bool _wordPlaying = false;
  bool _examplePlaying = false;
  bool _wordLoading = false;
  bool _exampleLoading = false;
  final _studyPlayer = StudyBackgroundPlayer();
  bool _automatic = false;
  int _studyRun = 0;
  int? _runningStudy;
  int _lastStudyOffset = 0;
  String? _studyTitle;
  int _loadVersion = 0;

  Future<void> _toggleAutomatic() async {
    if (_automatic) {
      ++_studyRun;
      _runningStudy = null;
      final stop = _studyPlayer.stop();
      setState(() => _automatic = false);
      await stop;
      if (!mounted || _automatic) return;
      final sequence = widget.sequence;
      if (sequence != null && _lastStudyOffset > 0) {
        sequence.openNextRoute(context, sequence.index + _lastStudyOffset,
            automatic: false);
        return;
      }
      _loadSrsCard();
    } else {
      setState(() {
        _automatic = true;
        _showAnswer = true;
        _wordPlaying = _examplePlaying = _wordLoading = _exampleLoading = false;
      });
      await AudioManager.instance.stopAll();
      if (!mounted || !_automatic) return;
      _runAutomatic();
    }
  }

  Future<void> _runAutomatic() async {
    final word = _vocab;
    if (!_automatic || _loading || word == null || _runningStudy != null) return;
    final run = ++_studyRun;
    _runningStudy = run;
    final count = await StudyPlaybackSettings.read();
    if (!mounted || !_automatic || run != _studyRun) return;
    final sequence = widget.sequence;
    _lastStudyOffset = 0;
    final ids = widget.wordIds;
    final entries = sequence != null
        ? sequence.cards.skip(sequence.index).map(StudyQueueEntry.card).toList()
        : ids != null && _currentIndex >= 0
            ? ids.skip(_currentIndex).map((id) => StudyQueueEntry.vocabulary(
                id, cached: id == _currentId ? word : null)).toList()
            : [StudyQueueEntry.vocabulary(_currentId, cached: word)];
    final completed = await _studyPlayer.play(entries, count, onTrack: (index, content) {
      if (!mounted || !_automatic || run != _studyRun) return;
      _lastStudyOffset = index;
      if (sequence != null) {
        setState(() => _studyTitle = content is VocabularyModel
            ? content.word
            : content is GrammarLessonModel ? content.title : null);
        return;
      }
      if (content is VocabularyModel) {
        setState(() {
          _currentId = content.id;
          _vocab = content;
          _showAnswer = true;
          _srsCardId = null;
          _addedToSrs = false;
        });
      }
    });
    if (_runningStudy == run) _runningStudy = null;
    if (!mounted || !_automatic || run != _studyRun) return;
    setState(() => _automatic = false);
    if (sequence != null && _lastStudyOffset > 0) {
      sequence.openNextRoute(context, sequence.index + _lastStudyOffset,
          automatic: false);
      return;
    }
    _loadSrsCard();
    if (!completed) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('自动学习播放已停止')),
      );
    }
  }
  late final DateTime _screenOpenTime;

  @override
  void initState() {
    super.initState();
    _currentId = widget.id;
    final initial = widget.sequence?.cards[widget.sequence!.index].content;
    if (initial is VocabularyModel) {
      _vocab = initial;
      _loading = false;
    }
    _automatic = widget.sequence?.automatic ?? false;
    _showAnswer = widget.initialShowAnswer;
    _screenOpenTime = DateTime.now();
    _load();
  }

  /// 获取或初始化 TTS 实例
  Future<FlutterTts> _getOrInitTts() async {
    if (_tts == null) {
      _tts = FlutterTts();
      await TtsHelper.configureForJapanese(_tts!);
    }
    return _tts!;
  }

  /// 使用 TTS 朗读文本
  Future<void> _speakTts(String text,
      {bool isExample = false, bool slow = false}) async {
    if (!mounted) return;
    final completer = Completer<void>();
    setState(() {
      if (isExample) {
        _exampleLoading = true;
      } else {
        _wordLoading = true;
      }
    });
    try {
      // 停止另一个播放器
      if (isExample) {
        await _wordPlayer?.stop();
        if (mounted) setState(() => _wordPlaying = false);
      } else {
        await _examplePlayer?.stop();
        if (mounted) setState(() => _examplePlaying = false);
      }
      final tts = await _getOrInitTts();
      await AudioManager.instance.requestTts(tts);
      await tts.stop();
      final rate = slow ? 0.25 : 0.45;
      await tts.setSpeechRate(rate);
      if (mounted) {
        setState(() {
          if (isExample) {
            _exampleLoading = false;
            _examplePlaying = true;
          } else {
            _wordLoading = false;
            _wordPlaying = true;
          }
        });
      }
      tts.setCompletionHandler(() {
        if (mounted) {
          setState(() {
            if (isExample) {
              _examplePlaying = false;
            } else {
              _wordPlaying = false;
            }
          });
        }
        if (!completer.isCompleted) {
          completer.complete();
        }
      });
      tts.setCancelHandler(() {
        if (!completer.isCompleted) {
          completer.complete();
        }
      });
      tts.setErrorHandler((_) {
        if (!completer.isCompleted) {
          completer.complete();
        }
      });
      if (_automatic || !mounted) return;
      await TtsHelper.speakJapanese(tts, text);
      await completer.future;
    } catch (e) {
      debugPrint('TTS播放出错: $e');
      if (mounted) {
        setState(() {
          if (isExample) {
            _exampleLoading = false;
            _examplePlaying = false;
          } else {
            _wordLoading = false;
            _wordPlaying = false;
          }
        });
      }
      if (!completer.isCompleted) {
        completer.complete();
      }
    }
  }

  /// 播放音频：有 audio_url 用音频文件，否则回退到 TTS
  Future<void> _playAudio({
    required bool isExample,
    bool slow = false,
    VocabularyExampleModel? example,
    bool autoPlayExampleAfterWord = false,
  }) async {
    if (_automatic || !mounted) return;
    final v = _vocab;
    if (v == null) return;
    final url =
        isExample ? (example?.audioUrl ?? v.exampleAudioUrl) : v.audioUrl;

    if (url == null || url.isEmpty) {
      String? text;
      if (isExample) {
        text = example?.sentence ?? v.exampleSentence;
      } else {
        text = ttsText(v.word, v.reading);
      }
      if (text != null && text.isNotEmpty) {
        await _speakTts(text, isExample: isExample, slow: slow);
        if (!_automatic && !isExample && autoPlayExampleAfterWord) {
          final exampleAudioUrl = example?.audioUrl ?? v.exampleAudioUrl;
          if (exampleAudioUrl != null && exampleAudioUrl.isNotEmpty) {
            await _playAudio(
              isExample: true,
              slow: slow,
              example: example,
            );
          }
        }
      }
      return;
    }

    if (isExample) {
      _examplePlayer ??= AudioPlayer();
    } else {
      _wordPlayer ??= AudioPlayer();
    }
    final player = isExample ? _examplePlayer! : _wordPlayer!;

    if (mounted) {
      setState(() {
        if (isExample) {
          _exampleLoading = true;
        } else {
          _wordLoading = true;
        }
      });
    }

    try {
      await AudioManager.instance.requestPlay(player);
      if (isExample) {
        await _wordPlayer?.stop();
        if (mounted) setState(() => _wordPlaying = false);
      } else {
        await _examplePlayer?.stop();
        if (mounted) setState(() => _examplePlaying = false);
      }

      await player.stop();

      if (url.startsWith('/uploads/') || url.startsWith('/audio/')) {
        final fullUrl = AppConfig.serverRoot + url;
        final localPath = await apiService.downloadToTempFile(fullUrl);
        await player.setFilePath(localPath);
      } else if (url.startsWith(AppConfig.baseUrl) ||
          url.startsWith(AppConfig.serverRoot)) {
        final localPath = await apiService.downloadToTempFile(url);
        await player.setFilePath(localPath);
      } else {
        await player.setUrl(url);
      }

      if (slow) {
        final prefs = await SharedPreferences.getInstance();
        final slowSpeed = prefs.getDouble('slow_speed') ?? 0.5;
        await player.setSpeed(slowSpeed);
      } else {
        await player.setSpeed(1.0);
      }

      await player.setVolume(1.0);
      if (mounted) {
        setState(() {
          if (isExample) {
            _exampleLoading = false;
            _examplePlaying = true;
          } else {
            _wordLoading = false;
            _wordPlaying = true;
          }
        });
      }

      if (_automatic || !mounted) return;
      await player.play();
      await _waitForPlaybackCompletion(player);

      if (!mounted) return;
      if (mounted) {
        setState(() {
          if (isExample) {
            _examplePlaying = false;
          } else {
            _wordPlaying = false;
          }
        });
      }

      if (!_automatic && !isExample && autoPlayExampleAfterWord) {
        final exampleAudioUrl = example?.audioUrl ?? v.exampleAudioUrl;
        if (exampleAudioUrl != null && exampleAudioUrl.isNotEmpty) {
          await _playAudio(
            isExample: true,
            slow: slow,
            example: example,
          );
        }
      }
    } catch (e) {
      debugPrint('音频播放出错: $e');
      if (mounted) {
        setState(() {
          if (isExample) {
            _exampleLoading = false;
            _examplePlaying = false;
          } else {
            _wordLoading = false;
            _wordPlaying = false;
          }
        });
      }
    }
  }

  Future<void> _waitForPlaybackCompletion(AudioPlayer player) async {
    try {
      await player.playerStateStream.firstWhere((state) {
        return state.processingState == ProcessingState.completed ||
            state.processingState == ProcessingState.idle;
      });
    } catch (_) {}
  }

  @override
  void dispose() {
    _automatic = false;
    ++_studyRun;
    _studyPlayer.dispose();
    final dur = DateTime.now().difference(_screenOpenTime).inSeconds;
    if (_vocab != null && dur > 2) {
      apiService.logActivity(
          activityType: 'vocabulary', refId: _currentId, durationSeconds: dur);
    }
    AudioManager.instance.stopAll();
    _wordPlayer?.stop();
    _wordPlayer?.dispose();
    _examplePlayer?.stop();
    _examplePlayer?.dispose();
    _tts?.stop();
    super.dispose();
  }

  Future<void> _load([String? target]) async {
    final version = ++_loadVersion;
    final id = target ?? _currentId;
    try {
      final vocab = await apiService.getVocabularyById(id);
      if (!mounted || version != _loadVersion || (target == null && _currentId != id)) return;
      if (mounted) {
        setState(() {
          _currentId = id;
          _vocab = vocab;
          _loading = false;
          if (target != null) {
            _showAnswer = true;
            _addedToSrs = false;
            _srsCardId = null;
            _srsRepetitions = 0;
            _srsEaseFactor = 2.5;
            _srsIntervalDays = 0;
          }
        });
      }
      // 加载后自动播放单词发音，并在结束后继续播放例句发音
      if (_automatic) {
        _runAutomatic();
      } else {
        _playAudio(isExample: false, autoPlayExampleAfterWord: true);
      }
      // 异步查询 SRS 卡片状态
      _loadSrsCard();
    } catch (e) {
      if (mounted && version == _loadVersion) {
        setState(() {
          _automatic = false;
          if (_vocab == null) _error = '加载失败：$e';
          _loading = false;
        });
        if (_vocab != null) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('切换失败，请重试')),
          );
        }
      }
    }
  }

  Future<void> _loadSrsCard() async {
    final id = _currentId;
    try {
      final card = await apiService.getSrsCardByRef(id);
      if (mounted && id == _currentId) {
        setState(() {
          _srsCardId = card?['id']?.toString();
          _addedToSrs = card != null;
          _srsRepetitions = (card?['repetitions'] as num?)?.toInt() ?? 0;
          _srsEaseFactor = (card?['ease_factor'] as num?)?.toDouble() ?? 2.5;
          _srsIntervalDays = (card?['interval_days'] as num?)?.toInt() ?? 0;
        });
      }
    } catch (_) {}
  }

  // 本地预算下次间隔（与后端 SM-2 保持一致）
  int _calcNext(int quality) {
    if (quality < 3) return 0;
    double ease =
        (_srsEaseFactor + 0.1 - (5 - quality) * (0.08 + (5 - quality) * 0.02))
            .clamp(1.3, 4.0);
    if (_srsRepetitions == 0) return 1;
    if (_srsRepetitions == 1) return 6;
    return (_srsIntervalDays * ease).round().clamp(1, 36500);
  }

  List<({String label, Color color, String interval, int quality})>
      get _srsIntervals => [
            (
              label: '重来',
              color: Colors.red.shade400,
              interval: '<10分',
              quality: 0
            ),
            (
              label: '困难',
              color: Colors.orange.shade400,
              interval: _fmtDays(_calcNext(3)),
              quality: 3
            ),
            (
              label: '良好',
              color: Colors.blue.shade400,
              interval: _fmtDays(_calcNext(4)),
              quality: 4
            ),
            (
              label: '简单',
              color: Colors.green.shade400,
              interval: _fmtDays(_calcNext(5)),
              quality: 5
            ),
          ];

  static String _fmtDays(int days) {
    if (days == 0) return '<10分';
    if (days == 1) return '1天';
    if (days < 30) return '$days天';
    final m = days / 30.0;
    if (m < 12) return '${m.toStringAsFixed(1)}月';
    return '${(days / 365.0).toStringAsFixed(1)}年';
  }

  Future<void> _submitSrsDifficulty(int quality) async {
    if (_srsCardId == null || _srsSubmitting) return;
    setState(() => _srsSubmitting = true);
    try {
      await apiService.submitSrsReview(_srsCardId!, quality);
      if (mounted) {
        final label = quality == 0
            ? '重来'
            : quality <= 3
                ? '困难'
                : quality == 4
                    ? '良好'
                    : '简单';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('已标记为「$label」，已更新复习计划'),
            behavior: SnackBarBehavior.floating,
            margin: const EdgeInsets.only(bottom: 80, left: 16, right: 16),
            duration: const Duration(seconds: 2),
          ),
        );
      }
    } catch (_) {
    } finally {
      if (mounted) setState(() => _srsSubmitting = false);
    }
  }

  Future<void> _addToSrs() async {
    try {
      await apiService.addSrsCard(_currentId);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('已加入间隔复习！'),
            backgroundColor: Colors.green,
            behavior: SnackBarBehavior.floating));
      }
      // 加入后立即获取 card_id，底部显示难度按钮
      _loadSrsCard();
    } catch (_) {}
  }

  // ── 上一个 / 下一个 ─────────────────────────────────────────────────
  int get _currentIndex => widget.sequence?.index ?? widget.wordIds?.indexOf(_currentId) ?? -1;
  bool get _hasPrev => widget.wordIds != null && _currentIndex > 0;
  bool get _hasNext =>
      widget.wordIds != null &&
      _currentIndex >= 0 &&
      _currentIndex < widget.wordIds!.length - 1;

  void _goToWord(String id) {
    if (_loading) return;
    ++_studyRun;
    _runningStudy = null;
    _studyPlayer.stop();
    final sequence = widget.sequence;
    if (sequence != null) {
      final target = sequence.index + (_hasNext && widget.wordIds![sequence.index + 1] == id ? 1 : -1);
      sequence.openNextRoute(context, target, automatic: _automatic);
      return;
    }
    // 停止所有音频播放
    AudioManager.instance.stopAll();
    _wordPlayer?.stop();
    _examplePlayer?.stop();
    _tts?.stop();
    setState(() {
      _loading = true;
      _error = null;
      _wordPlaying = false;
      _examplePlaying = false;
    });
    _load(id);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: _automatic && _studyTitle != null
            ? Text(_studyTitle!, overflow: TextOverflow.ellipsis)
            : null,
        automaticallyImplyLeading: false,
        leading: IconButton(
          tooltip: '返回',
          icon: const Icon(Icons.arrow_back_ios_rounded),
          onPressed: () =>
              context.canPop() ? context.pop() : context.go('/vocabulary'),
        ),
        actions: [
          AutomaticStudyButton(
            active: _automatic,
            onPressed: _vocab == null || _loading ? null : _toggleAutomatic,
          ),
          // ── 白板练习按钮 ────────────────────────────────────────────
          if (_vocab != null)
            IconButton(
              tooltip: '白板练习',
              icon: const Icon(Icons.draw_rounded),
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => VocabWhiteboardScreen(
                    word: _vocab!.word,
                    reading: _vocab!.reading,
                    meaningZh: _vocab!.meaningZh,
                  ),
                ),
              ),
            ),

          if (_vocab != null && !_addedToSrs)
            IconButton(
              icon: const Icon(Icons.add_card),
              tooltip: '加入SRS',
              onPressed: _addToSrs,
            ),
          if (_vocab != null)
            IconButton(
              tooltip: '问题反馈',
              icon: const Icon(Icons.info_outline_rounded, size: 22),
              onPressed: () => showDialog(
                context: context,
                builder: (_) => ReportDialog(
                  refType: 'vocabulary',
                  refId: _vocab!.id,
                  refTitle: _vocab!.word,
                ),
              ),
            ),
        ],
      ),
      body: _loading && _vocab == null
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(
                  child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                      Icon(Icons.error_outline, size: 48, color: cs.error),
                      const SizedBox(height: 12),
                      Text(_error!, style: TextStyle(color: cs.error)),
                      const SizedBox(height: 12),
                      FilledButton(
                          onPressed: () {
                            setState(() {
                              _loading = true;
                              _error = null;
                            });
                            _load();
                          },
                          child: const Text('重试')),
                    ]))
              : Column(
                  children: [
                    Expanded(child: RetainedDetailContent(
                      loading: _loading,
                      child: KeyedSubtree(key: ValueKey(_currentId), child: _buildContent(cs)),
                    )),

                    if (!_showAnswer)
                      _ShowAnswerBar(
                          onShow: () => setState(() => _showAnswer = true)),

                    // ── 上一个 / 下一个 导航栏 ────────────────────
                    if (widget.wordIds != null && widget.wordIds!.length > 1)
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 6),
                        decoration: BoxDecoration(
                          color:
                              cs.surfaceContainerHighest.withValues(alpha: 0.5),
                        ),
                        child: Row(
                          children: [
                            TextButton.icon(
                              onPressed: !_loading && _hasPrev
                                  ? () => _goToWord(
                                      widget.wordIds![_currentIndex - 1])
                                  : null,
                              icon: const Icon(Icons.arrow_back_ios_rounded,
                                  size: 16),
                              label: const Text('上一个'),
                            ),
                            const Spacer(),
                            Text(
                                '${_currentIndex + 1} / ${widget.wordIds!.length}',
                                style:
                                    TextStyle(color: cs.outline, fontSize: 13)),
                            const Spacer(),
                            TextButton.icon(
                              onPressed: !_loading && _hasNext
                                  ? () => _goToWord(
                                      widget.wordIds![_currentIndex + 1])
                                  : null,
                              icon: const Icon(Icons.arrow_forward_ios_rounded,
                                  size: 16),
                              label: const Text('下一个'),
                              iconAlignment: IconAlignment.end,
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
    );
  }

  Widget _buildContent(ColorScheme cs) {
    final v = _vocab!;
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          // ── Word card ─────────────────────────────────────────────────
          GestureDetector(
            onTap:
                !_showAnswer ? () => setState(() => _showAnswer = true) : null,
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 24),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [cs.primaryContainer, cs.secondaryContainer],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Column(
                children: [
                  GestureDetector(
                    onLongPress: () {
                      Clipboard.setData(ClipboardData(text: v.word));
                      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                          content: Text('已复制'),
                          behavior: SnackBarBehavior.floating,
                          duration: Duration(seconds: 1)));
                    },
                    child: FuriganaText(
                        text: v.word, fontSize: 52, color: cs.primary),
                  ),
                  if (v.reading.isNotEmpty &&
                      cleanReading(v.reading) != cleanWord(v.word))
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        cleanReading(v.reading),
                        style: TextStyle(
                            fontSize: 18,
                            color: cs.primary.withValues(alpha: 0.7)),
                      ),
                    ),
                  const SizedBox(height: 12),
                  // ── 级别 + 词性 + 喇叭按钮 ──
                  Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                    if (v.jlptLevel.trim().isNotEmpty) _chip(v.jlptLevel, cs.primary),
                    if (v.jlptLevel.trim().isNotEmpty &&
                        (v.partOfSpeechRaw != null || v.partOfSpeech.isNotEmpty))
                      const SizedBox(width: 8),
                    if (v.partOfSpeechRaw != null ||
                        v.partOfSpeech.isNotEmpty) ...[
                      _chip(
                          v.partOfSpeechRaw != null
                              ? _formatPosRaw(v.partOfSpeechRaw!)
                              : _posLabel(v.partOfSpeech),
                          cs.secondary),
                    ],
                    // 音频按钮：有 audio_url 或可用 TTS 时都显示
                    if (v.audioUrl != null ||
                        v.reading.isNotEmpty ||
                        v.word.isNotEmpty) ...[
                      const SizedBox(width: 12),
                      _audioButton(
                        isExample: false,
                        playing: _wordPlaying,
                        loading: _wordLoading,
                        cs: cs,
                      ),
                      const SizedBox(width: 4),
                      _slowAudioButton(isExample: false, cs: cs),
                    ],
                  ]),
                ],
              ),
            ), // end GestureDetector
          ),

          const SizedBox(height: 20),

          // 未显示答案时提示点击
          if (!_showAnswer) ...[
            const SizedBox(height: 40),
            Text('点击卡片或「显示意思」查看释义',
                style: TextStyle(color: cs.outline, fontSize: 14)),
            const SizedBox(height: 40),
          ],

          if (_showAnswer) ...[
            // ── Meanings ──────────────────────────────────────────────────
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(children: [
                      Icon(Icons.translate_rounded,
                          size: 18, color: cs.primary),
                      const SizedBox(width: 6),
                      const Text('释义',
                          style: TextStyle(
                              fontWeight: FontWeight.bold, fontSize: 16)),
                    ]),
                    const Divider(height: 16),
                    _meaningRow('中文', v.meaningZh, cs),
                    if (v.meaningEn != null)
                      _meaningRow('English', v.meaningEn!, cs),
                  ],
                ),
              ),
            ),

            const SizedBox(height: 12),

            // ── Example sentence ──────────────────────────────────────────
            if (v.exampleSentence != null)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(children: [
                        Icon(Icons.format_quote_rounded,
                            size: 18, color: cs.primary),
                        const SizedBox(width: 6),
                        const Text('例文',
                            style: TextStyle(
                                fontWeight: FontWeight.bold, fontSize: 16)),
                      ]),
                      const Divider(height: 16),
                      // 例句 + 喇叭按钮
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                if (v.exampleReading != null &&
                                    hasFurigana(v.exampleReading!))
                                  FuriganaText(
                                    text: v.exampleReading!,
                                    fontSize: 18,
                                    color: cs.onSurface,
                                    fontWeight: FontWeight.normal,
                                    textAlign: TextAlign.start,
                                  )
                                else
                                  Text(v.exampleSentence!,
                                      style: const TextStyle(
                                          fontSize: 18, height: 1.6)),
                                if (v.exampleMeaningZh != null) ...[
                                  const SizedBox(height: 4),
                                  Text(v.exampleMeaningZh!,
                                      style: const TextStyle(
                                          fontSize: 15, color: Colors.grey)),
                                ],
                              ],
                            ),
                          ),
                          if (v.exampleAudioUrl != null ||
                              v.exampleSentence != null) ...[
                            const SizedBox(width: 8),
                            Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                _audioButton(
                                  isExample: true,
                                  playing: _examplePlaying,
                                  loading: _exampleLoading,
                                  cs: cs,
                                  size: 34,
                                ),
                                const SizedBox(height: 2),
                                _slowAudioButton(
                                    isExample: true, cs: cs, size: 26),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
              ),

            // ── Verb Conjugation ──────────────────────────────────────
            if (v.partOfSpeech == 'verb') _buildConjugationCard(v, cs),

            const SizedBox(height: 16),
          ], // end if (_showAnswer)
        ],
      ),
    );
  }

  static String _posLabel(String pos) {
    const map = {
      'noun': '名词',
      'verb': '动词',
      'adjective': '形容词',
      'adverb': '副词',
      'particle': '助词',
      'conjunction': '接续词',
      'interjection': '感叹词',
      'other': '其他',
    };
    return map[pos] ?? pos;
  }

  /// 格式化原始词性：自動1→自動詞1, 他動3→他動詞3, 自他動2→自他動詞2
  static String _formatPosRaw(String raw) {
    return raw.replaceFirstMapped(
      RegExp(r'^(自他動|自動|他動|補動)(\d*)'),
      (m) => '${m[1]}詞${m[2] ?? ""}',
    );
  }

  Widget _buildConjugationCard(VocabularyModel v, ColorScheme cs) {
    final conjugations = conjugateVerb(v.word, v.reading);
    if (conjugations.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                Icon(Icons.swap_horiz_rounded, size: 18, color: cs.primary),
                const SizedBox(width: 6),
                const Text('动词变形',
                    style:
                        TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
              ]),
              const Divider(height: 16),
              ...conjugations.map((c) => Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 60,
                          child: Text(c.form,
                              style: TextStyle(
                                  fontSize: 13,
                                  color: cs.primary,
                                  fontWeight: FontWeight.w600)),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(c.value,
                              style: const TextStyle(fontSize: 16)),
                        ),
                      ],
                    ),
                  )),
            ],
          ),
        ),
      ),
    );
  }

  Widget _audioButton({
    required bool isExample,
    required bool playing,
    required bool loading,
    required ColorScheme cs,
    double size = 28,
  }) {
    return GestureDetector(
      onTap: loading ? null : () => _playAudio(isExample: isExample),
      child: Container(
        width: size + 8,
        height: size + 8,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color:
              playing ? cs.primary.withValues(alpha: 0.15) : Colors.transparent,
        ),
        child: loading
            ? Center(
                child: SizedBox(
                width: size * 0.6,
                height: size * 0.6,
                child: CircularProgressIndicator(
                    strokeWidth: 2, color: cs.primary),
              ))
            : Icon(
                playing
                    ? Icons.volume_up_rounded
                    : Icons.play_circle_outline_rounded,
                color: cs.primary,
                size: size,
              ),
      ),
    );
  }

  Widget _slowAudioButton(
      {required bool isExample, required ColorScheme cs, double size = 24}) {
    return GestureDetector(
      onTap: () => _playAudio(isExample: isExample, slow: true),
      child: Container(
        width: size + 8,
        height: size + 8,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: Colors.orange.withValues(alpha: 0.1),
        ),
        child: Center(
            child: Text('🐌',
                style: TextStyle(fontSize: size * 0.55, height: 1.0))),
      ),
    );
  }

  Widget _chip(String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Text(label,
          style: TextStyle(
              fontSize: 12, color: color, fontWeight: FontWeight.bold)),
    );
  }

  Widget _meaningRow(String lang, String text, ColorScheme cs) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(
          width: 60,
          child: Text(lang,
              style: TextStyle(
                  fontSize: 12,
                  color: cs.outline,
                  fontWeight: FontWeight.w600)),
        ),
        Expanded(child: Text(text, style: const TextStyle(fontSize: 16))),
      ]),
    );
  }
}

// ─── 显示答案栏 ──────────────────────────────────────────────────────────────────
class _ShowAnswerBar extends StatelessWidget {
  final VoidCallback onShow;
  const _ShowAnswerBar({required this.onShow});

  @override
  Widget build(BuildContext context) {
    return Container(
      color: Theme.of(context).colorScheme.surface,
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      child: SizedBox(
        width: double.infinity,
        height: 48,
        child: FilledButton(
          onPressed: onShow,
          child: const Text('显示意思', style: TextStyle(fontSize: 16)),
        ),
      ),
    );
  }
}

// ─── Anki 风格评分栏 ──────────────────────────────────────────────────────────
class _AnkiRatingBar extends StatelessWidget {
  final List<({String label, Color color, String interval, int quality})>
      intervals;
  final bool submitting;
  final Future<void> Function(int) onRate;

  const _AnkiRatingBar({
    required this.intervals,
    required this.submitting,
    required this.onRate,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: intervals
          .map((item) => Expanded(
                child: GestureDetector(
                  onTap: submitting ? null : () => onRate(item.quality),
                  child: Container(
                    color: item.color,
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(item.interval,
                            style: const TextStyle(
                                color: Colors.white70, fontSize: 12)),
                        const SizedBox(height: 2),
                        submitting
                            ? const SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(
                                    strokeWidth: 2, color: Colors.white))
                            : Text(item.label,
                                style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 15)),
                      ],
                    ),
                  ),
                ),
              ))
          .toList(),
    );
  }
}
