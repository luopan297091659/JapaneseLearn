# 视频 URL 下载工具部署说明

官网工具箱中的视频 URL 下载由 Node 后端调用 `yt-dlp` 完成。YouTube 还需要 JavaScript runtime 和 challenge 脚本组件。后端运行于 Node.js 22 或更新版本时会自动把该 Node runtime 传给 yt-dlp；也可安装 Deno 2.3+ 并配置路径。媒体字节从 yt-dlp 的标准输出直接流式传给浏览器，服务端不创建或保存媒体文件；文件由浏览器保存到用户设备。

## Linux 服务器

```sh
python3.11 -m pip install --user -U "yt-dlp[default]"
```

`default` 依赖组会安装 yt-dlp 的 YouTube challenge 脚本组件。YouTube 完整解析还需要 Deno 2.3 或更高版本；按 [yt-dlp EJS 指南](https://github.com/yt-dlp/yt-dlp/wiki/EJS) 安装，并确保 Deno 对 PM2 用户可执行。

确保 yt-dlp 安装目录在 PM2 进程的 `PATH` 中。如果不在 `PATH`，在后端环境中设置：

```env
YT_DLP_BIN=/home/<user>/.local/bin/yt-dlp
YT_DLP_PYTHON=/usr/bin/python3
# 可选：若不用后端自带的 Node runtime，设置 Deno 或 Node 的完整路径
YT_DLP_DENO_BIN=/home/<user>/.deno/bin/deno
# YT_DLP_NODE_BIN=/root/.nvm/versions/node/v24.21.0/bin/node
# 可选：YouTube 要求登录验证时，设置 Netscape 格式 cookies 文件路径
# YT_DLP_COOKIES=/etc/japanese-learn/youtube-cookies.txt
MEDIA_DOWNLOAD_CONCURRENCY=2
```

`YT_DLP_BIN` 可以不设置，前提是 `yt-dlp` 已在 `PATH` 中。若 yt-dlp 是 Python 模块，设置 `YT_DLP_PYTHON` 为安装该模块的 Python 解释器完整路径，例如 `/usr/bin/python3.11`；后端会以 `python3 -m yt_dlp` 调用。Node.js 22+ 会默认作为 YouTube runtime；如需指定其他 Node 路径，设置 `YT_DLP_NODE_BIN`。也可通过 `YT_DLP_DENO_BIN` 指定 Deno 路径。更新组件后重启后端进程。

若 YouTube 返回“Sign in to confirm you're not a bot”，可按 yt-dlp 官方说明导出 Netscape 格式 cookies 文件，并通过 `YT_DLP_COOKIES` 指定其服务器路径。将文件放在应用专用目录、限制读取权限（例如 `chmod 600`），不要提交到代码仓库或发送到聊天中。YouTube 登录 cookies 属于敏感凭据，官方也提醒使用账号 cookies 可能导致账号被临时或永久封禁；仅在确有需要时使用，并考虑专用账号。[Cookies 使用说明](https://github.com/yt-dlp/yt-dlp/wiki/FAQ#how-do-i-pass-cookies-to-yt-dlp) [YouTube 导出注意事项](https://github.com/yt-dlp/yt-dlp/wiki/Extractors#exporting-youtube-cookies)

若在终端运行 `which yt-dlp` 能找到程序，但官网仍提示找不到，通常是 PM2 启动环境不同。可以先临时更新当前进程环境：

```sh
export PATH="/home/<user>/.local/bin:$PATH"
pm2 restart japanese-learn --update-env
```

将 `PATH` 加入 PM2 启动配置后可跨服务器重启保留；也可在该应用的 PM2 `env` 配置中直接设置 `YT_DLP_BIN` 为 `which yt-dlp` 输出的完整路径，或设置 `YT_DLP_PYTHON` 为 `which python3` 输出的完整路径。代码会依次检查显式路径、PM2 用户的 `~/.local/bin/yt-dlp`、`PATH` 中的命令和 Python 模块。

## 行为限制

- 需要登录；每个账号每 15 分钟最多发起 10 次下载，读取格式信息最多 30 次。
- 同时处理最多 2 个视频或音频任务；单个媒体文件最大 500 MB，任务最长 10 分钟。
- 只接受 HTTPS 的 YouTube、短链接 `youtu.be`、Bilibili 和 `b23.tv` 视频 URL，不处理播放列表。
- 视频、音频流格式和字幕语言/格式由视频实际提供内容决定；音频下载保留平台原始格式。
- 服务端仅转发媒体流，不在磁盘或临时目录保存下载内容。
- 访问受限、直播、超过大小限制或平台无法解析的视频会返回错误提示。
