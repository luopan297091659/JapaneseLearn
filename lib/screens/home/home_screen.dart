import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:just_audio/just_audio.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../services/api_service.dart';
import '../../services/sync_service.dart';
import '../../services/membership_service.dart';
import '../../services/guest_service.dart';
import '../../services/word_widget_service.dart';
import '../../models/models.dart';
import '../../l10n/app_localizations.dart';
import '../../utils/japanese_text_utils.dart';
import '../../utils/version_utils.dart';
import '../../utils/tts_helper.dart';
import '../../widgets/furigana_text.dart';
import '../../config/app_config.dart';
import '../../providers/app_appearance_provider.dart';
import '../../widgets/mode_background.dart';
import '../../widgets/sakura_fall_overlay.dart';

// ── 首页功能 ID → 分级 tier ID 映射 ──
const _featureTierMap = <String, String>{
  'pronunciation': 'pronunciation',
  'translate': 'ai_features',
  'grammar-quiz': 'quiz_meaning_daily',
  'flashcard': 'flashcard_levels',
  'grammar': 'grammar_lessons',
  'srs': 'srs_daily',
  'dictionary': 'dictionary_daily',
  'news': 'news_limit',
  'quiz': 'quiz_meaning_daily',
  'game': 'game_levels',
  'localvocab': 'anki_quiz',
  'listening': 'listening_daily',
  'listening-exercise': 'listening_exercise_daily',
  'immersion': 'immersion_daily',
  'kana-writing-test': 'kana_writing_modes',
  'wrong-answers': 'wrong_answers',
  'study-plan': 'study_plan_daily',
};

// ── 全部可选功能（ID → 元数据） ──
const _allFeatures = <String,
    ({IconData icon, String label, String sub, String path, Color color})>{
  'gojuon': (
    icon: Icons.grid_view_rounded,
    label: '五十音',
    sub: '基础入门',
    path: '/gojuon',
    color: Color(0xFFE91E63)
  ),
  'vocabulary': (
    icon: Icons.menu_book_rounded,
    label: '单词学习',
    sub: '词汇积累',
    path: '/vocabulary',
    color: Color(0xFF4CAF50)
  ),
  'grammar': (
    icon: Icons.school_rounded,
    label: '语法学习',
    sub: '规则掌握',
    path: '/grammar',
    color: Color(0xFF2196F3)
  ),
  'listening': (
    icon: Icons.headphones_rounded,
    label: '听力练习',
    sub: '提升听力',
    path: '/listening',
    color: Color(0xFF9C27B0)
  ),
  'pronunciation': (
    icon: Icons.mic_rounded,
    label: '发音训练',
    sub: 'AI智能纠正',
    path: '/pronunciation',
    color: Color(0xFF00BCD4)
  ),
  'srs': (
    icon: Icons.layers_rounded,
    label: 'SRS复习',
    sub: '间隔记忆',
    path: '/srs-review',
    color: Color(0xFFFF9800)
  ),
  'study-plan': (
    icon: Icons.calendar_month_rounded,
    label: '学习计划',
    sub: '每日学习',
    path: '/study-plan',
    color: Color(0xFF5C6BC0)
  ),
  'dictionary': (
    icon: Icons.manage_search_rounded,
    label: '辞书检索',
    sub: '词典查询',
    path: '/dictionary',
    color: Color(0xFF607D8B)
  ),
  'translate': (
    icon: Icons.translate_rounded,
    label: '翻译解析',
    sub: 'AI句子分析',
    path: '/translate',
    color: Color(0xFF3949AB)
  ),
  'quiz': (
    icon: Icons.quiz_rounded,
    label: '单词测验',
    sub: '检验水平',
    path: '/quiz',
    color: Color(0xFFFF5722)
  ),
  'news': (
    icon: Icons.article_rounded,
    label: 'NHK新闻',
    sub: '阅读训练',
    path: '/news',
    color: Color(0xFF00897B)
  ),
  'game': (
    icon: Icons.sports_esports_rounded,
    label: '闯关游戏',
    sub: '趣味闯关',
    path: '/game',
    color: Color(0xFFE91E63)
  ),
  'wrong-answers': (
    icon: Icons.assignment_late_rounded,
    label: '错题集',
    sub: '错题复习',
    path: '/wrong-answers',
    color: Color(0xFFE53935)
  ),
  'localvocab': (
    icon: Icons.folder_copy_rounded,
    label: '我的词库',
    sub: '本地浏览',
    path: '/local-vocab',
    color: Color(0xFF00897B)
  ),
  'grammar-quiz': (
    icon: Icons.menu_book_rounded,
    label: '语法测验',
    sub: '语法检验',
    path: '/grammar-quiz',
    color: Color(0xFF1565C0)
  ),
  'flashcard': (
    icon: Icons.style_rounded,
    label: '单词卡片',
    sub: '翻转记忆',
    path: '/flashcard',
    color: Color(0xFFAD1457)
  ),
  'listening-exercise': (
    icon: Icons.hearing_rounded,
    label: '听力测验',
    sub: '听力检测',
    path: '/listening-exercise',
    color: Color(0xFF7B1FA2)
  ),
  'immersion': (
    icon: Icons.ondemand_video_rounded,
    label: '磨耳朵',
    sub: '沉浸式听力',
    path: '/immersion',
    color: Color(0xFF00695C)
  ),
  'kana-writing-test': (
    icon: Icons.draw_rounded,
    label: '假名书写',
    sub: '手写测试',
    path: '/kana-writing-test',
    color: Color(0xFFC62828)
  ),
};
const _defaultFeatureIds = [
  'vocabulary',
  'grammar',
  'localvocab',
  'srs',
  'listening',
  'dictionary'
];

const _purposeRecommendFeatures = <String, List<String>>{
  'exam': [
    'vocabulary',
    'grammar',
    'quiz',
    'listening-exercise',
    'wrong-answers',
    'study-plan'
  ],
  'anime': [
    'listening',
    'immersion',
    'translate',
    'dictionary',
    'pronunciation',
    'news'
  ],
  'work': ['study-plan', 'dictionary', 'translate', 'news', 'listening', 'srs'],
  'travel': [
    'gojuon',
    'listening',
    'pronunciation',
    'dictionary',
    'translate',
    'quiz'
  ],
  'daily': [
    'gojuon',
    'vocabulary',
    'listening',
    'dictionary',
    'translate',
    'srs'
  ],
};

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  UserModel? _user;
  Map<String, dynamic>? _srsStats;
  Map<String, dynamic>? _dailyGoals;
  List<VocabularyModel> _wordPool = [];
  int _wordIndex = 0;

  // 各区域独立加载状态，不再阻塞整页显示
  bool _srsLoading = true;
  bool _wordLoading = true;
  bool _goalsLoading = true;
  bool _wordRevealed = false;
  List<Map<String, dynamic>> _activePlans = [];

  // 是否正在刷新（下拉刷新时用）
  bool _refreshing = false;
  bool _userLoading = true;
  bool _trialDialogHandledThisSession = false;
  bool _firstGuideHandledThisSession = false;
  bool _checkingAppUpdate = false;
  final ScrollController _homeScrollController = ScrollController();
  final ValueNotifier<double> _headerActionOffset = ValueNotifier(32);

  // 常用功能自定义列表（最多6个）
  List<String> _favFeatureIds = List.from(_defaultFeatureIds);

  // 签到状态
  bool _checkedInToday = false;
  bool _checkingIn = false;

  // 未读通知数（右上角头像角标）
  int _unreadNotifCount = 0;

  // 可用功能（经服务端开关过滤后）
  Map<String,
          ({IconData icon, String label, String sub, String path, Color color})>
      _enabledFeatures = Map.fromEntries(
    _allFeatures.entries.where((e) => !Platform.isIOS || e.key != 'immersion'),
  );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _homeScrollController.addListener(_updateHeaderActionOffset);
    _loadCachedUser();
    _loadFavFeatures();
    _loadFeatureToggles();
    _loadAll(fromCache: true);
    WidgetsBinding.instance
        .addPostFrameCallback((_) => _handleWidgetDeepLink());
    if (Platform.isIOS) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        Future<void>.delayed(const Duration(seconds: 3), _checkIosAppUpdate);
      });
    }
    // 后台静默同步服务端内容版本
    Future.microtask(() => syncService.checkContentVersion());
  }

  Future<void> _checkIosAppUpdate() async {
    if (!mounted || _checkingAppUpdate) return;
    _checkingAppUpdate = true;
    try {
      final info = await PackageInfo.fromPlatform();
      final latest = await apiService.getLatestPublishedAppRelease(
        platform: 'ios',
      );
      final latestVersion = latest['version'] as String? ?? '';
      if (latestVersion.isEmpty ||
          compareVersions(info.version, latestVersion) >= 0 ||
          !mounted) {
        return;
      }

      final prefs = await SharedPreferences.getInstance();
      final today = DateTime.now().toIso8601String().substring(0, 10);
      if (prefs.getString('ios_update_prompted_version') == latestVersion &&
          prefs.getString('ios_update_prompted_date') == today) {
        return;
      }
      await prefs.setString('ios_update_prompted_version', latestVersion);
      await prefs.setString('ios_update_prompted_date', today);
      if (!mounted) return;

      final changelog = latest['changelog'] as String? ?? '';
      final rawDownloadUrl = latest['download_url'] as String? ?? '';
      final rawFileUrl = latest['file_url'] as String? ?? '';
      final storeUrl = rawFileUrl.startsWith('http')
          ? rawFileUrl
          : rawDownloadUrl.startsWith('http')
              ? rawDownloadUrl
              : '${AppConfig.serverRoot}$rawDownloadUrl';
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('发现新版本'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('当前版本：${info.version}'),
              const SizedBox(height: 6),
              Text('最新版本：$latestVersion'),
              if (changelog.trim().isNotEmpty) ...[
                const SizedBox(height: 14),
                const Text('更新内容',
                    style: TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(height: 6),
                Text(changelog,
                    style: const TextStyle(fontSize: 13, height: 1.5)),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('稍后提醒'),
            ),
            FilledButton(
              onPressed: () async {
                final uri = Uri.tryParse(storeUrl);
                final launched = uri != null &&
                    (uri.scheme == 'https' || uri.scheme == 'http') &&
                    uri.host.isNotEmpty &&
                    await launchUrl(uri, mode: LaunchMode.externalApplication);
                if (!launched && dialogContext.mounted) {
                  ScaffoldMessenger.of(dialogContext).showSnackBar(
                    const SnackBar(content: Text('请在 App Store 中搜索「言旅」进行更新')),
                  );
                }
                if (dialogContext.mounted) Navigator.pop(dialogContext);
              },
              child: const Text('前往 App Store'),
            ),
          ],
        ),
      );
    } catch (_) {
      // 更新检查失败时不打断首页使用；用户仍可在个人页手动检查。
    } finally {
      _checkingAppUpdate = false;
    }
  }

  /// 从本地缓存立即恢复用户数据，避免 UI 闪烁
  Future<void> _loadCachedUser() async {
    final prefs = await SharedPreferences.getInstance();
    final cached = apiService.getCachedUser(prefs);
    if (cached != null && mounted) {
      final today = DateTime.now().toIso8601String().split('T').first;
      setState(() {
        _user = cached;
        _userLoading = false;
        _checkedInToday = cached.lastStudyDate == today;
      });
      membershipService.updateCache(
          isMember: cached.isMember, avatarUrl: cached.avatarUrl);
    }
  }

  /// [fromCache] true = 先用缓存立即渲染，后台同步刷新；false = 强制刷新
  @override
  void dispose() {
    _homeScrollController
      ..removeListener(_updateHeaderActionOffset)
      ..dispose();
    _headerActionOffset.dispose();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _updateHeaderActionOffset() {
    final collapsedBy = _homeScrollController.offset.clamp(0.0, 64.0);
    _headerActionOffset.value = 32 - collapsedBy / 2;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      // 从后台回来时清除缓存、同步最新数据
      apiService.invalidateCache();
      _loadAll(fromCache: false);
      _refreshUnreadNotif();
      _handleWidgetDeepLink();
    }
  }

  Future<void> _handleWidgetDeepLink() async {
    final link = await WordWidgetService.instance.consumePendingDeepLink();
    if (!mounted || link == null || link.isEmpty) return;
    final uri = Uri.tryParse(link);
    if (uri == null || uri.scheme != 'kotabi') return;
    switch (uri.host) {
      case 'dictionary':
        context.push('/dictionary');
        break;
      case 'checkin':
        await _checkInFromWidgetLink();
        break;
      case 'word-widget':
        if (_wordPool.isNotEmpty) {
          context.push('/vocabulary/${_wordPool[_wordIndex].id}');
        }
        break;
    }
  }

  Future<void> _checkInFromWidgetLink() async {
    if (_checkingIn || _checkedInToday || guestService.isGuest) return;
    setState(() => _checkingIn = true);
    try {
      final res = await apiService.checkin();
      final newStreak = res['streak_days'] as int? ?? (_user?.streakDays ?? 0);
      if (!mounted) return;
      setState(() {
        _checkedInToday = true;
        _checkingIn = false;
      });
      await WordWidgetService.instance.markCheckedIn(
        streakDays: newStreak,
        currentWord: _wordPool.isEmpty ? null : _wordPool[_wordIndex],
        level: _user?.level ?? 'N5',
      );
      _loadDailyGoals();
      _loadUser();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('签到成功！连续 $newStreak 天 +5XP'),
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 2),
        ),
      );
    } catch (_) {
      if (!mounted) return;
      setState(() => _checkingIn = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('签到失败，请检查网络'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _refreshUnreadNotif() async {
    if (guestService.isGuest) return;
    try {
      final c = await apiService.getNotificationUnreadCount();
      if (mounted && c != _unreadNotifCount)
        setState(() => _unreadNotifCount = c);
    } catch (_) {}
  }

  /// [fromCache] true = 先用缓存立即渲染，后台同步刷新；false = 强制刷新
  Future<void> _loadAll({bool fromCache = false}) async {
    if (!fromCache) {
      setState(() => _refreshing = true);
    }
    if (guestService.isGuest) {
      // 游客模式：跳过需要认证的 API 调用
      setState(() {
        _userLoading = false;
        _srsLoading = false;
        _goalsLoading = false;
        _refreshing = false;
      });
      await _loadWordOfDay();
      return;
    }
    // 先加载用户信息，获取 JLPT 等级后再加载今日一词
    // SRS 和每日目标不依赖用户等级，可与用户加载并行
    await Future.wait([
      _loadUser(),
      _loadSrs(),
      _loadDailyGoals(),
      _loadActivePlans(),
      _refreshUnreadNotif(),
    ]);
    await _loadWordOfDay();
    if (mounted) setState(() => _refreshing = false);
  }

  Future<void> _loadUser() async {
    setState(() => _userLoading = true);
    try {
      final user = await apiService.getMe(force: true);
      if (mounted) {
        final today = DateTime.now().toIso8601String().split('T').first;
        final lastStudy = user.lastStudyDate;
        setState(() {
          _user = user;
          _userLoading = false;
          _checkedInToday = lastStudy == today;
        });
        membershipService.updateCache(
            isMember: user.isMember, avatarUrl: user.avatarUrl);
        // Check if trial just expired
        if (user.trialActivated &&
            !user.isMember &&
            user.membershipPlan == 'trial') {
          _maybeShowTrialExpiredDialog(user);
        }
        _maybeShowFirstLoginGuide(user);
      }
    } catch (_) {
      if (mounted) setState(() => _userLoading = false);
    }
  }

  Future<void> _maybeShowTrialExpiredDialog(UserModel user) async {
    if (_trialDialogHandledThisSession || !mounted) return;
    final prefs = await SharedPreferences.getInstance();
    final expirePart = (user.membershipExpire ?? '').split('T').first;
    final seenKey = 'trial_expired_dialog_seen_${user.id}_$expirePart';
    final seen = prefs.getBool(seenKey) ?? false;
    if (seen || !mounted) return;

    _trialDialogHandledThisSession = true;
    await prefs.setBool(seenKey, true);
    if (!mounted) return;
    _showTrialExpiredDialog();
  }

  void _showTrialExpiredDialog() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Row(children: [
          Text('\u23f0', style: TextStyle(fontSize: 24)),
          SizedBox(width: 8),
          Expanded(child: Text('\u4f53\u9a8c\u5df2\u7ed3\u675f')),
        ]),
        content: const Text(
            '\u60a8\u7684\u4f1a\u5458\u4f53\u9a8c\u5df2\u5230\u671f\uff0c\u5df2\u6062\u590d\u4e3a\u514d\u8d39\u7528\u6237\u3002\n\u5347\u7ea7\u4f1a\u5458\u53ef\u7ee7\u7eed\u4eab\u53d7\u5168\u90e8\u529f\u80fd\uff01'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('\u77e5\u9053\u4e86')),
          FilledButton(
            onPressed: () {
              Navigator.pop(ctx);
              context.push('/membership', extra: false);
            },
            child: const Text('\u67e5\u770b\u4f1a\u5458'),
          ),
        ],
      ),
    );
  }

  Future<void> _loadSrs() async {
    setState(() => _srsLoading = true);
    try {
      final stats = await apiService.getSrsStats();
      if (mounted)
        setState(() {
          _srsStats = stats;
          _srsLoading = false;
        });
    } catch (_) {
      if (mounted) setState(() => _srsLoading = false);
    }
  }

  Future<void> _loadDailyGoals() async {
    setState(() => _goalsLoading = true);
    try {
      final data = await apiService.getDailyGoals();
      if (mounted)
        setState(() {
          _dailyGoals = data;
          _goalsLoading = false;
        });
    } catch (_) {
      if (mounted) setState(() => _goalsLoading = false);
    }
  }

  Future<void> _loadActivePlans() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('study_plans_v1') ?? '[]';
      final plans = (jsonDecode(raw) as List).cast<Map<String, dynamic>>();
      final active =
          plans.where((p) => (p['status'] ?? '') == 'in_progress').toList();
      if (mounted) setState(() => _activePlans = active);
    } catch (_) {}
  }

  Future<void> _loadWordOfDay() async {
    setState(() => _wordLoading = true);
    try {
      // 使用用户的 JLPT 等级过滤单词
      final level = _user?.level ?? 'N5';
      final res =
          await apiService.getVocabulary(level: level, limit: 20, page: 1);
      final words = res['data'] as List<VocabularyModel>;
      if (words.isNotEmpty) {
        final prefs = await SharedPreferences.getInstance();
        final todayStr = DateTime.now().toIso8601String().substring(0, 10);
        final savedDate = prefs.getString('wod_date');
        final savedIdx = prefs.getInt('wod_index');
        final savedLevel = prefs.getString('wod_level');

        int startIdx;
        if (savedDate == todayStr && savedIdx != null && savedLevel == level) {
          // 同一天且同等级，复用已保存的索引（包括用户换过词后的索引）
          startIdx = savedIdx % words.length;
        } else {
          // 新的一天或等级变化，按日期种子生成初始索引
          final seed = DateTime.now().year * 10000 +
              DateTime.now().month * 100 +
              DateTime.now().day;
          startIdx = Random(seed).nextInt(words.length);
          await prefs.setString('wod_date', todayStr);
          await prefs.setInt('wod_index', startIdx);
          await prefs.setString('wod_level', level);
        }
        if (mounted) {
          setState(() {
            _wordPool = words;
            _wordIndex = startIdx;
            _wordRevealed = false;
            _wordLoading = false;
          });
          _syncWordWidget();
        }
      } else {
        if (mounted) setState(() => _wordLoading = false);
      }
    } catch (_) {
      if (mounted) setState(() => _wordLoading = false);
    }
  }

  void _nextWord() async {
    if (_wordPool.isEmpty) return;
    final newIdx = (_wordIndex + 1) % _wordPool.length;
    // 持久化索引，杀掉进程重新进仍显示换过的词
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('wod_index', newIdx);
    if (mounted) {
      setState(() {
        _wordIndex = newIdx;
        _wordRevealed = false;
      });
      _syncWordWidget();
    }
  }

  Future<void> _syncWordWidget() async {
    final word = _wordPool.isEmpty ? null : _wordPool[_wordIndex];
    await WordWidgetService.instance.sync(
      word: word,
      checkedInToday: _checkedInToday,
      streakDays: _dailyGoals?['streak_days'] ?? _user?.streakDays ?? 0,
      level: _user?.level ?? 'N5',
    );
  }

  // ── 常用功能持久化 ──
  Future<void> _loadFavFeatures() async {
    final p = await SharedPreferences.getInstance();
    final saved = p.getStringList('home_fav_features');
    if (saved != null && saved.isNotEmpty) {
      setState(() => _favFeatureIds =
          saved.where((id) => _allFeatures.containsKey(id)).toList());
    }
  }

  Future<void> _saveFavFeatures() async {
    final p = await SharedPreferences.getInstance();
    await p.setStringList('home_fav_features', _favFeatureIds);
  }

  Future<void> _loadFeatureToggles() async {
    final toggles = await syncService.fetchFeatureToggles();
    if (!mounted) return;
    setState(() {
      _enabledFeatures = Map.fromEntries(
        _allFeatures.entries.where((e) => toggles[e.key] ?? true),
      );
      // iOS 隐藏磨耳朵（内嵌第三方视频有审核风险）
      if (Platform.isIOS) {
        _enabledFeatures.remove('immersion');
      }
      // 移除被关闭的收藏功能
      _favFeatureIds = _favFeatureIds
          .where((id) => _enabledFeatures.containsKey(id))
          .toList();
    });
  }

  Future<void> _maybeShowFirstLoginGuide(UserModel user) async {
    if (_firstGuideHandledThisSession || !mounted) return;
    _firstGuideHandledThisSession = true;

    final prefs = await SharedPreferences.getInstance();
    final key = 'home_first_login_guide_done_${user.id}';
    final done = prefs.getBool(key) ?? false;
    if (done || !mounted) return;

    // 立即标记完成，避免重复弹出（无论用户是否确认）
    await prefs.setBool(key, true);

    await Future.delayed(const Duration(milliseconds: 250));
    if (!mounted) return;

    String selected = 'daily';
    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 30),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('欢迎使用言旅',
                    style:
                        TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
                const SizedBox(height: 6),
                Text(
                  '选择你的学日语目的，我会推荐更适合你的功能，并自动加入常用功能。',
                  style: TextStyle(fontSize: 13, color: Colors.grey.shade700),
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    ('exam', '考试冲刺 JLPT'),
                    ('anime', '动漫追番'),
                    ('work', '工作/商务'),
                    ('travel', '旅行实用'),
                    ('daily', '日常兴趣学习'),
                  ].map((item) {
                    final on = selected == item.$1;
                    return ChoiceChip(
                      label: Text(item.$2),
                      selected: on,
                      onSelected: (_) =>
                          setSheetState(() => selected = item.$1),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 18),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: () => Navigator.pop(ctx, true),
                    icon: const Icon(Icons.auto_awesome_rounded),
                    label: const Text('生成我的首页推荐'),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );

    if (confirmed == true && mounted) {
      final picks = (_purposeRecommendFeatures[selected] ?? _defaultFeatureIds)
          .where((id) => _enabledFeatures.containsKey(id))
          .take(6)
          .toList();

      setState(() {
        _favFeatureIds =
            picks.isNotEmpty ? picks : List<String>.from(_defaultFeatureIds);
      });
      await _saveFavFeatures();
      await prefs.setString('home_learning_purpose_${user.id}', selected);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('已根据你的学习目的推荐常用功能')),
        );
      }
    }
  }

  void _editFavFeatures() {
    // 临时副本
    final selected = List<String>.from(_favFeatureIds);
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Row(children: [
                const Text('编辑常用功能',
                    style:
                        TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                const Spacer(),
                Text('${selected.length}/6',
                    style: TextStyle(
                        fontSize: 13,
                        color: selected.length > 6 ? Colors.red : Colors.grey)),
              ]),
              const SizedBox(height: 4),
              const Text('点击添加或移除，最多保留 6 个',
                  style: TextStyle(fontSize: 12, color: Colors.grey)),
              const SizedBox(height: 12),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: _enabledFeatures.entries.map((e) {
                  final on = selected.contains(e.key);
                  return FilterChip(
                    avatar: Icon(e.value.icon,
                        size: 18, color: on ? Colors.white : e.value.color),
                    label: Text(e.value.label),
                    selected: on,
                    selectedColor: e.value.color,
                    labelStyle: TextStyle(
                        color: on ? Colors.white : null,
                        fontWeight: FontWeight.w600,
                        fontSize: 12),
                    onSelected: (v) {
                      setSheetState(() {
                        if (v) {
                          if (selected.length < 6) selected.add(e.key);
                        } else {
                          selected.remove(e.key);
                        }
                      });
                    },
                  );
                }).toList(),
              ),
              const SizedBox(height: 16),
              Row(children: [
                Expanded(
                    child: OutlinedButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('取消'),
                )),
                const SizedBox(width: 12),
                Expanded(
                    child: FilledButton(
                  onPressed: () {
                    setState(() => _favFeatureIds = selected);
                    _saveFavFeatures();
                    Navigator.pop(ctx);
                  },
                  child: const Text('保存'),
                )),
              ]),
            ]),
          );
        },
      ),
    );
  }

  String _greeting() {
    final h = DateTime.now().hour;
    if (h < 6) return 'こんばんは 🌙';
    if (h < 12) return 'おはようございます ☀️';
    if (h < 18) return 'こんにちは 🌤️';
    return 'こんばんは 🌙';
  }

  void _showCheckinCalendar() {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final streakDays = _user?.streakDays ?? 0;
    final lastStudy = _user?.lastStudyDate;

    // Build set of checked-in dates based on streak
    final checkedDates = <DateTime>{};
    if (_checkedInToday ||
        lastStudy == today.toIso8601String().split('T').first) {
      for (int i = 0; i < streakDays; i++) {
        checkedDates.add(today.subtract(Duration(days: i)));
      }
    } else if (lastStudy != null) {
      final last = DateTime.tryParse(lastStudy);
      if (last != null) {
        for (int i = 0; i < streakDays; i++) {
          checkedDates.add(DateTime(last.year, last.month, last.day)
              .subtract(Duration(days: i)));
        }
      }
    }

    showDialog(
      context: context,
      builder: (ctx) {
        var displayMonth = DateTime(now.year, now.month);
        bool localCheckedIn = _checkedInToday;
        int localStreak = streakDays;
        final localCheckedDates = Set<DateTime>.from(checkedDates);

        return StatefulBuilder(
          builder: (ctx, setDialog) {
            final firstDay = DateTime(displayMonth.year, displayMonth.month, 1);
            final daysInMonth =
                DateTime(displayMonth.year, displayMonth.month + 1, 0).day;
            final weekdayOffset = (firstDay.weekday % 7);
            final isCurrentMonth = displayMonth.year == now.year &&
                displayMonth.month == now.month;
            final monthLabel = '${displayMonth.year}年${displayMonth.month}月';
            final cs = Theme.of(context).colorScheme;

            return AlertDialog(
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20)),
              titlePadding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
              contentPadding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              title: Column(
                children: [
                  Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                    const Icon(Icons.local_fire_department_rounded,
                        color: Colors.orange, size: 22),
                    const SizedBox(width: 6),
                    Text(
                      '连续签到 $localStreak 天',
                      style: const TextStyle(
                          fontSize: 18, fontWeight: FontWeight.w800),
                    ),
                  ]),
                  const SizedBox(height: 12),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      IconButton(
                        icon: const Icon(Icons.chevron_left_rounded),
                        onPressed: () => setDialog(() {
                          displayMonth = DateTime(
                              displayMonth.year, displayMonth.month - 1);
                        }),
                      ),
                      Text(monthLabel,
                          style: const TextStyle(
                              fontSize: 15, fontWeight: FontWeight.w700)),
                      IconButton(
                        icon: const Icon(Icons.chevron_right_rounded),
                        onPressed: isCurrentMonth
                            ? null
                            : () => setDialog(() {
                                  displayMonth = DateTime(displayMonth.year,
                                      displayMonth.month + 1);
                                }),
                      ),
                    ],
                  ),
                ],
              ),
              content: SizedBox(
                width: 300,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: ['一', '二', '三', '四', '五', '六', '日']
                          .map((d) => Expanded(
                                child: Center(
                                  child: Text(d,
                                      style: TextStyle(
                                          fontSize: 12,
                                          color: cs.outline,
                                          fontWeight: FontWeight.w600)),
                                ),
                              ))
                          .toList(),
                    ),
                    const SizedBox(height: 4),
                    GridView.builder(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 7,
                        mainAxisSpacing: 2,
                        crossAxisSpacing: 2,
                      ),
                      itemCount: weekdayOffset + daysInMonth,
                      itemBuilder: (_, index) {
                        if (index < weekdayOffset)
                          return const SizedBox.shrink();
                        final day = index - weekdayOffset + 1;
                        final date = DateTime(
                            displayMonth.year, displayMonth.month, day);
                        final isToday = date == today;
                        final isChecked = localCheckedDates.contains(date);
                        final isFuture = date.isAfter(today);
                        final canCheckin = isToday && !localCheckedIn;

                        return GestureDetector(
                          onTap: canCheckin
                              ? () async {
                                  if (_checkingIn) return;
                                  setState(() => _checkingIn = true);
                                  try {
                                    final res = await apiService.checkin();
                                    final newStreak =
                                        res['streak_days'] as int? ?? 0;
                                    if (mounted) {
                                      setState(() {
                                        _checkedInToday = true;
                                        _checkingIn = false;
                                      });
                                      setDialog(() {
                                        localCheckedIn = true;
                                        localStreak = newStreak;
                                        localCheckedDates.add(today);
                                      });
                                      ScaffoldMessenger.of(context)
                                          .showSnackBar(
                                        SnackBar(
                                          content: Text(
                                              '签到成功！连续 $newStreak 天 🔥 +5XP'),
                                          behavior: SnackBarBehavior.floating,
                                          duration: const Duration(seconds: 2),
                                        ),
                                      );
                                      _loadDailyGoals();
                                      _loadUser();
                                      _syncWordWidget();
                                    }
                                  } catch (_) {
                                    if (mounted) {
                                      setState(() => _checkingIn = false);
                                      ScaffoldMessenger.of(context)
                                          .showSnackBar(
                                        const SnackBar(
                                            content: Text('签到失败，请检查网络'),
                                            behavior:
                                                SnackBarBehavior.floating),
                                      );
                                    }
                                  }
                                }
                              : null,
                          child: Container(
                            decoration: BoxDecoration(
                              color: isChecked
                                  ? cs.primary.withValues(alpha: 0.15)
                                  : canCheckin
                                      ? cs.primary.withValues(alpha: 0.08)
                                      : null,
                              shape: BoxShape.circle,
                              border: canCheckin
                                  ? Border.all(color: cs.primary, width: 1.5)
                                  : null,
                            ),
                            child: Center(
                              child: isChecked
                                  ? Icon(Icons.check_circle_rounded,
                                      size: 20, color: cs.primary)
                                  : canCheckin
                                      ? Text(
                                          '签',
                                          style: TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w800,
                                            color: cs.primary,
                                          ),
                                        )
                                      : Text(
                                          '$day',
                                          style: TextStyle(
                                            fontSize: 13,
                                            fontWeight: isToday
                                                ? FontWeight.w800
                                                : FontWeight.w500,
                                            color: isFuture
                                                ? cs.outline
                                                    .withValues(alpha: 0.3)
                                                : cs.onSurface,
                                          ),
                                        ),
                            ),
                          ),
                        );
                      },
                    ),
                    if (!localCheckedIn)
                      Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Text('点击今日日期即可签到',
                            style: TextStyle(fontSize: 12, color: cs.outline)),
                      ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final visualTheme = Theme.of(context).extension<AppVisualTheme>();
    final animeVisual = visualTheme?.animeBackground ?? false;
    final sakuraVisual = visualTheme?.sakuraBackground ?? false;

    // 从 dailyGoals 提取数据
    final totalXp = _dailyGoals?['total_xp'] ?? 0;
    final streakDays = _dailyGoals?['streak_days'] ?? _user?.streakDays ?? 0;
    final todayXp = _dailyGoals?['today']?['xp_earned'] ?? 0;
    final goals = _dailyGoals?['goals'] as Map<String, dynamic>?;
    Map<String, dynamic>? adjustedGoals;
    if (goals != null) {
      adjustedGoals = Map<String, dynamic>.from(goals);
      final lessonGoal = Map<String, dynamic>.from(
          (goals['lessons'] as Map<String, dynamic>?) ?? const {});
      final current = (lessonGoal['current'] as int?) ?? 0;
      final target = (lessonGoal['target'] as int?) ?? 0;
      final activePlanCount = _activePlans.length;
      lessonGoal['current'] = current + activePlanCount;
      lessonGoal['target'] = target + activePlanCount;
      adjustedGoals['lessons'] = lessonGoal;
    }

    Widget body = RefreshIndicator(
      onRefresh: () => _loadAll(fromCache: false),
      child: CustomScrollView(
        controller: _homeScrollController,
        slivers: [
          // ── App Bar ────────────────────────────────────────────
          _buildSliverHeader(cs, totalXp, streakDays, todayXp),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
            sliver: SliverList(
              delegate: SliverChildListDelegate([
                const SizedBox(height: 16),
                // ── 游客登录提示横幅 ──────────────────────────────
                if (guestService.isGuest) ...[
                  _GuestBanner(onLogin: () {
                    guestService.disableGuestMode();
                    context.go('/login');
                  }),
                  const SizedBox(height: 12),
                ],
                // ── 今日目标（游客隐藏）───────────────────────────
                if (!guestService.isGuest &&
                    !_goalsLoading &&
                    adjustedGoals != null) ...[
                  _SectionTitle(title: '今日目标', icon: Icons.flag_rounded),
                  const SizedBox(height: 10),
                  _DailyGoalsCard(goals: adjustedGoals),
                  const SizedBox(height: 20),
                ],
                // ── SRS 提醒（加载完才判断）──────────────────────
                if (!guestService.isGuest &&
                    !_srsLoading &&
                    (_srsStats?['due_today'] ?? 0) > 0) ...[
                  _SrsReviewBanner(dueCount: _srsStats!['due_today']),
                  const SizedBox(height: 20),
                ],
                // ── 进行中的学习计划 ──────────────────────────
                if (!guestService.isGuest && _activePlans.isNotEmpty) ...[
                  _StudyPlanBanner(plans: _activePlans),
                  const SizedBox(height: 20),
                ],
                // ── 会员体验提示 ──────────────────────────────
                if (!guestService.isGuest &&
                    _user != null &&
                    !_user!.isMember &&
                    !_user!.trialActivated)
                  _TrialPromptBanner(
                      onTap: () => context.push('/membership', extra: false)),
                // ── 辞书検索 ──────────────────────────────────────
                _SectionTitle(title: '辞书検索', icon: Icons.manage_search_rounded),
                const SizedBox(height: 10),
                _SearchBar(),
                const SizedBox(height: 20),
                // ── 常用功能（可自定义，最多6个）────────────────
                Row(children: [
                  const Expanded(
                      child: _SectionTitle(
                          title: '常用功能', icon: Icons.apps_rounded)),
                  GestureDetector(
                    onTap: _editFavFeatures,
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Icon(Icons.edit_rounded,
                          size: 14,
                          color: Theme.of(context).colorScheme.primary),
                      const SizedBox(width: 2),
                      Text('编辑',
                          style: TextStyle(
                              fontSize: 12,
                              color: Theme.of(context).colorScheme.primary,
                              fontWeight: FontWeight.w600)),
                    ]),
                  ),
                ]),
                const SizedBox(height: 2),
                _CategoryGrid(
                    isMember: _user?.isMember ?? false,
                    items: _favFeatureIds
                        .where((id) => _enabledFeatures.containsKey(id))
                        .map((id) {
                      final f = _enabledFeatures[id]!;
                      return (
                        icon: f.icon,
                        label: f.label,
                        sub: f.sub,
                        path: f.path,
                        color: f.color,
                        tierId: _featureTierMap[id]
                      );
                    }).toList()),
                const SizedBox(height: 8),
              ]),
            ),
          ),
        ],
      ),
    );

    if (sakuraVisual) {
      body = SakuraModeBackground(child: body);
    } else if (animeVisual) {
      body = AnimeModeBackground(child: body);
    }

    return Scaffold(
      backgroundColor: cs.surfaceContainerLowest,
      body: body,
    );
  }

  // ── Sliver App Bar ─────────────────────────────────────────────────────────
  Widget _buildSliverHeader(
      ColorScheme cs, int totalXp, int streakDays, int todayXp) {
    final isGuestMode = guestService.isGuest;
    final isMember = _user?.isMember ?? false;
    final isTrial = _user?.isTrial ?? false;
    final daysLeft = _user?.membershipDaysLeft;
    final memberLabel = isGuestMode
        ? '游客'
        : isTrial && daysLeft != null
            ? '体验$daysLeft天'
            : isMember
                ? '会员'
                : '免费';
    final rawAvatar = _user?.avatarUrl;
    final avatarUrl = rawAvatar == null || rawAvatar.isEmpty
        ? null
        : (rawAvatar.startsWith('http://') || rawAvatar.startsWith('https://')
            ? rawAvatar
            : '${AppConfig.serverRoot}$rawAvatar');
    final sakuraVisual =
        Theme.of(context).extension<AppVisualTheme>()?.sakuraBackground ??
            false;
    final headerGradientColors = sakuraVisual
        ? const [Color(0xFFD85F87), Color(0xFFF4B8C8)]
        : [cs.primary, cs.secondary];
    return SliverAppBar(
      expandedHeight: 120,
      floating: false,
      pinned: true,
      backgroundColor: cs.primary,
      actions: [
        GestureDetector(
          onTap: () async {
            if (isGuestMode) {
              GuestService.guardRoute(context, '/profile');
            } else {
              await context.push('/profile');
              _refreshUnreadNotif();
            }
          },
          child: ValueListenableBuilder<double>(
            valueListenable: _headerActionOffset,
            builder: (context, verticalOffset, child) => Container(
              margin: const EdgeInsets.only(right: 12),
              transform: Matrix4.translationValues(0, verticalOffset, 0),
              child: child,
            ),
            child: SizedBox(
              height: 52,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Container(
                        width: 30,
                        height: 30,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                              color: Colors.white.withValues(alpha: 0.7),
                              width: 1.4),
                        ),
                        child: ClipOval(
                          child: (!isGuestMode && avatarUrl != null)
                              ? Image.network(
                                  avatarUrl,
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, __, ___) => const Icon(
                                      Icons.person_outline,
                                      color: Colors.white,
                                      size: 20),
                                )
                              : const Icon(Icons.person_outline,
                                  color: Colors.white, size: 20),
                        ),
                      ),
                      if (!isGuestMode && _unreadNotifCount > 0)
                        Positioned(
                          right: -4,
                          top: -4,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 4, vertical: 1),
                            constraints: const BoxConstraints(
                                minWidth: 16, minHeight: 16),
                            decoration: BoxDecoration(
                              color: const Color(0xFFEF4444),
                              borderRadius: BorderRadius.circular(10),
                              border:
                                  Border.all(color: Colors.white, width: 1.2),
                            ),
                            child: Text(
                              _unreadNotifCount > 99
                                  ? '99+'
                                  : '$_unreadNotifCount',
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 10,
                                  fontWeight: FontWeight.bold,
                                  height: 1.1),
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  GestureDetector(
                    onTap: () {
                      if (isGuestMode) {
                        GuestService.guardRoute(context, '/membership');
                      } else {
                        context.push('/membership', extra: isMember);
                      }
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 6, vertical: 1),
                      decoration: BoxDecoration(
                        color: isGuestMode
                            ? Colors.white.withValues(alpha: 0.18)
                            : isMember
                                ? const Color(0xFFF59E0B)
                                    .withValues(alpha: 0.35)
                                : Colors.white.withValues(alpha: 0.18),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        Icon(
                          isGuestMode
                              ? Icons.person_outline
                              : isMember
                                  ? Icons.workspace_premium
                                  : Icons.lock_open_rounded,
                          size: 10,
                          color: isMember
                              ? const Color(0xFFFCD34D)
                              : Colors.white70,
                        ),
                        const SizedBox(width: 2),
                        Text(
                          memberLabel,
                          style: TextStyle(
                            color: isMember
                                ? const Color(0xFFFCD34D)
                                : Colors.white70,
                            fontSize: 9,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ]),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
      flexibleSpace: FlexibleSpaceBar(
        collapseMode: CollapseMode.pin,
        background: Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: headerGradientColors,
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
          ),
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 16, 34),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  // 问候 + 用户名
                  Text(
                    isGuestMode
                        ? '${_greeting()}　ゲストさん'
                        : _user != null
                            ? '${_greeting()}　${_user!.username}さん'
                            : '${_greeting()}　学生',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 8),
                  // 统计数据行（紧凑）
                  if (!isGuestMode)
                    Row(children: [
                      _StatBadge(
                          icon: Icons.star,
                          color: Colors.amber,
                          label: _user?.level ?? 'N5'),
                      const SizedBox(width: 8),
                      _StatBadge(
                          icon: Icons.diamond_rounded,
                          color: Colors.amberAccent,
                          label: '${totalXp}XP'),
                      const SizedBox(width: 8),
                      _StatBadge(
                          icon: Icons.trending_up_rounded,
                          color: Colors.greenAccent,
                          label: '+$todayXp'),
                      const SizedBox(width: 8),
                      GestureDetector(
                        onTap: _showCheckinCalendar,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: _checkedInToday
                                ? const Color(0xFF4CAF50).withValues(alpha: 0.5)
                                : const Color(0xFFFF6B6B)
                                    .withValues(alpha: 0.55),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                              color: _checkedInToday
                                  ? const Color(0xFF81C784)
                                      .withValues(alpha: 0.6)
                                  : const Color(0xFFFF8A80)
                                      .withValues(alpha: 0.6),
                              width: 1,
                            ),
                          ),
                          child: Row(mainAxisSize: MainAxisSize.min, children: [
                            Icon(
                              _checkedInToday
                                  ? Icons.check_circle_rounded
                                  : Icons.radio_button_unchecked_rounded,
                              size: 13,
                              color: Colors.white,
                            ),
                            const SizedBox(width: 3),
                            Text(
                              _checkedInToday ? '已签到' : '未签到',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ]),
                        ),
                      ),
                    ]),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ─── Word of Day Shimmer ──────────────────────────────────────────────────────

class _WordOfDayShimmer extends StatelessWidget {
  final ColorScheme cs;
  const _WordOfDayShimmer({required this.cs});

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 160,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            cs.primaryContainer.withValues(alpha: 0.4),
            cs.secondaryContainer.withValues(alpha: 0.4)
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(18),
      ),
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            _shimmerBox(cs, 40, 20, radius: 8),
            const SizedBox(width: 8),
            _shimmerBox(cs, 60, 20, radius: 8),
          ]),
          const SizedBox(height: 16),
          _shimmerBox(cs, 120, 36, radius: 6),
          const SizedBox(height: 8),
          _shimmerBox(cs, 80, 20, radius: 6),
          const Spacer(),
          _shimmerBox(cs, double.infinity, 14, radius: 4),
        ],
      ),
    );
  }

  Widget _shimmerBox(ColorScheme cs, double w, double h, {double radius = 4}) {
    return Container(
      width: w,
      height: h,
      decoration: BoxDecoration(
        color: cs.onSurface.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(radius),
      ),
    );
  }
}

// ─── Stat Badge ──────────────────────────────────────────────────────────────

class _StatBadge extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String label;
  const _StatBadge(
      {required this.icon, required this.color, required this.label});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 13, color: color),
        const SizedBox(width: 4),
        Text(label, style: const TextStyle(color: Colors.white, fontSize: 12)),
      ]),
    );
  }
}

// ─── Guest Mode Widgets ──────────────────────────────────────────────────────

class _GuestBanner extends StatelessWidget {
  final VoidCallback onLogin;
  const _GuestBanner({required this.onLogin});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF3B82F6), Color(0xFF6366F1)],
        ),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(children: [
        const Icon(Icons.waving_hand_rounded, color: Colors.white, size: 28),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: const [
                Text('欢迎体验言旅',
                    style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 15)),
                Text('登录后可同步学习进度、使用SRS复习等更多功能',
                    style: TextStyle(color: Colors.white70, fontSize: 12)),
              ]),
        ),
        GestureDetector(
          onTap: onLogin,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(20),
            ),
            child: const Text('登录',
                style: TextStyle(
                    color: Color(0xFF3B82F6),
                    fontWeight: FontWeight.bold,
                    fontSize: 13)),
          ),
        ),
      ]),
    );
  }
}

// ─── Search Bar ──────────────────────────────────────────────────────────────

class _SearchBar extends StatefulWidget {
  @override
  State<_SearchBar> createState() => _SearchBarState();
}

class _SearchBarState extends State<_SearchBar> {
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return GestureDetector(
      onTap: () => context.push('/dictionary'),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [
              cs.primary.withValues(alpha: 0.08),
              cs.primary.withValues(alpha: 0.03)
            ],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(14),
          border:
              Border.all(color: cs.primary.withValues(alpha: 0.2), width: 1),
        ),
        child: Row(children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: cs.primary.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(Icons.search_rounded, color: cs.primary, size: 22),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('输入日语、中文或罗马字搜索…',
                    style: TextStyle(color: Colors.grey[500], fontSize: 14)),
                const SizedBox(height: 2),
                Text('支持假名・汉字・中文释义・JLPT筛选',
                    style: TextStyle(color: Colors.grey[400], fontSize: 11)),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Icon(Icons.arrow_forward_ios_rounded,
              color: cs.primary.withValues(alpha: 0.5), size: 16),
        ]),
      ),
    );
  }
}

// ─── SRS Banner ──────────────────────────────────────────────────────────────

class _SrsReviewBanner extends StatelessWidget {
  final int dueCount;
  const _SrsReviewBanner({required this.dueCount});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () => context.push('/srs-review?from=home'),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [Colors.orange.shade400, Colors.deepOrange.shade400],
          ),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(children: [
          const Icon(Icons.layers_rounded, color: Colors.white, size: 32),
          const SizedBox(width: 14),
          Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('$dueCount 张卡片待复习',
                  style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                      fontSize: 16)),
              const Text('趁热打铁，强化记忆！',
                  style: TextStyle(color: Colors.white70, fontSize: 12)),
            ]),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text('开始复习',
                style: TextStyle(
                    color: Colors.orange.shade700,
                    fontWeight: FontWeight.bold,
                    fontSize: 13)),
          ),
        ]),
      ),
    );
  }
}

// ─── Study Plan Banner ───────────────────────────────────────────────────────

class _StudyPlanBanner extends StatelessWidget {
  final List<Map<String, dynamic>> plans;
  const _StudyPlanBanner({required this.plans});

  @override
  Widget build(BuildContext context) {
    // Show first active plan
    final plan = plans.first;
    final name = plan['name']?.toString() ?? '学习计划';
    final dailyTarget = (plan['dailyTarget'] as int?) ?? 20;
    final planId = plan['id']?.toString() ?? '';
    String typeLabel = '单词';
    if (plan['includeGrammar'] == true) typeLabel = '语法';
    if (plan['includeAnki'] == true) typeLabel = 'Anki';

    return GestureDetector(
      onTap: () => context.push('/study-plan/$planId'),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [const Color(0xFF6D28D9), const Color(0xFF7C3AED)],
          ),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(children: [
          const Icon(Icons.route_rounded, color: Colors.white, size: 32),
          const SizedBox(width: 14),
          Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(name,
                  style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                      fontSize: 16)),
              Text('$typeLabel · 每日$dailyTarget张',
                  style: const TextStyle(color: Colors.white70, fontSize: 12)),
            ]),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text('继续学习',
                style: TextStyle(
                    color: const Color(0xFF6D28D9),
                    fontWeight: FontWeight.bold,
                    fontSize: 13)),
          ),
        ]),
      ),
    );
  }
}

// ─── Word of Day ─────────────────────────────────────────────────────────────

class _TrialPromptBanner extends StatelessWidget {
  final VoidCallback onTap;
  const _TrialPromptBanner({required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFF6366F1), Color(0xFF8B5CF6)],
            ),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Row(children: [
            const Text('🎁', style: TextStyle(fontSize: 28)),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: const [
                    Text('免费体验全部会员功能',
                        style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                            fontSize: 15)),
                    Text('限时体验，每个账号仅限一次',
                        style: TextStyle(color: Colors.white70, fontSize: 12)),
                  ]),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(20),
              ),
              child: const Text('立即体验',
                  style: TextStyle(
                      color: Color(0xFF6366F1),
                      fontWeight: FontWeight.bold,
                      fontSize: 13)),
            ),
          ]),
        ),
      ),
    );
  }
}

class _WordOfDayCard extends StatefulWidget {
  final VocabularyModel word;
  final bool revealed;
  final VoidCallback onReveal;
  final VoidCallback onNext;
  const _WordOfDayCard(
      {required this.word,
      required this.revealed,
      required this.onReveal,
      required this.onNext});

  @override
  State<_WordOfDayCard> createState() => _WordOfDayCardState();
}

class _WordOfDayCardState extends State<_WordOfDayCard> {
  AudioPlayer? _player;
  FlutterTts? _tts;
  bool _playing = false;

  @override
  void dispose() {
    _player?.stop();
    _player?.dispose();
    _tts?.stop();
    super.dispose();
  }

  Future<void> _playWordAudio() async {
    if (_playing) return;
    final w = widget.word;
    if (w.audioUrl != null) {
      // 有音频文件
      _player ??= AudioPlayer();
      try {
        setState(() => _playing = true);
        await _player!.stop();
        if (w.audioUrl!.startsWith('/uploads/')) {
          final fullUrl = AppConfig.serverRoot + w.audioUrl!;
          final localPath = await apiService.downloadToTempFile(fullUrl);
          await _player!.setFilePath(localPath);
        } else {
          await _player!.setUrl(w.audioUrl!);
        }
        await _player!.play();
        if (mounted) setState(() => _playing = false);
      } catch (_) {
        if (mounted) setState(() => _playing = false);
      }
    } else {
      // TTS 回退
      _tts ??= FlutterTts();
      await TtsHelper.configureForJapanese(_tts!);
      setState(() => _playing = true);
      _tts!.setCompletionHandler(() {
        if (mounted) setState(() => _playing = false);
      });
      await TtsHelper.speakJapanese(_tts!, ttsText(w.word, w.reading));
    }
  }

  bool _playingExample = false;

  Future<void> _playExampleAudio() async {
    if (_playingExample) return;
    final w = widget.word;
    final text = w.exampleSentence;
    if (text == null || text.isEmpty) return;
    setState(() => _playingExample = true);
    if (w.exampleAudioUrl != null && w.exampleAudioUrl!.isNotEmpty) {
      _player ??= AudioPlayer();
      try {
        await _player!.stop();
        if (w.exampleAudioUrl!.startsWith('/uploads/')) {
          final fullUrl = AppConfig.serverRoot + w.exampleAudioUrl!;
          final localPath = await apiService.downloadToTempFile(fullUrl);
          await _player!.setFilePath(localPath);
        } else {
          await _player!.setUrl(w.exampleAudioUrl!);
        }
        await _player!.play();
      } catch (_) {}
      if (mounted) setState(() => _playingExample = false);
    } else {
      _tts ??= FlutterTts();
      await TtsHelper.configureForJapanese(_tts!);
      _tts!.setCompletionHandler(() {
        if (mounted) setState(() => _playingExample = false);
      });
      await TtsHelper.speakJapanese(_tts!, text);
    }
  }

  @override
  Widget build(BuildContext context) {
    final word = widget.word;
    final revealed = widget.revealed;
    final cs = Theme.of(context).colorScheme;
    return GestureDetector(
      onTap: () => context.push('/vocabulary/${word.id}'),
      child: Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [cs.primaryContainer, cs.secondaryContainer],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(18),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: cs.primary,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(word.jlptLevel,
                  style: const TextStyle(
                      color: Colors.white,
                      fontSize: 11,
                      fontWeight: FontWeight.bold)),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: cs.tertiary.withValues(alpha: 0.2),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                  word.partOfSpeechRaw != null
                      ? _formatPosRaw(word.partOfSpeechRaw!)
                      : _posLabel(word.partOfSpeech),
                  style: TextStyle(
                      color: cs.tertiary,
                      fontSize: 11,
                      fontWeight: FontWeight.bold)),
            ),
            const Spacer(),
            GestureDetector(
              onTap: () {
                widget.onNext();
                // Wait for parent to update widget.word, then auto play the new word audio.
                Future<void>.delayed(const Duration(milliseconds: 120), () {
                  if (mounted) _playWordAudio();
                });
              },
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: cs.primary.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(Icons.refresh_rounded, size: 14, color: cs.primary),
                  const SizedBox(width: 4),
                  Text('换一词',
                      style: TextStyle(
                          color: cs.primary,
                          fontSize: 12,
                          fontWeight: FontWeight.w500)),
                ]),
              ),
            ),
          ]),
          const SizedBox(height: 14),
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    FuriganaText(
                        text: word.word, fontSize: 36, color: cs.primary),
                    if (word.reading.isNotEmpty &&
                        cleanReading(word.reading) != cleanWord(word.word))
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(cleanReading(word.reading),
                            style: TextStyle(
                                fontSize: 16,
                                color: cs.primary.withValues(alpha: 0.7))),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              GestureDetector(
                onTap: _playWordAudio,
                child: Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: cs.primary.withValues(alpha: 0.1),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    _playing
                        ? Icons.volume_up_rounded
                        : Icons.play_circle_outline_rounded,
                    size: 24,
                    color: cs.primary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          // 意思遮挡翻转
          GestureDetector(
            onTap: () {
              if (!revealed) widget.onReveal();
            },
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 300),
              layoutBuilder: (currentChild, previousChildren) {
                return Stack(
                  alignment: Alignment.centerLeft,
                  children: [
                    ...previousChildren,
                    if (currentChild != null) currentChild,
                  ],
                );
              },
              child: revealed
                  ? Container(
                      key: const ValueKey('revealed'),
                      width: double.infinity,
                      margin: const EdgeInsets.only(top: 2),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: cs.surface.withValues(alpha: 0.48),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: cs.primary.withValues(alpha: 0.10),
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                _revealedLabel(
                                  cs,
                                  icon: Icons.translate_rounded,
                                  label: '释义',
                                ),
                                const SizedBox(height: 8),
                                Text(word.meaningZh,
                                    style: TextStyle(
                                        fontSize: 17,
                                        color: cs.onSurface,
                                        height: 1.45,
                                        fontWeight: FontWeight.w700)),
                              ],
                            ),
                          ),
                          if (word.exampleSentence != null) ...[
                            const SizedBox(height: 10),
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: cs.surface.withValues(alpha: 0.48),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: cs.primary.withValues(alpha: 0.10),
                                ),
                              ),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.center,
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        _revealedLabel(
                                          cs,
                                          icon: Icons.format_quote_rounded,
                                          label: '例文',
                                        ),
                                        const SizedBox(height: 8),
                                        if (word.exampleReading != null &&
                                            hasFurigana(word.exampleReading!))
                                          FuriganaText(
                                            text: word.exampleReading!,
                                            fontSize: 15,
                                            color: cs.onSurfaceVariant,
                                            fontWeight: FontWeight.normal,
                                            textAlign: TextAlign.start,
                                          )
                                        else
                                          Text(word.exampleSentence!,
                                              style: TextStyle(
                                                  fontSize: 15,
                                                  color: cs.onSurfaceVariant,
                                                  height: 1.5,
                                                  fontWeight: FontWeight.w600)),
                                        if (word.exampleMeaningZh != null) ...[
                                          const SizedBox(height: 5),
                                          Text(word.exampleMeaningZh!,
                                              style: TextStyle(
                                                  fontSize: 13,
                                                  color: cs.onSurfaceVariant
                                                      .withValues(alpha: 0.72),
                                                  height: 1.4)),
                                        ],
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  GestureDetector(
                                    onTap: _playExampleAudio,
                                    child: Container(
                                      padding: const EdgeInsets.all(10),
                                      decoration: BoxDecoration(
                                        color:
                                            cs.primary.withValues(alpha: 0.12),
                                        shape: BoxShape.circle,
                                        border: Border.all(
                                          color: cs.primary
                                              .withValues(alpha: 0.14),
                                        ),
                                      ),
                                      child: Icon(
                                        _playingExample
                                            ? Icons.volume_up_rounded
                                            : Icons.play_circle_outline_rounded,
                                        size: 24,
                                        color: cs.primary,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
                    )
                  : Container(
                      key: const ValueKey('hidden'),
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      decoration: BoxDecoration(
                        color: cs.primary.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Center(
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          Icon(Icons.visibility_off_rounded,
                              size: 16, color: cs.primary),
                          const SizedBox(width: 6),
                          Text('点击查看释义',
                              style:
                                  TextStyle(color: cs.primary, fontSize: 13)),
                        ]),
                      ),
                    ),
            ),
          ),
        ]),
      ),
    );
  }

  Widget _revealedLabel(
    ColorScheme cs, {
    required IconData icon,
    required String label,
    bool compact = false,
  }) {
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Container(
        width: compact ? 24 : 28,
        height: compact ? 24 : 28,
        decoration: BoxDecoration(
          color: cs.primary.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Icon(icon, size: compact ? 14 : 16, color: cs.primary),
      ),
      const SizedBox(width: 7),
      Text(
        label,
        style: TextStyle(
          fontWeight: FontWeight.w800,
          fontSize: compact ? 13 : 14,
          color: cs.onSurfaceVariant,
        ),
      ),
    ]);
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

  static String _formatPosRaw(String raw) {
    return raw.replaceFirstMapped(
      RegExp(r'^(自他動|自動|他動|補動)(\d*)'),
      (m) => '${m[1]}詞${m[2] ?? ""}',
    );
  }
}

// ─── Section Title ────────────────────────────────────────────────────────────

class _SectionTitle extends StatelessWidget {
  final String title;
  final IconData icon;
  const _SectionTitle({required this.title, required this.icon});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Row(children: [
      Icon(icon, size: 18, color: cs.primary),
      const SizedBox(width: 6),
      Text(title,
          style: TextStyle(
              fontSize: 16, fontWeight: FontWeight.bold, color: cs.onSurface)),
    ]);
  }
}

// ─── 今日目标卡片 ──────────────────────────────────────────────────────────────

class _DailyGoalsCard extends StatelessWidget {
  final Map<String, dynamic> goals;
  const _DailyGoalsCard({required this.goals});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final studyGoal = goals['study_minutes'] as Map<String, dynamic>?;
    final lessonGoal = goals['lessons'] as Map<String, dynamic>?;
    final reviewGoal = goals['reviews'] as Map<String, dynamic>?;

    final items = <Widget>[];
    if (studyGoal != null) {
      items.add(_CompactGoalItem(
        icon: Icons.schedule_rounded,
        color: const Color(0xFF2563EB),
        label: '学习',
        current: (studyGoal['current'] as int),
        target: (studyGoal['target'] as int),
        unit: '分钟',
      ));
    }
    if (lessonGoal != null) {
      items.add(_CompactGoalItem(
        icon: Icons.check_circle_outline_rounded,
        color: const Color(0xFF059669),
        label: '活动',
        current: (lessonGoal['current'] as int),
        target: (lessonGoal['target'] as int),
        unit: '项',
      ));
    }
    if (reviewGoal != null) {
      items.add(_CompactGoalItem(
        icon: Icons.layers_rounded,
        color: const Color(0xFFEA580C),
        label: '复习',
        current: (reviewGoal['current'] as int),
        target: (reviewGoal['target'] as int),
        unit: '张',
      ));
    }
    if (items.isEmpty) return const SizedBox.shrink();

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: cs.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: cs.outlineVariant),
        boxShadow: [
          BoxShadow(
              color: cs.shadow.withOpacity(0.04),
              blurRadius: 8,
              offset: const Offset(0, 2))
        ],
      ),
      child: Row(
        children: [
          for (int i = 0; i < items.length; i++) ...[
            if (i > 0)
              Container(
                width: 1,
                height: 36,
                margin: const EdgeInsets.symmetric(horizontal: 8),
                color: cs.outlineVariant,
              ),
            Expanded(child: items[i]),
          ],
        ],
      ),
    );
  }
}

class _CompactGoalItem extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String label;
  final int current, target;
  final String unit;
  const _CompactGoalItem(
      {required this.icon,
      required this.color,
      required this.label,
      required this.current,
      required this.target,
      required this.unit});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final progress = target > 0 ? (current / target).clamp(0.0, 1.0) : 0.0;
    final done = progress >= 1.0;
    return Column(mainAxisSize: MainAxisSize.min, children: [
      Row(
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(done ? Icons.check_circle_rounded : icon,
                size: 14, color: done ? const Color(0xFF059669) : color),
            const SizedBox(width: 4),
            Text(label,
                style: TextStyle(
                    fontSize: 11,
                    color: cs.onSurfaceVariant,
                    fontWeight: FontWeight.w500)),
          ]),
      const SizedBox(height: 4),
      Text('$current/$target$unit',
          style: TextStyle(
              fontSize: 13, color: cs.onSurface, fontWeight: FontWeight.bold)),
      const SizedBox(height: 4),
      SizedBox(
        width: 60,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(3),
          child: LinearProgressIndicator(
            value: progress,
            minHeight: 4,
            backgroundColor: cs.surfaceContainerHighest,
            color: done ? const Color(0xFF059669) : color,
          ),
        ),
      ),
    ]);
  }
}

// ─── 测验细分卡片 ──────────────────────────────────────────────────────────────

class _QuizBreakdownCard extends StatelessWidget {
  final Map<String, dynamic> breakdown;
  const _QuizBreakdownCard({required this.breakdown});

  static const _labels = {
    'vocabulary': '单词测验',
    'grammar': '语法测验',
    'listening': '听力测验',
    'mixed': '综合测验',
  };

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final entries = breakdown.entries.where((e) {
      final v = e.value;
      return v is int ? v > 0 : true;
    }).toList();
    if (entries.isEmpty) return const SizedBox.shrink();

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: cs.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: cs.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('📝 今日测验',
              style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: cs.onSurface)),
          const SizedBox(height: 6),
          ...entries.map((e) {
            final label = _labels[e.key] ?? e.key;
            final count = e.value is int ? e.value : 0;
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(label,
                      style:
                          TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
                  Text('$count 次',
                      style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: cs.onSurface)),
                ],
              ),
            );
          }),
        ],
      ),
    );
  }
}

// ─── 快速入口 ──────────────────────────────────────────────────────────────────

class _QuickActions extends StatelessWidget {
  final int srsCount;
  const _QuickActions({required this.srsCount});

  @override
  Widget build(BuildContext context) {
    return Row(children: [
      Expanded(
          child: _QuickActionBtn(
        icon: Icons.layers_rounded,
        label: 'SRS复习${srsCount > 0 ? ' ($srsCount)' : ''}',
        color: const Color(0xFFFF9800),
        onTap: () => context.push('/srs-review?from=home'),
      )),
      const SizedBox(width: 10),
      Expanded(
          child: _QuickActionBtn(
        icon: Icons.menu_book_rounded,
        label: '单词学习',
        color: const Color(0xFF4CAF50),
        onTap: () => context.push('/vocabulary'),
      )),
    ]);
  }
}

class _QuickActionBtn extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;
  const _QuickActionBtn(
      {required this.icon,
      required this.label,
      required this.color,
      required this.onTap});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 14),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [color, color.withOpacity(0.75)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(14),
          boxShadow: [
            BoxShadow(
                color: color.withOpacity(0.2),
                blurRadius: 8,
                offset: const Offset(0, 3))
          ],
        ),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, color: Colors.white, size: 24),
          const SizedBox(height: 6),
          Text(label,
              style: const TextStyle(
                  color: Colors.white,
                  fontSize: 11,
                  fontWeight: FontWeight.w600),
              textAlign: TextAlign.center,
              overflow: TextOverflow.ellipsis),
        ]),
      ),
    );
  }
}

// ─── Category Grid (可复用的 3 列宫格) ──────────────────────────────────────────

typedef _CatItem = ({
  IconData icon,
  String label,
  String sub,
  String path,
  Color color,
  String? tierId
});

class _CategoryGrid extends StatelessWidget {
  final List<_CatItem> items;
  final bool isMember;
  const _CategoryGrid({required this.items, this.isMember = false});

  @override
  Widget build(BuildContext context) {
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        crossAxisSpacing: 12,
        mainAxisSpacing: 12,
        childAspectRatio: 0.95,
      ),
      itemCount: items.length,
      itemBuilder: (context, i) {
        final f = items[i];
        return _FeatureTile(
          icon: f.icon,
          label: f.label,
          sub: f.sub,
          path: f.path,
          color: f.color,
          tierId: f.tierId,
          isMember: isMember,
        );
      },
    );
  }
}

// ─── Game Banner (游戏区横幅) ─────────────────────────────────────────────────

class _GameBanner extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Column(children: [
      _GameCard(
        title: '动词方块',
        subtitle: '趣味闯关 · 动词变形',
        icon: Icons.translate_rounded,
        color: const Color(0xFF9C27B0),
        onTap: () => context.push('/game', extra: 'verbs'),
      ),
      const SizedBox(height: 12),
      _GameCard(
        title: '助词方块',
        subtitle: '趣味闯关 · 助词填空',
        icon: Icons.extension_rounded,
        color: const Color(0xFFE91E63),
        onTap: () => context.push('/game', extra: 'particles'),
      ),
    ]);
  }
}

class _GameCard extends StatelessWidget {
  final String title;
  final String subtitle;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  const _GameCard({
    required this.title,
    required this.subtitle,
    this.icon = Icons.sports_esports_rounded,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [color, color.withValues(alpha: 0.7)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(16),
          boxShadow: [
            BoxShadow(
              color: color.withValues(alpha: 0.25),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Row(children: [
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.2),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(icon, color: Colors.white, size: 28),
          ),
          const SizedBox(width: 14),
          Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title,
                  style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                      fontSize: 16)),
              const SizedBox(height: 3),
              Text(subtitle,
                  style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.85),
                      fontSize: 12)),
            ]),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text('开始',
                style: TextStyle(
                    color: color, fontWeight: FontWeight.bold, fontSize: 13)),
          ),
        ]),
      ),
    );
  }
}

class _FeatureTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final String sub;
  final String path;
  final Color color;
  final String? tierId;
  final bool isMember;
  const _FeatureTile(
      {required this.icon,
      required this.label,
      required this.sub,
      required this.path,
      required this.color,
      this.tierId,
      this.isMember = false});

  @override
  Widget build(BuildContext context) {
    final blocked = tierId != null &&
        !isMember &&
        membershipService.isBlocked(tierId!, isMember: isMember);
    return InkWell(
      onTap: () {
        // 游客模式：拦截需要登录的功能
        if (GuestService.guardRoute(context, path)) return;
        if (blocked) {
          showDialog(
            context: context,
            builder: (ctx) => AlertDialog(
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20)),
              contentPadding: const EdgeInsets.fromLTRB(24, 20, 24, 0),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 56,
                    height: 56,
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFFF59E0B), Color(0xFFD97706)],
                      ),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: const Center(
                        child: Text('👑', style: TextStyle(fontSize: 28))),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    '$label 仅限会员使用',
                    style: const TextStyle(
                        fontSize: 16, fontWeight: FontWeight.bold),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '升级会员即可解锁全部功能',
                    style: TextStyle(fontSize: 13, color: Colors.grey[600]),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 8),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: const Text('稍后再说'),
                ),
                FilledButton(
                  onPressed: () {
                    Navigator.of(ctx).pop();
                    context.push('/membership', extra: false);
                  },
                  style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFFF59E0B)),
                  child: const Text('查看权益'),
                ),
              ],
            ),
          );
          return;
        }
        SakuraFallController.playIfEnabled(context);
        context.push(path);
      },
      borderRadius: BorderRadius.circular(16),
      child: AnimeCardDecoration(
        color: color,
        borderRadius: 16,
        enableSakuraDecoration: false,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
          decoration: BoxDecoration(
            color: color.withValues(alpha: blocked ? 0.05 : 0.10),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
                color: color.withValues(alpha: blocked ? 0.12 : 0.22)),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: blocked ? 0.08 : 0.18),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(icon,
                        color: blocked ? color.withValues(alpha: 0.4) : color,
                        size: 26),
                  ),
                  if (blocked)
                    Positioned(
                      top: -2,
                      right: -2,
                      child: Container(
                        width: 20,
                        height: 20,
                        decoration: BoxDecoration(
                          color: const Color(0xFFF59E0B),
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white, width: 1.5),
                        ),
                        child: const Icon(Icons.workspace_premium,
                            size: 11, color: Colors.white),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 12,
                  color: blocked ? color.withValues(alpha: 0.4) : color,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                blocked ? '会员专属' : sub,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 10,
                  color: blocked ? Colors.grey : color.withValues(alpha: 0.7),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
