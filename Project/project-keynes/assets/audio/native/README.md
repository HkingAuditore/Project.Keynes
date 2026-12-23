# Web 音频

由本地 FMOD 无损音频源离线转换为 Vorbis，运行时由 `native_audio_backend.gd` 播放。
11 个时代均使用 Music_v5 的三个探索片段、繁荣/紧张/战争曲目以及相邻时代过渡曲。
UI_v4、SFX_v4 和 Ambience_v4 提供界面反馈、游戏事件和随镜头权重变化的环境循环。
Web 使用原生全混音，情绪状态通过切换曲目实现，FMOD 的量化交叉过渡由桌面和移动端负责。

`python tools/audio/build_web_audio.py` 从 `Audio/ProjectKeynes/Assets/` 的 WAV 和清单重新生成完整资源。
依赖 PATH 中的 ffmpeg 或 `imageio-ffmpeg`。音乐输出为 32 kHz、64 kbps 的 Vorbis，音效为 quality 7。
生成的 OGG 与 `.import` 一同纳入版本库，普通 Web 构建无需安装音频编码工具。
Web 导出将每个时代的音乐及过渡曲分别打入可按需加载的 PCK。

验证：`PK_AUDIO_FORCE_NATIVE=1` 下运行 `res://tests/audio/native_audio_smoke_test.tscn`，
构建后使用 `python tools/verify_web_audio.py --url http://127.0.0.1:8060/ProjectKeynes.html` 检查浏览器实际音频输出。
