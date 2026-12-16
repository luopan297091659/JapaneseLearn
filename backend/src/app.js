// ── 强制进程时区为东京时间（JST, UTC+9）────────────────────────────────────
// 必须在 require('dotenv') 之前设置，确保 new Date() / Date.now() 均基于 JST
process.env.TZ = process.env.TZ || 'Asia/Tokyo';

require('dotenv').config();
const express = require('express');
const cors = require('cors');
const helmet = require('helmet');
const morgan = require('morgan');
const rateLimit = require('express-rate-limit');
const path = require('path');
const fs = require('fs');
const http = require('http');
const https = require('https');

const { sequelize } = require('./config/database');
const logger = require('./utils/logger');

// Routes
const authRoutes = require('./routes/auth');
const userRoutes = require('./routes/users');
const vocabularyRoutes = require('./routes/vocabulary');
const grammarRoutes = require('./routes/grammar');
const srsRoutes = require('./routes/srs');
const quizRoutes = require('./routes/quiz');
const listenRoutes = require('./routes/listening');
const newsRoutes = require('./routes/news');
const progressRoutes = require('./routes/progress');
const dictionaryRoutes = require('./routes/dictionary');
const ankiRoutes = require('./routes/anki');
const adminRoutes = require('./routes/admin');
const syncRoutes  = require('./routes/sync');
const gameRoutes  = require('./routes/game');
const aiRoutes    = require('./routes/ai');
const forumRoutes = require('./routes/forum');
const wrongAnswersRoutes = require('./routes/wrongAnswers');
const pronunciationRoutes = require('./routes/pronunciation');
const listeningChannelRoutes = require('./routes/listeningChannel');
const reportRoutes = require('./routes/reports');
const notificationRoutes = require('./routes/notifications');
const kokoroTtsRoutes = require('./routes/kokoroTts');
const kokoroAudioManagementRoutes = require('./routes/kokoroAudioManagement');
const kanaRoutes = require('./routes/kana');
const stripeRoutes = require('./routes/stripe');
const { router: stripeRouter, stripeWebhook } = stripeRoutes;
const paymentRoutes = require('./routes/payment');
const jlptExamRoutes = require('./routes/jlptExam');
const jlptResourceRoutes = require('./routes/jlptResources');
const sharedVocabRoutes = require('./routes/sharedVocab');

const app = express();

function getRequestPath(req) {
  return req.originalUrl || req.path || '';
}

// Security
app.use(helmet());

// Admin panel 需要内联脚本，覆盖 helmet 默认的严格 CSP
app.use('/admin', (_req, res, next) => {
  res.setHeader(
    'Content-Security-Policy',
    "default-src 'self'; script-src 'self' 'unsafe-inline'; script-src-attr 'unsafe-inline'; style-src 'self' https: 'unsafe-inline'; img-src 'self' data:; font-src 'self' https: data:; connect-src 'self'"
  );
  next();
});

// 论坛前端 CSP
app.use('/forum', (_req, res, next) => {
  res.setHeader(
    'Content-Security-Policy',
    "default-src 'self'; script-src 'self' 'unsafe-inline'; script-src-attr 'unsafe-inline'; style-src 'self' https: 'unsafe-inline'; img-src 'self' data: https:; font-src 'self' https: data:; connect-src 'self'"
  );
  next();
});

// 官网首页 CSP（根路径 / 和 /home）
const homeCsp = "default-src 'self'; script-src 'self' 'unsafe-inline'; style-src 'self' 'unsafe-inline'; img-src 'self' data: https:; font-src 'self' https: data:; connect-src 'self'";
app.use('/home', (_req, res, next) => {
  res.setHeader('Content-Security-Policy', homeCsp);
  next();
});
app.use('/download', (_req, res, next) => {
  res.setHeader('Content-Security-Policy', homeCsp);
  next();
});
app.get('/', (_req, res, next) => {
  res.setHeader('Content-Security-Policy', homeCsp);
  next();
});
app.use(['/support', '/tutoring'], (_req, res, next) => {
  res.setHeader('Content-Security-Policy', homeCsp);
  next();
});
app.use('/jlpt', (_req, res, next) => {
  res.setHeader('Content-Security-Policy', homeCsp);
  next();
});

// 会员页 CSP（需要连接 Stripe）
const membershipCsp = "default-src 'self'; script-src 'self' 'unsafe-inline' https://js.stripe.com; style-src 'self' 'unsafe-inline'; img-src 'self' data: https:; font-src 'self' https: data:; connect-src 'self' https://api.stripe.com; frame-src https://js.stripe.com https://hooks.stripe.com";
app.use('/membership', (_req, res, next) => {
  res.setHeader('Content-Security-Policy', membershipCsp);
  next();
});

// Web 前端同样需要内联脚本/样式的 CSP
app.use('/app', (_req, res, next) => {
  res.setHeader(
    'Content-Security-Policy',
    "default-src 'self'; script-src 'self' 'unsafe-inline'; script-src-attr 'unsafe-inline'; style-src 'self' https: 'unsafe-inline'; img-src 'self' data: https:; font-src 'self' https: data:; media-src 'self' blob: https:; connect-src 'self'; frame-src 'self' https://www.youtube.com https://player.bilibili.com"
  );
  next();
});

app.use(cors({
  origin: process.env.ALLOWED_ORIGINS?.split(',') || '*',
  credentials: true,
}));

// Rate limiting
// 公开列表查询的宽松限流（共享词库、听力等公开资源）
const publicListLimiter = rateLimit({
  windowMs: 1 * 60 * 1000, // 1 minute
  max: 500, // 500 requests per minute
  message: { error: 'Too many requests, please try again later.' },
  skip: (req) => {
    // 仅对特定的GET查询端点应用此限流
    return !(
      req.method === 'GET' && 
      (getRequestPath(req).match(/^\/api\/v\d+\/shared-vocab\/decks$/) || 
       getRequestPath(req).match(/^\/api\/v\d+\/listening\/channels$/) ||
       getRequestPath(req).match(/^\/api\/v\d+\/listening\/episodes$/))
    );
  },
});

// 标准限流
const limiter = rateLimit({
  windowMs: 15 * 60 * 1000, // 15 minutes
  max: 2000,
  message: { error: 'Too many requests, please try again later.' },
  skip: (req) => {
    // 公开列表查询由 publicListLimiter 单独处理
    if (
      req.method === 'GET' && 
      (getRequestPath(req).match(/^\/api\/v\d+\/shared-vocab\/decks$/) ||
       getRequestPath(req).match(/^\/api\/v\d+\/listening\/channels$/) ||
       getRequestPath(req).match(/^\/api\/v\d+\/listening\/episodes$/))
    ) {
      return true;
    }
    if (
      req.method === 'POST' &&
      (getRequestPath(req).match(/^\/api\/v\d+\/vocabulary\/bulk$/) ||
       getRequestPath(req).match(/^\/api\/v\d+\/shared-vocab\/audio\/upload$/))
    ) {
      return true;
    }
    // admin 和 auth 跳过
    return getRequestPath(req).startsWith('/admin') || getRequestPath(req).startsWith('/auth');
  },
});

// 应用公开列表限流（优先级高）
app.use('/api/', publicListLimiter);
// 应用标准限流
app.use('/api/', limiter);

// Stripe webhook needs raw body for signature verification — must come before express.json()
app.post('/api/v1/stripe/webhook', express.raw({ type: 'application/json' }), stripeWebhook);
// 兼容 Stripe Dashboard 上历史配置的端点路径
app.post('/stripe_webhooks', express.raw({ type: 'application/json' }), stripeWebhook);
app.post('/api/v1/stripe_webhooks', express.raw({ type: 'application/json' }), stripeWebhook);

// Body parsing
app.use(express.json({ limit: '50mb' }));
app.use(express.urlencoded({ extended: true, limit: '50mb' }));

// Logging
app.use(morgan('combined', { stream: { write: (msg) => logger.info(msg.trim()) } }));

// API 请求日志（写入 api_logs 表，用于流量监控）
const { apiLogger } = require('./middlewares/apiLogger');
app.use(apiLogger);

// Static files (audio, images)
app.use('/uploads', express.static(path.join(__dirname, '../uploads')));
app.use('/audio', express.static(path.join(__dirname, '../uploads/audio')));
app.use('/uploads/shared-vocab-covers', express.static(path.join(__dirname, '../uploads/shared-vocab-covers')));
const tutoringPagePath = path.join(__dirname, '../public/tutoring/index.html');
app.get('/tutoring', (_req, res, next) => {
  res.type('html');
  res.setHeader('Content-Disposition', 'inline');
  res.setHeader('X-Content-Type-Options', 'nosniff');
  res.sendFile(tutoringPagePath, err => {
    if (err) next(err);
  });
});
// Root-level static files (meta.json etc)
app.use(express.static(path.join(__dirname, '../public'), { index: false }));
// Admin panel static files
app.use('/admin', express.static(path.join(__dirname, '../public/admin')));
app.get('/admin', (req, res) => res.sendFile(path.join(__dirname, '../public/admin/index.html')));
// Web frontend static files
app.use('/app', express.static(path.join(__dirname, '../public/app')));
app.get('/app', (req, res) => res.sendFile(path.join(__dirname, '../public/app/index.html')));
// Official website (homepage)
app.use('/home', (req, res, next) => {
  if (req.path === '/' || req.path === '/index.html') return res.redirect(301, '/');
  next();
});
app.use('/home', express.static(path.join(__dirname, '../public/home'), { index: false }));
app.use('/download', express.static(path.join(__dirname, '../public/download')));
app.get('/download', (req, res) => res.sendFile(path.join(__dirname, '../public/download/index.html')));
app.get('/', (req, res) => res.sendFile(path.join(__dirname, '../public/home/index.html')));
// Membership page
app.use('/membership', express.static(path.join(__dirname, '../public/membership')));
app.get('/membership', (req, res) => res.sendFile(path.join(__dirname, '../public/membership/index.html')));
// Privacy policy
app.use('/privacy', express.static(path.join(__dirname, '../public/privacy')));
app.get('/privacy', (req, res) => res.sendFile(path.join(__dirname, '../public/privacy/index.html')));
// Forum static files
app.use('/forum', express.static(path.join(__dirname, '../public/forum')));
app.get('/forum', (req, res) => res.sendFile(path.join(__dirname, '../public/forum/index.html')));
// Support page
app.use('/support', express.static(path.join(__dirname, '../public/support')));
app.get('/support', (req, res) => res.sendFile(path.join(__dirname, '../public/support/index.html')));
// Public Japanese learning guides
app.use('/learn', express.static(path.join(__dirname, '../public/learn')));
app.get('/learn', (req, res) => res.sendFile(path.join(__dirname, '../public/learn/index.html')));
app.use('/about', express.static(path.join(__dirname, '../public/about')));
app.get('/about', (req, res) => res.sendFile(path.join(__dirname, '../public/about/index.html')));
app.use('/editorial-policy', express.static(path.join(__dirname, '../public/editorial-policy')));
app.get('/editorial-policy', (req, res) => res.sendFile(path.join(__dirname, '../public/editorial-policy/index.html')));
// JLPT real past papers
app.use('/jlpt', express.static(path.join(__dirname, '../public/jlpt-papers')));
app.get('/jlpt', (req, res) => res.sendFile(path.join(__dirname, '../public/jlpt-papers/index.html')));
// Tools pages
app.use('/tools', (_req, res, next) => {
  res.setHeader(
    'Content-Security-Policy',
    "default-src 'self'; script-src 'self' 'unsafe-inline' https://cdn.jsdelivr.net; style-src 'self' 'unsafe-inline'; img-src 'self' data: blob:; font-src 'self' https: data:; media-src 'self' blob: https:; connect-src 'self'"
  );
  next();
});
app.use('/tools', express.static(path.join(__dirname, '../public/tools')));
app.get('/tools', (req, res) => res.sendFile(path.join(__dirname, '../public/tools/index.html')));
app.get('/tools/screenshot-generator', (req, res) => res.sendFile(path.join(__dirname, '../public/tools/screenshot-generator/index.html')));
app.get('/tools/kokoro-tts', (req, res) => res.sendFile(path.join(__dirname, '../public/tools/kokoro-tts/index.html')));
app.get('/tools/jlpt-mock-exam', (req, res) => res.sendFile(path.join(__dirname, '../public/tools/jlpt-mock-exam/index.html')));
app.get('/tools/media-downloader', (req, res) => res.sendFile(path.join(__dirname, '../public/tools/media-downloader/index.html')));

// API Routes
app.use('/api/v1/auth', authRoutes);
app.use('/api/v1/users', userRoutes);
app.use('/api/v1/vocabulary', vocabularyRoutes);
app.use('/api/v1/grammar', grammarRoutes);
app.use('/api/v1/srs', srsRoutes);
app.use('/api/v1/quiz', quizRoutes);
app.use('/api/v1/listening', listenRoutes);
app.use('/api/v1/news', newsRoutes);
app.use('/api/v1/progress', progressRoutes);
app.use('/api/v1/dictionary', dictionaryRoutes);
app.use('/api/v1/anki', ankiRoutes);
app.use('/api/v1/admin', adminRoutes);
app.use('/api/v1/sync', syncRoutes);
app.use('/api/v1/game', gameRoutes);
app.use('/api/v1/ai', aiRoutes);
app.use('/api/v1/forum', forumRoutes);
app.use('/api/v1/wrong-answers', wrongAnswersRoutes);
app.use('/api/v1/pronunciation', pronunciationRoutes);
app.use('/api/v1/listening-channels', listeningChannelRoutes);
app.use('/api/v1/reports', reportRoutes);
app.use('/api/v1/notifications', notificationRoutes);
app.use('/api/v1/tts', kokoroTtsRoutes);
app.use('/api/v1/kokoro-audio', kokoroAudioManagementRoutes);
app.use('/api/v1/kana', kanaRoutes);
app.use('/api/v1/stripe', stripeRouter);
app.use('/api/v1/payment', paymentRoutes);
app.use('/api/v1/jlpt-exams', jlptExamRoutes);
app.use('/api/v1/jlpt-resources', jlptResourceRoutes);
app.use('/api/v1/tools', require('./routes/tools'));
app.use('/api/v1/media-download', require('./routes/mediaDownload'));
app.use('/api/v1/shared-vocab', sharedVocabRoutes);

// 公开接口：支持渠道
const {
  getPublicSupportChannels,
  getPublicFreeLessonAlbums,
  getPublicTutoringConfig,
} = require('./controllers/adminController');
const asyncHandlerPublic = fn => (req, res, next) => Promise.resolve(fn(req, res, next)).catch(next);
app.get('/api/v1/support-channels', asyncHandlerPublic(getPublicSupportChannels));
app.get('/api/v1/home/free-lessons', asyncHandlerPublic(getPublicFreeLessonAlbums));
app.get('/api/v1/tutoring', asyncHandlerPublic(getPublicTutoringConfig));

// Health check
app.get('/health', (req, res) => {
  res.json({ status: 'ok', timestamp: new Date().toISOString() });
});

// 404 handler
app.use((req, res) => {
  res.status(404).json({ error: 'Route not found', code: 'NOT_FOUND', path: req.originalUrl });
});

// Global error handler
app.use((err, req, res, next) => {
  logger.error(`[${req.method} ${req.originalUrl}] ${err.stack || err.message}`);

  // Sequelize validation errors
  if (err.name === 'SequelizeValidationError' || err.name === 'SequelizeUniqueConstraintError') {
    const messages = (err.errors || []).map(e => e.message);
    return res.status(400).json({
      error: messages.join('; ') || '数据验证失败',
      code: 'VALIDATION_ERROR',
      details: messages,
    });
  }

  // Multer file upload errors
  if (err.code === 'LIMIT_FILE_SIZE') {
    return res.status(413).json({ error: '文件大小超出限制', code: 'FILE_TOO_LARGE' });
  }
  if (err.code === 'LIMIT_UNEXPECTED_FILE') {
    return res.status(400).json({ error: '不支持的文件字段', code: 'UNEXPECTED_FILE' });
  }

  // JWT / Auth errors
  if (err.name === 'JsonWebTokenError' || err.name === 'TokenExpiredError') {
    return res.status(401).json({ error: '令牌无效或已过期', code: 'TOKEN_INVALID' });
  }

  // SyntaxError (bad JSON body)
  if (err instanceof SyntaxError && err.status === 400 && 'body' in err) {
    return res.status(400).json({ error: '请求体 JSON 格式错误', code: 'BAD_JSON' });
  }

  const status = err.status || err.statusCode || 500;
  const message = status < 500 ? err.message : (
    process.env.NODE_ENV === 'production' ? '服务器内部错误，请稍后重试' : err.message
  );
  res.status(status).json({
    error: message,
    code: status < 500 ? 'CLIENT_ERROR' : 'SERVER_ERROR',
    ...(process.env.NODE_ENV !== 'production' && status >= 500 ? { stack: err.stack } : {}),
  });
});

// Start server
const PORT = process.env.PORT || 8002;

async function start() {
  try {
    await sequelize.authenticate();
    logger.info('Database connection established.');
    // 生产环境只做 "CREATE TABLE IF NOT EXISTS"，不执行任何 ALTER
    // 如需新增字段请手动执行 SQL migration
    // 确保所有模型已注册到 sequelize，再执行 sync
    require('./models/Forum');
    require('./models/PasswordResetCode');
    require('./models/index');
    try {
      await sequelize.sync({ alter: { drop: false } }); // 自动添加新列，但不删除现有列/数据
    } catch (syncErr) {
      // 忽略已存在的唯一索引冲突（ER_DUP_ENTRY on ADD INDEX）
      if (syncErr.original && syncErr.original.errno === 1062) {
        logger.warn('Sync warning: duplicate index skipped - ' + syncErr.original.sqlMessage);
      } else {
        throw syncErr;
      }
    }

    // 初始化论坛默认分类
    const { seedCategories } = require('./controllers/forumController');
    await seedCategories();

    // 为已有用户生成邀请码
    const crypto = require('crypto');
    const User = require('./models/User');
    const usersNoCode = await User.findAll({ where: { invite_code: null } });
    for (const u of usersNoCode) {
      let code;
      for (let i = 0; i < 10; i++) {
        code = crypto.randomBytes(4).toString('hex').toUpperCase();
        const exists = await User.findOne({ where: { invite_code: code } });
        if (!exists) break;
      }
      await u.update({ invite_code: code });
    }
    if (usersNoCode.length) logger.info(`Generated invite codes for ${usersNoCode.length} existing users.`);

    // 初始化音频存储服务
    const audioLocalizationService = require('./services/audioLocalizationService');
    await audioLocalizationService.ensureAudioDirectories();
    logger.info('Audio storage directories initialized.');

    // 启动Kokoro音频定时清理任务
    const audioCleanupService = require('./services/audioCleanupService');
    audioCleanupService.startCleanupSchedule();
    logger.info('Kokoro audio cleanup scheduler started.');

    const certPath = process.env.SSL_CERT_PATH || './certs/cert.pem';
    const keyPath  = process.env.SSL_KEY_PATH  || './certs/key.pem';

    if (fs.existsSync(certPath) && fs.existsSync(keyPath)) {
      // HTTPS mode
      const credentials = {
        cert: fs.readFileSync(certPath),
        key:  fs.readFileSync(keyPath),
      };
      https.createServer(credentials, app).listen(PORT, () => {
        logger.info(`HTTPS Server running on port ${PORT}`);
      });
    } else {
      // HTTP fallback（开发环境证书未生成时）
      logger.warn('SSL cert not found, falling back to HTTP. Run scripts/gen_cert.ps1 to generate certificates.');
      http.createServer(app).listen(PORT, () => {
        logger.info(`HTTP Server running on port ${PORT} (no SSL)`);
      });
    }
  } catch (err) {
    logger.error('Failed to start server:', err);
    process.exit(1);
  }
}

start();

module.exports = app;
