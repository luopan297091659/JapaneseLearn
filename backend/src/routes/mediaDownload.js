const express = require('express');
const { spawn } = require('child_process');
const os = require('os');
const path = require('path');
const rateLimit = require('express-rate-limit');
const axios = require('axios');
const { authenticate } = require('../middlewares/auth');
const asyncHandler = require('../utils/asyncHandler');
const logger = require('../utils/logger');

const router = express.Router();
const MAX_ACTIVE_DOWNLOADS = Number(process.env.MEDIA_DOWNLOAD_CONCURRENCY || 2);
const MAX_FILE_BYTES = 500 * 1024 * 1024;
const INFO_TIMEOUT_MS = 60 * 1000;
const DOWNLOAD_TIMEOUT_MS = 10 * 60 * 1000;
const ALLOWED_HOSTS = ['youtube.com', 'youtu.be', 'bilibili.com', 'b23.tv'];
const ALLOWED_SUBTITLE_HOSTS = ['youtube.com', 'googlevideo.com', 'bilibili.com', 'bilivideo.com', 'hdslb.com'];
let activeDownloads = 0;
let resolvedYtDlp = null;

const userLimiter = limit => rateLimit({
  windowMs: 15 * 60 * 1000,
  limit,
  keyGenerator: req => `user:${req.user.id}`,
  standardHeaders: 'draft-8',
  legacyHeaders: false,
  message: { error: '请求次数较多，请稍后再试。' },
});

function getYtDlpCandidates() {
  const candidates = [];
  if (process.env.YT_DLP_BIN) candidates.push([process.env.YT_DLP_BIN, []]);
  if (process.env.YT_DLP_PYTHON) candidates.push([process.env.YT_DLP_PYTHON, ['-m', 'yt_dlp']]);
  if (process.platform !== 'win32') candidates.push([path.join(os.homedir(), '.local', 'bin', 'yt-dlp'), []]);
  candidates.push(['yt-dlp', []], ['yt-dlp.exe', []]);
  if (process.platform === 'win32') candidates.push(['py', ['-m', 'yt_dlp']], ['python', ['-m', 'yt_dlp']]);
  else candidates.push(['python3', ['-m', 'yt_dlp']], ['python', ['-m', 'yt_dlp']]);
  return candidates.filter((candidate, index, all) => all.findIndex(item => item[0] === candidate[0]) === index);
}

async function resolveYtDlp() {
  if (resolvedYtDlp) return resolvedYtDlp;
  const candidates = getYtDlpCandidates();
  for (const [command, prefixArgs] of candidates) {
    const works = await new Promise(resolve => {
      let child;
      try { child = spawn(command, [...prefixArgs, '--version'], { windowsHide: true }); }
      catch (_) { resolve(false); return; }
      child.stdout.resume();
      child.stderr.resume();
      child.once('error', () => resolve(false));
      child.once('close', code => resolve(code === 0));
    });
    if (works) {
      resolvedYtDlp = [command, prefixArgs];
      return resolvedYtDlp;
    }
  }
  throw new Error('服务器尚未安装 yt-dlp，或 PM2 的运行环境无法访问其安装位置。');
}

async function spawnYtDlp(args, options = {}) {
  const [command, prefixArgs] = await resolveYtDlp();
  return new Promise((resolve, reject) => {
    const child = spawn(command, [...prefixArgs, ...args], { windowsHide: true, ...options });
    child.once('spawn', () => resolve(child));
    child.once('error', error => {
      resolvedYtDlp = null;
      reject(error);
    });
  });
}

function validateMediaUrl(value) {
  if (typeof value !== 'string' || value.length > 2048) return null;
  let url;
  try { url = new URL(value.trim()); } catch (_) { return null; }
  if (url.protocol !== 'https:' || url.username || url.password || url.port) return null;
  const host = url.hostname.toLowerCase().replace(/\.$/, '');
  if (!ALLOWED_HOSTS.some(domain => host === domain || host.endsWith(`.${domain}`))) return null;
  return url.toString();
}

function ytDlpRuntimeArgs() {
  const args = ['--remote-components', 'ejs:github'];
  if (process.env.YT_DLP_DENO_BIN) args.push('--js-runtimes', `deno:${process.env.YT_DLP_DENO_BIN}`);
  else if (process.env.YT_DLP_NODE_BIN) args.push('--js-runtimes', `node:${process.env.YT_DLP_NODE_BIN}`);
  else if (Number(process.versions.node.split('.')[0]) >= 22) args.push('--js-runtimes', `node:${process.execPath}`);
  return args;
}

function ytDlpCookieArgs() {
  return process.env.YT_DLP_COOKIES ? ['--cookies', process.env.YT_DLP_COOKIES] : [];
}

function userFacingExtractorError(error) {
  const message = String(error?.message || '');
  if (/javascript runtime|yt-dlp-ejs|challenge solver|\[jsc\]/i.test(message)) {
    return 'YouTube 解析依赖未就绪。请安装 yt-dlp-ejs，并配置 Node.js 22+ 或 Deno 2.3+ runtime 后重试。';
  }
  if (/sign in to confirm.*not a bot/i.test(message)) {
    return 'YouTube 要求登录验证。管理员可配置 YT_DLP_COOKIES cookies 文件后重试。';
  }
  if (/sign in to confirm|not a bot|http error 403|forbidden/i.test(message)) {
    return 'YouTube 拒绝了服务器请求。可能是服务器出口 IP 限制、视频需要登录或地区受限；请查看后端 yt-dlp 日志确认具体原因。';
  }
  return '无法读取视频信息，请确认视频公开可访问。';
}

async function runYtDlp(args, timeoutMs = INFO_TIMEOUT_MS, maxOutputBytes = 12 * 1024 * 1024) {
  const child = await spawnYtDlp(args);
  return new Promise((resolve, reject) => {
    const chunks = [];
    let size = 0;
    let stderr = '';
    let timedOut = false;
    const timer = setTimeout(() => { timedOut = true; child.kill('SIGKILL'); }, timeoutMs);
    child.stdout.on('data', chunk => {
      size += chunk.length;
      if (size > maxOutputBytes) child.kill('SIGKILL');
      else chunks.push(chunk);
    });
    child.stderr.on('data', chunk => { stderr = (stderr + chunk.toString()).slice(-5000); });
    child.on('error', error => { clearTimeout(timer); reject(error); });
    child.on('close', code => {
      clearTimeout(timer);
      if (size > maxOutputBytes) return reject(new Error('视频信息过大。'));
      if (code !== 0) return reject(new Error(timedOut ? '读取视频信息超时。' : (stderr || '无法读取视频信息。').slice(-1000)));
      resolve(Buffer.concat(chunks).toString('utf8'));
    });
  });
}

async function extractInfo(url) {
  const raw = await runYtDlp(['--ignore-config', ...ytDlpRuntimeArgs(), ...ytDlpCookieArgs(), '--dump-single-json', '--skip-download', '--no-playlist', '--no-warnings', url]);
  const info = JSON.parse(raw);
  const formats = (info.formats || []).filter(format => format.format_id && format.ext && format.ext.length <= 8);
  const videos = formats.filter(format => format.vcodec && format.vcodec !== 'none')
    .sort((a, b) => (Number(b.height) || 0) - (Number(a.height) || 0) || (Number(b.tbr) || 0) - (Number(a.tbr) || 0));
  const audios = formats.filter(format => format.acodec && format.acodec !== 'none' && (!format.vcodec || format.vcodec === 'none'))
    .sort((a, b) => (Number(b.abr) || 0) - (Number(a.abr) || 0));
  const subtitles = [];
  for (const [automatic, collection] of [[false, info.subtitles], [true, info.automatic_captions]]) {
    for (const [lang, tracks] of Object.entries(collection || {})) {
      for (const track of tracks || []) {
        if (!track.url || !track.ext) continue;
        subtitles.push({ lang, name: track.name || lang, ext: track.ext, automatic, url: track.url });
      }
    }
  }
  return {
    title: String(info.title || 'video').slice(0, 180),
    duration: Number(info.duration) || 0,
    videos: videos.map(format => ({
      id: String(format.format_id), ext: String(format.ext),
      label: `${format.height ? `${format.height}p · ` : ''}${format.ext.toUpperCase()}${format.fps ? ` · ${format.fps} fps` : ''}${format.acodec && format.acodec !== 'none' ? ' · 含音频' : ' · 仅视频'}`,
      height: Number(format.height) || 0,
      hasAudio: Boolean(format.acodec && format.acodec !== 'none'),
    })),
    audios: audios.map(format => ({
      id: String(format.format_id), ext: String(format.ext),
      label: `${format.ext.toUpperCase()}${format.abr ? ` · ${Math.round(format.abr)} kbps` : ''}${format.audio_channels ? ` · ${format.audio_channels} 声道` : ''}`,
      bitrate: Number(format.abr) || 0,
    })),
    subtitles: subtitles.map(({ lang, name, ext, automatic }) => ({ lang, name, ext, automatic })),
    _subtitleTracks: subtitles,
  };
}

function cleanFilename(value) {
  return String(value || 'video').replace(/[\\/:*?"<>|\u0000-\u001f]/g, '_').replace(/[. ]+$/g, '').slice(0, 150) || 'video';
}

async function sendSubtitle(req, res, url, info) {
  const { lang, ext } = req.body || {};
  const track = info._subtitleTracks.find(item => item.lang === lang && item.ext === ext);
  if (!track) return res.status(400).json({ error: '所选字幕格式不可用，请重新读取视频信息。' });
  let subtitleUrl;
  try { subtitleUrl = new URL(track.url); } catch (_) { return res.status(422).json({ error: '字幕地址无效。' }); }
  const subtitleHost = subtitleUrl.hostname.toLowerCase().replace(/\.$/, '');
  if (subtitleUrl.protocol !== 'https:' || !ALLOWED_SUBTITLE_HOSTS.some(domain => subtitleHost === domain || subtitleHost.endsWith(`.${domain}`))) {
    return res.status(422).json({ error: '字幕地址无效。' });
  }
  const referrer = new URL(url).origin + '/';
  try {
    const response = await axios.get(subtitleUrl.toString(), {
      responseType: 'stream', timeout: 30000, maxRedirects: 0,
      maxContentLength: MAX_FILE_BYTES,
      headers: { Referer: referrer, 'User-Agent': 'Mozilla/5.0' },
      validateStatus: status => status >= 200 && status < 300,
    });
    const filename = `${cleanFilename(info.title)}.${ext}`;
    res.setHeader('Content-Type', 'application/octet-stream');
    res.setHeader('Content-Disposition', `attachment; filename="${filename.replace(/"/g, '')}"; filename*=UTF-8''${encodeURIComponent(filename)}`);
    let bytes = 0;
    response.data.on('data', chunk => {
      bytes += chunk.length;
      if (bytes > MAX_FILE_BYTES) response.data.destroy(new Error('subtitle too large'));
    });
    response.data.on('error', () => { if (!res.headersSent) res.status(502).json({ error: '字幕下载失败。' }); else res.destroy(); });
    response.data.pipe(res);
  } catch (_) {
    if (!res.headersSent) res.status(502).json({ error: '无法获取所选字幕。' });
  }
}

router.use(authenticate);
router.post('/info', userLimiter(30), asyncHandler(async (req, res) => {
  const url = validateMediaUrl(req.body?.url);
  if (!url) return res.status(400).json({ error: '请输入 YouTube 或哔哩哔哩的视频链接。' });
  try {
    const info = await extractInfo(url);
    delete info._subtitleTracks;
    res.json(info);
  } catch (error) {
    logger.warn(`[media-download] info extraction failed: ${String(error.message || error).slice(-1200)}`);
    res.status(422).json({ error: /尚未安装 yt-dlp|PM2 的运行环境/.test(error.message) ? error.message : userFacingExtractorError(error) });
  }
}));

router.post('/', userLimiter(10), asyncHandler(async (req, res) => {
  const url = validateMediaUrl(req.body?.url);
  const kind = req.body?.kind;
  if (!url) return res.status(400).json({ error: '请输入 YouTube 或哔哩哔哩的视频链接。' });
  if (!['video', 'audio', 'subtitle'].includes(kind)) return res.status(400).json({ error: '请选择下载内容。' });
  let info;
  try { info = await extractInfo(url); } catch (error) {
    logger.warn(`[media-download] download extraction failed: ${String(error.message || error).slice(-1200)}`);
    return res.status(422).json({ error: userFacingExtractorError(error) });
  }
  if (kind === 'subtitle') return sendSubtitle(req, res, url, info);
  if (activeDownloads >= MAX_ACTIVE_DOWNLOADS) return res.status(429).json({ error: '当前下载任务较多，请稍后重试。' });

  const selectedId = String(req.body?.formatId || '');
  const choices = kind === 'video' ? info.videos : info.audios;
  const selected = choices.find(item => item.id === selectedId);
  if (!selected) return res.status(400).json({ error: '所选媒体格式不可用，请重新读取视频信息。' });

  const extension = selected.ext.replace(/[^a-zA-Z0-9]/g, '').slice(0, 8) || (kind === 'video' ? 'mp4' : 'm4a');
  const filename = `${cleanFilename(info.title)}.${extension}`;
  const args = ['--ignore-config', ...ytDlpRuntimeArgs(), ...ytDlpCookieArgs(), '--no-playlist', '--no-warnings', '--quiet', '--format', selected.id, '--output', '-', url];
  let child;
  try {
    child = await spawnYtDlp(args);
  } catch (error) {
    return res.status(503).json({ error: error.message });
  }
  activeDownloads += 1;
  let finished = false;
  let bytes = 0;
  let stderr = '';
  let timedOut = false;
  const timer = setTimeout(() => { timedOut = true; child.kill('SIGKILL'); }, DOWNLOAD_TIMEOUT_MS);
  const release = () => {
    if (finished) return;
    finished = true;
    clearTimeout(timer);
    activeDownloads = Math.max(0, activeDownloads - 1);
  };

  child.stderr.on('data', chunk => { stderr = (stderr + chunk.toString()).slice(-3000); });
  child.stdout.on('data', chunk => {
    bytes += chunk.length;
    if (bytes > MAX_FILE_BYTES) child.kill('SIGKILL');
  });
  child.on('error', error => {
    release();
    if (!res.headersSent) res.status(503).json({ error: error.code === 'ENOENT' ? '服务器尚未安装 yt-dlp。' : '下载服务暂时不可用。' });
  });
  child.on('close', code => {
    release();
    if (bytes > MAX_FILE_BYTES) {
      if (!res.headersSent) res.status(413).json({ error: '视频文件超过 500 MB 限制。' });
      else res.destroy();
    } else if (code !== 0) {
      if (!res.headersSent) res.status(422).json({ error: timedOut ? '下载超时，请尝试较短的视频。' : '下载失败，请稍后重试。' });
      else res.destroy(new Error(stderr || 'media download failed'));
    } else if (!res.writableEnded) res.end();
  });

  res.setHeader('Content-Type', 'application/octet-stream');
  res.setHeader('Content-Disposition', `attachment; filename="${filename.replace(/"/g, '')}"; filename*=UTF-8''${encodeURIComponent(filename)}`);
  child.stdout.pipe(res, { end: false });
  req.on('aborted', () => child.kill('SIGTERM'));
  res.on('close', () => { if (!res.writableEnded) child.kill('SIGTERM'); });
}));

module.exports = router;
