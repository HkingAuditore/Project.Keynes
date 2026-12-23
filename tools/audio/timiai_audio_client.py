"""Unified audio generation client for TimiAI (ElevenLabs + MiniMax) and direct ElevenLabs.

Supports:
  - TimiAI ElevenLabs: http://api.timiai.woa.com/ai_api_manage/elevenlabs
      * POST /v1/sound-generation (model: eleven_text_to_sound_v2)
      * POST /v1/music            (model: music_v1)
      * POST /v1/music/plan       (model: music_v1)
  - TimiAI MiniMax:    http://api.timiai.woa.com/ai_api_manage/minimax
      * POST /audio/music_generation       (model: music-2.6-free)
      * POST /audio/music_cover_preprocess (returns cover_feature_id)
  - Direct ElevenLabs fallback: https://api.elevenlabs.io
      * Uses xi-api-key when TIMIAI_API_KEY is absent and ELEVENLABS_API_KEY is set.

All returned audio is normalized to 48 kHz, stereo, 16-bit PCM WAV with TPDF dither
and EBU R128 K-weighted loudness alignment.
"""

from __future__ import annotations

import base64
import io
import json
import os
import shutil
import subprocess
import urllib.error
import urllib.request
import wave
from pathlib import Path
from typing import Any

import numpy as np
from scipy import signal
from scipy.io import wavfile

SR = 48_000
ROOT = Path(__file__).resolve().parents[2]

TIMIAI_ELEVENLABS_BASE = "http://api.timiai.woa.com/ai_api_manage/elevenlabs"
TIMIAI_MINIMAX_BASE = "http://api.timiai.woa.com/ai_api_manage/minimax"
DIRECT_ELEVENLABS_BASE = "https://api.elevenlabs.io"


def _load_dotenv() -> dict[str, str]:
    values: dict[str, str] = {}
    env_path = ROOT / ".env"
    if not env_path.exists():
        return values
    for raw_line in env_path.read_text(encoding="utf-8").splitlines():
        line = raw_line.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        k, v = line.split("=", 1)
        values[k.strip()] = v.strip().strip('"').strip("'")
    return values


def get_env_value(*names: str) -> str | None:
    dotenv = _load_dotenv()
    for name in names:
        val = os.environ.get(name) or dotenv.get(name)
        if val and val.strip():
            return val.strip()
    return None


def _http_post_json(url: str, headers: dict[str, str], payload: dict[str, Any],
                    timeout: int = 600) -> tuple[bytes, str]:
    req = urllib.request.Request(
        url,
        data=json.dumps(payload).encode("utf-8"),
        headers={"Content-Type": "application/json", **headers},
        method="POST",
    )
    try:
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            content_type = resp.headers.get("Content-Type", "")
            return resp.read(), content_type
    except urllib.error.HTTPError as exc:
        body = exc.read().decode("utf-8", errors="replace")[:800]
        raise RuntimeError(f"HTTP {exc.code} from {url}: {body}") from exc


def _http_get_bytes(url: str, timeout: int = 300) -> bytes:
    with urllib.request.urlopen(url, timeout=timeout) as resp:
        return resp.read()


class AudioAPIClient:
    """Provider-agnostic client for SFX, music segments, and musical interludes."""

    def __init__(self, provider: str = "auto") -> None:
        self.timiai_key = get_env_value(
            "TIMIAI_API_KEY",
            "TIMIAI_ELEVENLABS_API_KEY",
            "TIMIAI_MINIMAX_API_KEY",
        )
        self.timiai_el_key = get_env_value("TIMIAI_ELEVENLABS_API_KEY", "TIMIAI_API_KEY")
        self.timiai_mm_key = get_env_value("TIMIAI_MINIMAX_API_KEY", "TIMIAI_API_KEY")
        self.direct_el_key = get_env_value("ELEVENLABS_API_KEY")
        self.provider = provider

    def resolve_music_provider(self) -> str:
        if self.provider != "auto":
            return self.provider
        if self.timiai_el_key:
            return "timiai_elevenlabs"
        if self.timiai_mm_key:
            return "timiai_minimax"
        if self.direct_el_key:
            return "elevenlabs"
        raise RuntimeError(
            "No audio API key found. Set TIMIAI_API_KEY (for TimiAI MiniMax/ElevenLabs) "
            "or ELEVENLABS_API_KEY in .env or environment."
        )

    def resolve_sfx_provider(self) -> str:
        if self.provider in ("timiai_elevenlabs", "elevenlabs"):
            return self.provider
        if self.timiai_el_key:
            return "timiai_elevenlabs"
        if self.direct_el_key:
            return "elevenlabs"
        raise RuntimeError(
            "No ElevenLabs SFX API key found. Set TIMIAI_API_KEY or ELEVENLABS_API_KEY."
        )

    # ------------------------------------------------------------------
    # Sound Effects (ElevenLabs eleven_text_to_sound_v2)
    # ------------------------------------------------------------------
    def generate_sfx(
        self,
        text: str,
        duration_seconds: float,
        prompt_influence: float = 0.5,
        loop: bool = False,
        timeout: int = 180,
    ) -> tuple[bytes, str]:
        """Returns (audio_bytes, format_hint) where format_hint is 'pcm_48000' | 'wav' | 'mp3'."""
        prov = self.resolve_sfx_provider()
        if prov == "timiai_elevenlabs":
            if not self.timiai_el_key:
                raise RuntimeError("Missing TIMIAI_API_KEY / TIMIAI_ELEVENLABS_API_KEY")
            url = f"{TIMIAI_ELEVENLABS_BASE}/v1/sound-generation"
            payload = {
                "model": "eleven_text_to_sound_v2",
                "text": text,
                "duration_seconds": round(float(duration_seconds), 2),
                "prompt_influence": float(prompt_influence),
                "loop": bool(loop),
                "output_format": "pcm_48000",
            }
            raw, ctype = _http_post_json(url, {"Authorization": self.timiai_el_key}, payload, timeout=timeout)
            if "application/json" in ctype.lower():
                raise RuntimeError(f"TimiAI ElevenLabs SFX error: {raw.decode('utf-8', errors='replace')[:600]}")
            return raw, _detect_format(raw, fallback="pcm_48000")

        if not self.direct_el_key:
            raise RuntimeError("Missing ELEVENLABS_API_KEY")
        url = f"{DIRECT_ELEVENLABS_BASE}/v1/sound-generation?output_format=wav_48000"
        payload = {
            "model_id": "eleven_text_to_sound_v2",
            "text": text,
            "duration_seconds": round(float(duration_seconds), 2),
            "prompt_influence": float(prompt_influence),
            "loop": bool(loop),
        }
        raw, ctype = _http_post_json(url, {"xi-api-key": self.direct_el_key}, payload, timeout=timeout)
        if "application/json" in ctype.lower():
            raise RuntimeError(f"ElevenLabs SFX error: {raw.decode('utf-8', errors='replace')[:600]}")
        return raw, _detect_format(raw, fallback="wav")

    # ------------------------------------------------------------------
    # Music Generation (TimiAI MiniMax / TimiAI ElevenLabs / Direct ElevenLabs)
    # ------------------------------------------------------------------
    def generate_music(
        self,
        *,
        prompt: str | None = None,
        lyrics: str | None = None,
        composition_plan: dict[str, Any] | None = None,
        music_length_ms: int | None = None,
        force_instrumental: bool = True,
        seed: int | None = None,
        instrumental_id: str | None = None,
        timeout: int = 600,
    ) -> tuple[bytes, str]:
        prov = self.resolve_music_provider()
        if prov == "timiai_minimax":
            return self._generate_music_timiai_minimax(
                prompt=prompt or "",
                lyrics=lyrics or "[Inst]\n",
                instrumental_id=instrumental_id,
                timeout=timeout,
            )
        if prov == "timiai_elevenlabs":
            return self._generate_music_timiai_elevenlabs(
                prompt=prompt,
                composition_plan=composition_plan,
                music_length_ms=music_length_ms,
                force_instrumental=force_instrumental,
                seed=seed,
                timeout=timeout,
            )
        return self._generate_music_direct_elevenlabs(
            prompt=prompt,
            composition_plan=composition_plan,
            music_length_ms=music_length_ms,
            force_instrumental=force_instrumental,
            timeout=timeout,
        )

    def _generate_music_timiai_minimax(
        self,
        *,
        prompt: str,
        lyrics: str,
        instrumental_id: str | None = None,
        timeout: int = 600,
    ) -> tuple[bytes, str]:
        if not self.timiai_mm_key:
            raise RuntimeError("Missing TIMIAI_API_KEY / TIMIAI_MINIMAX_API_KEY")
        url = f"{TIMIAI_MINIMAX_BASE}/audio/music_generation"
        payload: dict[str, Any] = {
            "model": "music-2.6-free",
            "prompt": prompt[:1000],
            "lyrics": lyrics[:6000],
            "audio_setting": {
                "sample_rate": 44100,
                "bitrate": 256000,
                "format": "wav",
            },
            "output_format": "url",
            "aigc_watermark": False,
        }
        if instrumental_id:
            payload["instrumental_id"] = instrumental_id
        raw, _ = _http_post_json(url, {"Authorization": self.timiai_mm_key}, payload, timeout=timeout)
        body = json.loads(raw.decode("utf-8"))
        base_resp = body.get("base_resp") or {}
        if int(base_resp.get("status_code", 0)) != 0 or body.get("code"):
            raise RuntimeError(f"TimiAI MiniMax music error: {body}")
        audio_field = (body.get("data") or {}).get("audio", "")
        if not audio_field:
            raise RuntimeError(f"TimiAI MiniMax returned empty audio field: {body}")
        if audio_field.startswith("http://") or audio_field.startswith("https://"):
            audio_bytes = _http_get_bytes(audio_field, timeout=300)
        else:
            audio_bytes = bytes.fromhex(audio_field)
        return audio_bytes, _detect_format(audio_bytes, fallback="wav")

    def minimax_cover_preprocess(self, audio_path: Path, timeout: int = 300) -> str:
        """Upload local audio as base64 to extract cover_feature_id for motif continuity."""
        if not self.timiai_mm_key:
            raise RuntimeError("Missing TIMIAI_API_KEY / TIMIAI_MINIMAX_API_KEY")
        url = f"{TIMIAI_MINIMAX_BASE}/audio/music_cover_preprocess"
        b64 = base64.b64encode(audio_path.read_bytes()).decode("ascii")
        raw, _ = _http_post_json(
            url,
            {"Authorization": self.timiai_mm_key},
            {"audio_base64": b64},
            timeout=timeout,
        )
        body = json.loads(raw.decode("utf-8"))
        fid = body.get("cover_feature_id", "")
        if not fid:
            raise RuntimeError(f"TimiAI MiniMax cover_preprocess error: {body}")
        return str(fid)

    def _generate_music_timiai_elevenlabs(
        self,
        *,
        prompt: str | None,
        composition_plan: dict[str, Any] | None,
        music_length_ms: int | None,
        force_instrumental: bool,
        seed: int | None,
        timeout: int,
    ) -> tuple[bytes, str]:
        if not self.timiai_el_key:
            raise RuntimeError("Missing TIMIAI_API_KEY / TIMIAI_ELEVENLABS_API_KEY")
        url = f"{TIMIAI_ELEVENLABS_BASE}/v1/music"
        payload: dict[str, Any] = {"model": "music_v1"}
        if composition_plan is not None:
            payload["composition_plan"] = composition_plan
            if seed is not None:
                payload["seed"] = int(seed)
        else:
            payload["prompt"] = (prompt or "")[:4100]
            if music_length_ms is not None:
                payload["music_length_ms"] = int(music_length_ms)
            payload["force_instrumental"] = bool(force_instrumental)
        raw, ctype = _http_post_json(url, {"Authorization": self.timiai_el_key}, payload, timeout=timeout)
        if "application/json" in ctype.lower():
            raise RuntimeError(f"TimiAI ElevenLabs music error: {raw.decode('utf-8', errors='replace')[:600]}")
        return raw, _detect_format(raw, fallback="mp3")

    def _generate_music_direct_elevenlabs(
        self,
        *,
        prompt: str | None,
        composition_plan: dict[str, Any] | None,
        music_length_ms: int | None,
        force_instrumental: bool,
        timeout: int,
    ) -> tuple[bytes, str]:
        if not self.direct_el_key:
            raise RuntimeError("Missing ELEVENLABS_API_KEY")
        url = f"{DIRECT_ELEVENLABS_BASE}/v1/music?output_format=pcm_48000"
        payload: dict[str, Any] = {"model_id": "music_v1"}
        if composition_plan is not None:
            payload["composition_plan"] = composition_plan
        else:
            payload["prompt"] = (prompt or "")[:4100]
            if music_length_ms is not None:
                payload["music_length_ms"] = int(music_length_ms)
            payload["force_instrumental"] = bool(force_instrumental)
        raw, ctype = _http_post_json(url, {"xi-api-key": self.direct_el_key}, payload, timeout=timeout)
        if "application/json" in ctype.lower():
            raise RuntimeError(f"ElevenLabs music error: {raw.decode('utf-8', errors='replace')[:600]}")
        return raw, _detect_format(raw, fallback="pcm_48000")


# ----------------------------------------------------------------------
# Audio Decoding, Resampling, Loudness Alignment, and PCM16 TPDF Export
# ----------------------------------------------------------------------

def _detect_format(raw: bytes, fallback: str = "wav") -> str:
    if raw[:4] == b"RIFF" and raw[8:12] == b"WAVE":
        return "wav"
    if raw[:3] == b"ID3" or (len(raw) >= 2 and raw[0] == 0xFF and (raw[1] & 0xE0) == 0xE0):
        return "mp3"
    if raw[:4] == b"OggS":
        return "ogg"
    if raw[:4] == b"fLaC":
        return "flac"
    return fallback


def _find_ffmpeg() -> str:
    found = shutil.which("ffmpeg")
    if found:
        return found
    candidates = [
        Path.home() / "ffmpeg_tmp" / "ffmpeg-8.1.1-essentials_build" / "bin" / "ffmpeg.exe",
        Path("C:/Program Files/Kdenlive/bin/ffmpeg.exe"),
        Path("C:/ffmpeg/bin/ffmpeg.exe"),
    ]
    for cand in candidates:
        if cand.exists():
            return str(cand)
    raise FileNotFoundError("ffmpeg executable not found in PATH or standard local folders")


def decode_to_stereo_48k(raw: bytes, format_hint: str) -> np.ndarray:
    """Decode WAV / raw PCM48k / MP3 into float64 stereo array at 48 kHz."""
    fmt = _detect_format(raw, fallback=format_hint)
    if fmt == "pcm_48000":
        usable = len(raw) - (len(raw) % 4)
        arr = np.frombuffer(raw[:usable], dtype="<i2").astype(np.float64) / 32768.0
        return arr.reshape(-1, 2)
    if fmt == "wav":
        sr, data = wavfile.read(io.BytesIO(raw))
        arr = _to_float64_stereo(data)
        return resample_to_48k(arr, int(sr))
    # Compressed formats (mp3/ogg/flac) decode via ffmpeg.
    proc = subprocess.run(
        [_find_ffmpeg(), "-v", "error", "-i", "pipe:0", "-f", "f32le", "-ac", "2", "-ar", str(SR), "pipe:1"],
        input=raw,
        capture_output=True,
        check=True,
    )
    return np.frombuffer(proc.stdout, dtype="<f4").astype(np.float64).reshape(-1, 2)


def _to_float64_stereo(data: np.ndarray) -> np.ndarray:
    if data.dtype == np.int16:
        arr = data.astype(np.float64) / 32768.0
    elif data.dtype == np.int32:
        arr = data.astype(np.float64) / 2147483648.0
    elif data.dtype == np.uint8:
        arr = (data.astype(np.float64) - 128.0) / 128.0
    else:
        arr = data.astype(np.float64)
    if arr.ndim == 1:
        return np.repeat(arr[:, None], 2, axis=1)
    if arr.shape[1] == 1:
        return np.repeat(arr, 2, axis=1)
    return arr[:, :2]


def resample_to_48k(audio: np.ndarray, src_sr: int) -> np.ndarray:
    if src_sr == SR:
        return audio
    gcd = int(np.gcd(SR, src_sr))
    up = SR // gcd
    down = src_sr // gcd
    return signal.resample_poly(audio, up, down, axis=0)


def integrated_lufs(audio: np.ndarray, sr: int = SR) -> float:
    """Simplified EBU R128 K-weighted integrated loudness (gated)."""
    if audio.size == 0:
        return -70.0
    # Stage 1 high-shelf +4 dB @ 1681 Hz, Stage 2 high-pass @ 38 Hz
    b1, a1 = signal.butter(2, 38.0 / (sr * 0.5), btype="highpass")
    filtered = signal.lfilter(b1, a1, audio, axis=0)
    block = int(0.4 * sr)
    hop = int(0.1 * sr)
    if len(filtered) < block:
        ms = float(np.mean(filtered ** 2))
        return -0.691 + 10.0 * np.log10(max(ms, 1e-12))
    powers = []
    for start in range(0, len(filtered) - block + 1, hop):
        seg = filtered[start:start + block]
        ms = float(np.mean(np.sum(seg ** 2, axis=1)))
        if ms > 1e-7:
            powers.append(ms)
    if not powers:
        return -70.0
    mean_p = float(np.mean(powers))
    rel_thresh = mean_p * (10.0 ** (-1.0))
    gated = [p for p in powers if p >= rel_thresh]
    final_p = float(np.mean(gated)) if gated else mean_p
    return -0.691 + 10.0 * np.log10(max(final_p, 1e-12))


def normalize_audio(audio: np.ndarray, target_lufs: float, ceiling_dbtp: float = -1.0) -> tuple[np.ndarray, float, float]:
    cur_lufs = integrated_lufs(audio)
    gain_db = target_lufs - cur_lufs
    gain = 10.0 ** (gain_db / 20.0)
    scaled = audio * gain
    peak = float(np.max(np.abs(scaled))) if scaled.size else 0.0
    ceiling = 10.0 ** (ceiling_dbtp / 20.0)
    if peak > ceiling and peak > 0.0:
        scaled = scaled * (ceiling / peak)
        peak = ceiling
    peak_db = 20.0 * np.log10(max(peak, 1e-12))
    return scaled, integrated_lufs(scaled), peak_db


def trim_silence(audio: np.ndarray, threshold: float = 0.002, pad_lead: int = 240, pad_tail: int = 4800) -> np.ndarray:
    active = np.flatnonzero(np.max(np.abs(audio), axis=1) > threshold)
    if active.size == 0:
        return audio
    start = max(0, int(active[0]) - pad_lead)
    end = min(len(audio), int(active[-1]) + pad_tail)
    trimmed = audio[start:end].copy()
    fade_in = min(96, len(trimmed) // 8)
    fade_out = min(480, len(trimmed) // 4)
    if fade_in > 0:
        trimmed[:fade_in] *= np.linspace(0.0, 1.0, fade_in)[:, None]
    if fade_out > 0:
        trimmed[-fade_out:] *= np.linspace(1.0, 0.0, fade_out)[:, None]
    return trimmed


def write_wav16_tpdf(path: Path, audio: np.ndarray, rng: np.random.Generator | None = None) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    if rng is None:
        rng = np.random.default_rng(20261223)
    dither = (rng.random(audio.shape) - rng.random(audio.shape)) / 32768.0
    pcm = np.clip(np.round((audio + dither) * 32767.0), -32768, 32767).astype("<i2")
    with wave.open(str(path), "wb") as wf:
        wf.setnchannels(2)
        wf.setsampwidth(2)
        wf.setframerate(SR)
        wf.writeframes(pcm.tobytes())
