"""Generate v5 Civilization-style multi-track era playlists + independent situation scores.

Architecture:
  - Each era has a cohesive musical identity & key family, with:
      * 3 full-length regional Explore tracks (different world instrumentations & optional
        ethereal wordless vocalize/chanting) that flow smoothly as an era playlist (~7.5 min).
      * 3 independent full-length situation tracks (Prosperity, Tension, War).
      * 1 matching key-modulated Era Transition fanfare (10s) for seamless handoff.
  - Pure `prompt` mode on ElevenLabs `music_v1` so every track gets full, natural orchestral
    mastering at -14.5 LUFS (-1.0 dBTP).

Usage:
  python tools/audio/generate_era_playlist_v5.py --eras agrarian
"""

from __future__ import annotations

import argparse
import hashlib
import json
from pathlib import Path

import numpy as np

from timiai_audio_client import (
    AudioAPIClient,
    ROOT,
    SR,
    decode_to_stereo_48k,
    normalize_audio,
    write_wav16_tpdf,
)

OUT_ROOT = ROOT / "Audio" / "ProjectKeynes" / "Assets" / "Music_v5"
CACHE_ROOT = ROOT / "tmp" / "music_v5_playlist_cache"

MUSIC_TARGET_LUFS = -14.5
TRANSITION_TARGET_LUFS = -14.0

ERA_PLAYLISTS: dict[str, dict] = {
    "stone": {
        "folder": "StoneAge",
        "bank": "Music_stone",
        "bpm": 72,
        "key": "D Dorian / D Minor",
        "explore_tracks": [
            {
                "id": "explore_steppe_flute",
                "label": "荒原晨曦 · 骨笛陶埙与空灵女声哼唱",
                "duration_ms": 150000,
                "instrumental": False,
                "prompt": (
                    "Grand historical strategy game ancient stone age soundtrack, Eurasian steppe dawn, 72 BPM, 4/4, "
                    "key of D Dorian. Recorded in a spacious natural acoustic hall. Haunting solo low wooden bone flute and "
                    "clay ocarina, warm sustained solo cello drone, delicate open-fifth plucked gut strings, and distant "
                    "ethereal wordless solo female humming floating over the wilderness. Generous silence and breathing room, "
                    "timeless, poetic, mature AAA game score. Wordless humming only, strictly no lyrics, no spoken words, "
                    "no modern drums, no synthesizers."
                ),
            },
            {
                "id": "explore_savanna_kora",
                "label": "原野迁徙 · 拇指琴羊皮鼓与原始木管",
                "duration_ms": 150000,
                "instrumental": True,
                "prompt": (
                    "Grand historical strategy game ancient era soundtrack, African savanna nomadic wandering, 74 BPM, 4/4, "
                    "key of D Dorian. Warm organic acoustic recording in a resonant studio space. Delicate kalimba thumb piano "
                    "ostinato, earthy soft talking drum and hide frame-drum heartbeat, expressive wooden flute, and warm "
                    "low bowed cello counterpoint. Spacious, grounded, hypnotic, dignified AAA cinema score. "
                    "Purely instrumental, no vocals, no electronic beats, no synthesizers."
                ),
            },
            {
                "id": "explore_northern_hearth",
                "label": "岩洞先民 · 石磬骨角与苍茫男声吟唱",
                "duration_ms": 150000,
                "instrumental": False,
                "prompt": (
                    "Grand historical strategy game prehistoric soundtrack, ancient northern hearth and megaliths, 70 BPM, 4/4, "
                    "key of D Dorian. Spacious resonant acoustic recording. Soft stone chimes, deep sustained cello drone, "
                    "gentle wooden harp plucks, subtle distant bone horn, and soulful low wordless male ancestral chant humming "
                    "bringing sacred prehistoric awe. Contemplative, solemn, cinematic AAA game score. "
                    "Wordless chant only, strictly no lyrics, no words, no modern percussion."
                ),
            },
        ],
        "situation_tracks": [
            {
                "id": "state_prosperity",
                "state": 1,
                "name": "Prosperity",
                "label": "氏族丰年 · 悠扬木笛温暖竖琴与氏族篝火吟唱",
                "duration_ms": 135000,
                "instrumental": False,
                "prompt": (
                    "Warm soulful prehistoric folk soundtrack for a historical strategy game, thriving clan hearth "
                    "and peaceful harvest evening by the fire, 78 BPM, 4/4, luminous warm D Dorian. Intimate grounded "
                    "acoustic ensemble led by a clear, lyrical, singing solo wooden flute melody and warm heartfelt "
                    "wordless tribal vocalize and soft group humming, supported by warm plucked acoustic kora harp "
                    "chords, gentle expressive solo cello warmth, and a soft steady stretched-hide hand drum pulse. "
                    "Earthy, heartfelt, dignified, restrained comfortable dynamics. Wordless vocalize and soft humming "
                    "only, strictly no lyrics, no marimba, no xylophone, no tropical shaker, no symphony orchestra, no brass."
                ),
            },
            {
                "id": "state_tension",
                "state": 2,
                "name": "Tension",
                "label": "寒冬警觉 · 低沉木号与稀疏皮鼓留白",
                "duration_ms": 120000,
                "instrumental": True,
                "prompt": (
                    "Sparse restrained prehistoric suspense music for a strategy game, cold winter watch in the wild, "
                    "68 BPM, 4/4, dark D minor. Minimal dry organic soundscape: deep low didgeridoo and wooden horn drone, "
                    "very sparse muted hide frame-drum heartbeat, lonely halting solo bone flute phrases, subtle stone clicks, "
                    "lots of quiet space and stillness. Quiet, eerie, grounded. Strictly no orchestra, no symphony strings, "
                    "no brass, no choir, no synths, purely instrumental."
                ),
            },
            {
                "id": "state_war",
                "state": 3,
                "name": "War",
                "label": "部族冲突 · 纯原始兽皮战鼓与骨角律动",
                "duration_ms": 135000,
                "instrumental": True,
                "prompt": (
                    "Raw grounded prehistoric tribal battle rhythm for a strategy game, Stone Age clan skirmish, 96 BPM, "
                    "4/4, D minor. Purely primal percussion and wind ensemble: tight interlocking wooden log drums, dry "
                    "stretched-hide war drums, sharp rattle accents, and fierce raw bone horn calls. Focused, punchy, "
                    "moderate controlled dynamics suitable for long strategy gameplay, not bombastic. Strictly no symphony "
                    "orchestra, no strings, no modern brass, no epic choir, no electronic drums, purely instrumental."
                ),
            },
        ],
        "transition": None,
    },
    "agrarian": {
        "folder": "AgrarianAge",
        "bank": "Music_agrarian",
        "bpm": 80,
        "key": "G Major / E Minor",
        "explore_tracks": [
            {
                "id": "explore_east_asia",
                "label": "东亚田园 · 竹笛古筝与空灵女声吟唱",
                "duration_ms": 150000,
                "instrumental": False,
                "prompt": (
                    "Grand historical strategy game soundtrack, classical agrarian era, East Asian pastoral influence, "
                    "80 BPM, 4/4, key of G major and G Mixolydian. Recorded in a lush grand European concert hall. "
                    "Expressive solo bamboo flute (dizi), delicate resonant guzheng zither, warm chamber strings with "
                    "singing legato cello, and ethereal wordless solo female vocalize humming floating gently above the melody. "
                    "Refined contrapuntal harmony, generous breathing space, serene, poetic, deeply emotional AAA game score. "
                    "Wordless atmospheric humming only, strictly no lyrics, no spoken words, no pop drums, no synthesizers."
                ),
            },
            {
                "id": "explore_mediterranean",
                "label": "地中海田园 · 竖琴双簧管与室内弦乐",
                "duration_ms": 150000,
                "instrumental": True,
                "prompt": (
                    "Grand historical strategy game orchestral soundtrack, classical Mediterranean and European pastoral era, "
                    "80 BPM, 4/4, key of G major and G Lydian. Recorded in a spacious concert hall with warm natural acoustics. "
                    "Concert harp, lyrical solo oboe, acoustic classical lute, warm chamber string ensemble with singing cello "
                    "counterpoint and gentle French horn undertones. Rich sus2 and add9 modal harmony, noble, contemplative, "
                    "mature and timeless AAA historical cinema score. Purely instrumental, no vocals, no pop drums, no synths."
                ),
            },
            {
                "id": "explore_river_cradle",
                "label": "大河文明 · 科拉琴乌德琴与苍茫男声吟唱",
                "duration_ms": 150000,
                "instrumental": False,
                "prompt": (
                    "Grand historical strategy game soundtrack, ancient river cradle civilization with West African and "
                    "Near Eastern acoustic colors, 78 BPM, 4/4, key of G major and E Dorian. Recorded in a warm resonant hall. "
                    "Shimmering West African kora harp, expressive oud lute, deep warm bowed cello drone and chamber strings, "
                    "soft earthy hand-drum pulse, and soulful distant wordless male chant vocalize adding ancient dignity. "
                    "Spacious, hypnotic, noble, cinematic AAA game score. Wordless chant only, strictly no lyrics, no words, "
                    "no modern drum kit, no electronic beats."
                ),
            },
        ],
        "situation_tracks": [
            {
                "id": "state_prosperity",
                "state": 1,
                "name": "Prosperity",
                "label": "丰收市集 · 东亚竹笛古筝与轻快田园室内乐",
                "duration_ms": 135000,
                "instrumental": True,
                "prompt": (
                    "Warm intimate ancient agrarian folk chamber music for a strategy game, autumn harvest village market, "
                    "84 BPM, 4/4, sunny G major. Small acoustic ensemble: bright lyrical bamboo flute (dizi), crisp plucked "
                    "guzheng zither and oud lute melodies, gentle waist hand-drum and wooden clapper pulse, warm solo cello "
                    "undercurrent. Grounded, pastoral, cheerful yet restrained and breathable. Strictly no symphony orchestra, "
                    "no brass, no choir, no synths, purely instrumental."
                ),
            },
            {
                "id": "state_tension",
                "state": 2,
                "name": "Tension",
                "label": "旱灾边患 · 孤寂洞箫古琴与稀疏木鼓",
                "duration_ms": 120000,
                "instrumental": True,
                "prompt": (
                    "Sparse restrained ancient agrarian suspense music for a strategy game, looming drought and border "
                    "unrest, 72 BPM, 4/4, austere E minor. Minimal traditional acoustic chamber ensemble: lonely breathy "
                    "vertical bamboo flute (xiao) and clay xun, sparse resonant guqin low plucked notes, distant muted "
                    "frame-drum heartbeat, quiet bowed erhu and cello drone, lots of natural stillness. Quiet, solemn, "
                    "grounded. Strictly no symphony orchestra, no brass, no choir, purely instrumental."
                ),
            },
            {
                "id": "state_war",
                "state": 3,
                "name": "War",
                "label": "青铜古战 · 浑厚大堂鼓琵琶扫弦与苍凉二胡古战阵",
                "duration_ms": 135000,
                "instrumental": True,
                "prompt": (
                    "Rich full-bodied ancient Bronze Age battlefield soundtrack for a historical strategy game, "
                    "intense chariot and infantry campaign, 94 BPM, 4/4, gripping E minor. Recorded in a warm spacious "
                    "hall with full resonant low-end body. Authentic lush East-Asian and ancient acoustic war ensemble: "
                    "deep resonant Chinese dagu war drums with rich booming warmth, driving intense pipa lute strumming "
                    "and low guzheng rhythmic counterpoint, passionate singing erhu and bold expressive bamboo flute "
                    "carrying a dramatic evolving battle melody, supported by a rich full-bodied bowed cello and low "
                    "string harmonic foundation, punctuated by resonant bronze chime bells (bianzhong) and deep bronze "
                    "gong accents. Full, gripping, weighty, deeply musical, never thin or dry. Strictly no static "
                    "continuous horn drone, no Hollywood brass fanfare, no epic choir, purely instrumental."
                ),
            },
        ],
        "transition": {
            "event_name": "era_stone_to_agrarian",
            "file": "transition_stone_to_agrarian.wav",
            "duration_ms": 10000,
            "instrumental": True,
            "prompt": (
                "Short cinematic historical era-advance orchestral fanfare transition, 80 BPM, "
                "modulating cleanly from D Dorian to radiant G major. Recorded in a grand European concert hall. "
                "Warm acoustic strings, solo wooden flute handing off to expressive oboe, concert harp glissando, "
                "noble French horn swell, soft resonant bronze chime. Uplifting, dignified milestone cue "
                "ending on a sustained warm G major chord tail for seamless musical handoff. "
                "Purely instrumental, no vocals, no electronic drums."
            ),
        },
    },
    "kingdom": {
        "folder": "KingdomAge",
        "bank": "Music_kingdom",
        "bpm": 90,
        "key": "C Major / A Minor",
        "explore_tracks": [
            {
                "id": "explore_royal_court",
                "label": "王庭弦歌 · 中世纪竖琴鲁特琴与欧洲古民歌女声",
                "duration_ms": 150000,
                "instrumental": False,
                "prompt": (
                    "Intimate authentic European medieval folk and early court chamber music for a historical strategy game, "
                    "90 BPM, 4/4, luminous C major and A Dorian. Small dry acoustic early-music ensemble: delicate medieval "
                    "harp, plucked acoustic lute, warm bowed viola da gamba, lyrical wooden recorder, gentle soft frame drum, "
                    "and a clear heartfelt European folk-ballad style wordless solo female vocalize carrying a memorable "
                    "chorus melody. Poetic, grounded, restrained, breathable dynamics. Wordless folk vocalize only, "
                    "strictly no lyrics, no modern symphony orchestra, no brass, no French horns, no epic choir, no synths."
                ),
            },
            {
                "id": "explore_eastern_palace",
                "label": "东方宫阙 · 纯东方雅乐编钟琵琶古筝与五声民歌",
                "duration_ms": 150000,
                "instrumental": True,
                "prompt": (
                    "Intimate authentic classical East Asian court and folk chamber music for a historical strategy game, "
                    "Tang and Song dynasty poetic atmosphere, 86 BPM, 4/4, serene C major pentatonic. Pure traditional "
                    "East Asian small acoustic ensemble: clear expressive bamboo flute (dizi) and vertical xiao, crisp "
                    "plucked pipa lute and resonant guzheng zither carrying a memorable traditional East Asian folk-song "
                    "melody, soulful solo erhu, delicate bronze chime bells (bianzhong), and soft wooden percussion. "
                    "Refined, restrained, serene, natural wooden acoustics. Strictly no Western symphony orchestra, "
                    "no orchestral strings, no French horns, no brass, purely instrumental."
                ),
            },
            {
                "id": "explore_silk_road",
                "label": "丝路商旅 · 乌德琴桑图尔奈伊笛与大漠民歌男声",
                "duration_ms": 150000,
                "instrumental": False,
                "prompt": (
                    "Intimate authentic medieval Silk Road and Central Asian folk chamber music for a historical strategy "
                    "game, desert oasis caravan at dusk, 88 BPM, 4/4, evocative A Dorian and C major. Small dry acoustic "
                    "traditional ensemble: expressive oud lute, shimmering hammered Persian santur dulcimer, breathy wooden "
                    "ney flute, light earthy hand-played darbuka and frame drum pulse, and a warm soulful Central Asian "
                    "folk-song style wordless male vocalize carrying a haunting memorable refrain. Sun-baked, intimate, "
                    "authentic, restrained dynamics. Wordless folk vocalize only, strictly no lyrics, no symphony orchestra, "
                    "no cinematic string section, no brass, no synths."
                ),
            },
        ],
        "situation_tracks": [
            {
                "id": "state_prosperity",
                "state": 1,
                "name": "Prosperity",
                "label": "王城集市 · 中世纪鲁特琴竖琴与宫廷舞曲",
                "duration_ms": 135000,
                "instrumental": True,
                "prompt": (
                    "Warm authentic medieval court and guild-town chamber music for a strategy game, flourishing kingdom "
                    "fair, 92 BPM, 4/4, bright C major. Intimate early-music ensemble: nimble acoustic lute, medieval harp, "
                    "lyrical wooden recorder and soft bagpipe drone, gentle frame drum and light tambourine pulse, warm "
                    "viola da gamba. Refined, lively, organic, restrained volume. Strictly no modern symphony orchestra, "
                    "no epic choir, no synths, purely instrumental."
                ),
            },
            {
                "id": "state_tension",
                "state": 2,
                "name": "Tension",
                "label": "宫廷阴谋 · 维奥尔琴低音鲁特与远方钟声",
                "duration_ms": 120000,
                "instrumental": True,
                "prompt": (
                    "Restrained dark medieval court intrigue chamber music for a strategy game, feudal betrayal and "
                    "border conspiracy, 76 BPM, 4/4, somber A minor. Sparse early-music ensemble: moody bowed viola da gamba "
                    "and solo cello, dark slow-plucked bass lute, subtle distant church bell toll, hushed wooden bassoon "
                    "sustains, lots of quiet stone-hall air. Cold, serious, understated suspense. Strictly no Hollywood "
                    "orchestra, no epic percussion, no choir, purely instrumental."
                ),
            },
            {
                "id": "state_war",
                "state": 3,
                "name": "War",
                "label": "铁甲王师 · 中世纪军鼓长号与肃穆行军",
                "duration_ms": 135000,
                "instrumental": True,
                "prompt": (
                    "Grim disciplined medieval feudal war march for a strategy game, armored knights and infantry siege "
                    "campaign, 96 BPM, strict straight 4/4 march, stark A minor. Authentic period-grounded ensemble: dry "
                    "medieval field snare and deep tabor war drums, stern low sackbut trombones and austere hunting horn "
                    "calls, grim bowed low viols and cellos in steady march rhythm. Heavy, serious, stoic, controlled "
                    "moderate dynamics. Strictly no playful bounce, no epic fantasy choir, no Hollywood trailer boom, "
                    "purely instrumental."
                ),
            },
        ],
        "transition": {
            "event_name": "era_agrarian_to_kingdom",
            "file": "transition_agrarian_to_kingdom.wav",
            "duration_ms": 10000,
            "instrumental": True,
            "prompt": (
                "Short majestic royal era-advance orchestral fanfare transition, 90 BPM, "
                "modulating triumphantly from G major to grand C major. Recorded in a grand European concert hall. "
                "Noble French horn chorale, sweeping full strings, baroque-inspired woodwind flourish, "
                "crisp orchestral timpani roll, resonant cathedral chime. Regal, inspiring historical coronation cue "
                "ending on a glowing sustained C major chord tail for seamless musical handoff. "
                "Purely instrumental, no vocals, no modern drums."
            ),
        },
    },
    "empire": {
        "folder": "EmpireAge",
        "bank": "Music_empire",
        "bpm": 96,
        "key": "F Major / D Minor",
        "explore_tracks": [
            {
                "id": "explore_imperial_horizon",
                "label": "帝国疆域 · 古地中海里拉竖琴室内弦乐与民歌女声",
                "duration_ms": 150000,
                "instrumental": False,
                "prompt": (
                    "Poised authentic ancient-empire chamber music for a historical strategy game, sunlit Mediterranean "
                    "classical capital and marble avenues, 92 BPM, 4/4, noble warm F major. Intimate small classical-folk "
                    "ensemble: plucked ancient lyre and concert harp, lyrical solo oboe, warm restrained small chamber "
                    "string quartet (not a large orchestra), soft frame-drum pulse, and a dignified Mediterranean folk-song "
                    "style wordless solo female vocalize carrying a memorable refrain. Refined, timeless, grounded, "
                    "restrained volume. Wordless folk vocalize only, strictly no lyrics, no late-romantic symphony orchestra, "
                    "no French horn choir, no epic trailer sound."
                ),
            },
            {
                "id": "explore_grand_voyage",
                "label": "盛世远航 · 跨洲古商路乌德古筝竹笛与大提琴民歌",
                "duration_ms": 150000,
                "instrumental": True,
                "prompt": (
                    "Intimate cross-continental ancient trade-route chamber music for a historical strategy game, "
                    "connecting Persian, Indian, and East Asian imperial provinces, 92 BPM, 4/4, luminous F major. "
                    "Pure acoustic world-chamber ensemble: expressive oud lute and delicate sitar phrases trading a "
                    "memorable traditional folk-song melody with lyrical bamboo flute (dizi) and plucked guzheng, "
                    "grounded by warm solo singing cello and light hand percussion. Poetic, worldly, restrained natural "
                    "acoustics. Strictly no Western symphony orchestra, no big brass, no epic drums, purely instrumental."
                ),
            },
            {
                "id": "explore_continental_twilight",
                "label": "大陆黄昏 · 独奏大提琴古鲁特木管与古老圣咏轻哼",
                "duration_ms": 150000,
                "instrumental": False,
                "prompt": (
                    "Contemplative restrained ancient-empire twilight chamber music for a historical strategy game, "
                    "dusk over vast stone aqueducts and frontier roads, 82 BPM, 4/4, poignant F major with D minor shading. "
                    "Intimate acoustic ensemble: deeply expressive solo cello, delicate plucked classical lute and harp, "
                    "warm low woodwinds (clarinet and bassoon), and hushed warm ancient folk-hymn style wordless soft "
                    "humming evoking the quiet weight of history. Intimate, reflective, breathable dynamics. Wordless "
                    "soft humming only, strictly no lyrics, no full symphony orchestra, no loud brass, no epic choir."
                ),
            },
        ],
        "situation_tracks": [
            {
                "id": "state_prosperity",
                "state": 1,
                "name": "Prosperity",
                "label": "帝国盛景 · 端庄古典室内管弦与双簧管圆号",
                "duration_ms": 135000,
                "instrumental": True,
                "prompt": (
                    "Noble poised early-romantic chamber orchestra soundtrack for a strategy game, prosperous imperial "
                    "capital and grand trade avenues, 94 BPM, 4/4, warm F major. Refined medium-sized classical orchestra: "
                    "elegant cantabile strings, graceful oboe and flute counterpoint, warm restrained French horns, light "
                    "concert harp arpeggios, soft supportive timpani. Dignified, luminous, unhurried, breathable dynamics, "
                    "never loud or overblown. Strictly no epic choir, no trailer drums, purely instrumental."
                ),
            },
            {
                "id": "state_tension",
                "state": 2,
                "name": "Tension",
                "label": "大国棋局 · 大提琴双簧管与古鲁特琴暗流",
                "duration_ms": 120000,
                "instrumental": True,
                "prompt": (
                    "Tense but listenable ancient-empire chamber music for a historical strategy game, uneasy imperial "
                    "frontier and court rivalry, 76 BPM, 4/4, somber D minor. Intimate warm acoustic ensemble with a "
                    "clear slow memorable minor melody in solo cello and warm oboe, supported by gently plucked classical "
                    "lute and harp, quiet bassoon, and a soft steady frame-drum pulse. Natural hall resonance, musical "
                    "phrasing, restrained dynamics suitable for long strategy play. Serious and uneasy, never harsh or "
                    "shrill. Strictly no violin harmonics, no screeching effects, no late-romantic symphony orchestra, "
                    "no loud brass, no choir, purely instrumental."
                ),
            },
            {
                "id": "state_war",
                "state": 3,
                "name": "War",
                "label": "大陆会战 · 悲壮帝国弦乐主旋律与圆号长号对答",
                "duration_ms": 135000,
                "instrumental": True,
                "prompt": (
                    "Solemn tragic classical-romantic orchestral war movement for a historical strategy game, grand "
                    "imperial continental campaign in 19th-century European symphonic tradition, 96 BPM, 4/4, noble dark D minor. "
                    "Rich expressive medium-sized symphony orchestra led by a clear, memorable, evolving minor melody "
                    "in violins, violas, and singing cellos, answered by stately French horns and dignified trombones "
                    "with rich harmonic progression and woodwind counterpoint. Tasteful supportive timpani only beneath "
                    "the melody. Serious, tragic, majestic yet controlled and breathable. Strictly no monotonous drum-only "
                    "loop, no sparse percussion-only rhythm, no epic fantasy choir, purely instrumental."
                ),
            },
        ],
        "transition": {
            "event_name": "era_kingdom_to_empire",
            "file": "transition_kingdom_to_empire.wav",
            "duration_ms": 10000,
            "instrumental": True,
            "prompt": (
                "Short monumental imperial era-advance symphonic fanfare transition, 96 BPM, "
                "modulating heroically from C major to grand F major. Recorded in a grand European concert hall. "
                "Broad noble brass choir, sweeping late-romantic strings, thunderous orchestral timpani swell, "
                "radiant final F major chord tail decaying naturally for seamless musical handoff. "
                "Purely instrumental, no vocals, no electronic drums."
            ),
        },
    },
    "exploration": {
        "folder": "ExplorationAge",
        "bank": "Music_exploration",
        "bpm": 96,
        "key": "Bb Major / G Minor",
        "explore_tracks": [
            {
                "id": "explore_atlantic_sails",
                "label": "远洋扬帆 · 凯尔特哨笛小提琴手风琴与海洋民歌女声",
                "duration_ms": 150000,
                "instrumental": False,
                "prompt": (
                    "Authentic Age of Sail maritime folk chamber music for a historical strategy game, wooden sailing ship "
                    "under ocean winds, 96 BPM, 6/8 gentle sea-sway rhythm, bright Bb major. Intimate acoustic folk ensemble: "
                    "expressive Celtic tin whistle and lyrical Irish fiddle, warm concertina accordion, plucked acoustic "
                    "guitar, light wooden bodhran frame drum, and a pure heartfelt Celtic sea-ballad style wordless solo "
                    "female vocalize carrying a memorable chorus melody. Breezy, organic, restrained dynamics. Wordless "
                    "folk vocalize only, strictly no lyrics, no symphony orchestra, no big brass, no epic choir."
                ),
            },
            {
                "id": "explore_iberian_caravel",
                "label": "新大陆航路 · 西班牙吉他羽管键琴与安第斯民歌",
                "duration_ms": 150000,
                "instrumental": True,
                "prompt": (
                    "Authentic Renaissance Iberian and New World folk chamber music for a historical strategy game, "
                    "sun-drenched caravel routes to the Americas, 94 BPM, 4/4, warm Bb major and G Dorian. Intimate "
                    "acoustic ensemble: expressive Spanish nylon-string classical guitar, crisp delicate harpsichord "
                    "accents, breathy Andean pan flute (zampona) and bright charango plucked strings weaving a memorable "
                    "Latin-Iberian folk melody, grounded by warm solo cello and soft hand percussion. Sunlit, refined, "
                    "restrained volume. Strictly no symphony orchestra, no big string section, no brass, purely instrumental."
                ),
            },
            {
                "id": "explore_spice_archipelago",
                "label": "香料群岛 · 海洋竖琴竹笛南洋木琴与水手号子男声",
                "duration_ms": 150000,
                "instrumental": False,
                "prompt": (
                    "Authentic Age of Discovery Indian Ocean spice-route folk chamber music for a historical strategy game, "
                    "uncharted tropical archipelagos at twilight, 90 BPM, 4/4, evocative Bb major and G minor. Intimate "
                    "acoustic world-maritime ensemble: shimmering folk harp, warm wooden bamboo flute, delicate Southeast "
                    "Asian soft wooden marimba and gentle bronze-bell resonance, light oceanic frame drum pulse, and a "
                    "warm grounded sea-shanty style wordless male vocalize carrying a memorable refrain. Atmospheric, "
                    "authentic, restrained dynamics. Wordless folk vocalize only, strictly no lyrics, no symphony orchestra, "
                    "no cinematic strings, no brass."
                ),
            },
        ],
        "situation_tracks": [
            {
                "id": "state_prosperity",
                "state": 1,
                "name": "Prosperity",
                "label": "黄金港口 · 古典吉他手风琴与远洋商港小调",
                "duration_ms": 135000,
                "instrumental": True,
                "prompt": (
                    "Warm authentic Age of Sail maritime folk chamber music for a strategy game, bustling golden spice "
                    "harbor, 96 BPM, 4/4, bright Bb major. Intimate nautical acoustic ensemble: crisp Spanish nylon-string "
                    "classical guitar, warm concertina accordion, lyrical Celtic tin whistle and solo fiddle, light wooden "
                    "hand-drum rhythm and warm upright cello. Breezy, worldly, sunlit, restrained pleasant volume. Strictly "
                    "no symphony orchestra, no epic choir, no synths, purely instrumental."
                ),
            },
            {
                "id": "state_tension",
                "state": 2,
                "name": "Tension",
                "label": "迷雾海域 · 孤寂大提琴手风琴与远方船钟",
                "duration_ms": 120000,
                "instrumental": True,
                "prompt": (
                    "Sparse atmospheric Age of Sail maritime suspense music for a strategy game, fog-bound uncharted "
                    "straits and privateer danger, 74 BPM, 4/4, somber G minor. Intimate acoustic ensemble: brooding solo "
                    "cello, dark sustained low concertina accordion drone, sparse echoing nylon guitar plucks, subtle "
                    "distant ship bell and soft creaking low wood percussion. Damp, eerie, understated suspense. Strictly "
                    "no symphony orchestra, no loud brass, no choir, purely instrumental."
                ),
            },
            {
                "id": "state_war",
                "state": 3,
                "name": "War",
                "label": "风帆战列 · 肃杀海军小鼓西班牙吉他与冷峻号角",
                "duration_ms": 135000,
                "instrumental": True,
                "prompt": (
                    "Grim serious Age of Sail naval warfare score for a strategy game, wooden galleons and frigates in "
                    "stormy sea battle, 98 BPM, strict straight 4/4 drive, stark G minor. Period maritime war ensemble: "
                    "taut dry naval rope-tension snare drums, urgent stern low cello and contrabass pulse, dark rhythmic "
                    "Spanish classical guitar and austere natural brass ship-horn calls. Serious, tense, saltwater grit, "
                    "controlled moderate dynamics. Strictly no playful pirate jig, no comedy bounce, no epic fantasy choir, "
                    "purely instrumental."
                ),
            },
        ],
        "transition": {
            "event_name": "era_empire_to_exploration",
            "file": "transition_empire_to_exploration.wav",
            "duration_ms": 10000,
            "instrumental": True,
            "prompt": (
                "Short adventurous historical era-advance orchestral fanfare transition, 96 BPM, "
                "modulating thrillingly from F major to bright Bb major. Recorded in a grand concert hall. "
                "Sweeping maritime strings, rising French horn and trumpet call, sparkling harp and classical guitar flourish, "
                "ending on a radiant sustained Bb major chord tail for seamless handoff. Purely instrumental, no vocals."
            ),
        },
    },
    "enlightenment": {
        "folder": "EnlightenmentAge",
        "bank": "Music_enlightenment",
        "bpm": 98,
        "key": "Eb Major / C Minor",
        "explore_tracks": [
            {
                "id": "explore_age_of_reason",
                "label": "理性之光 · 古典主义钢琴弦乐与圣洁女声",
                "duration_ms": 150000,
                "instrumental": False,
                "prompt": (
                    "Grand historical strategy game Age of Enlightenment classical orchestral soundtrack, 98 BPM, 4/4, "
                    "noble key of Eb major. Recorded in a luminous Vienna concert hall. Refined classical symphony orchestra "
                    "with crystal-clear fortepiano and concert grand piano counterpoint, elegant Mozart-and-Haydn-inspired "
                    "string quartet and chamber orchestra phrasing, expressive clarinet and oboe, and serene ethereal wordless "
                    "soprano vocalize adding luminous grace. Wordless vocalize only, strictly no lyrics, no pop drums."
                ),
            },
            {
                "id": "explore_royal_academy",
                "label": "皇家科学院 · 羽管键琴木管复调与室内弦乐",
                "duration_ms": 150000,
                "instrumental": True,
                "prompt": (
                    "Grand historical strategy game Age of Enlightenment chamber orchestra soundtrack, scientific salons and "
                    "celestial mechanics, 96 BPM, 3/4 graceful classical minuet feel, key of Eb major. Recorded in an intimate "
                    "grand salon hall. Crisp acoustic harpsichord interwoven with singing chamber strings, lyrical flute, oboe, "
                    "and bassoon counterpoint, warm classical French horns. Intelligent, luminous, deeply refined AAA score. "
                    "Purely instrumental, no vocals, no modern drums."
                ),
            },
            {
                "id": "explore_grand_salon",
                "label": "启蒙沙龙 · 大提琴钢琴对话与温暖无词和声",
                "duration_ms": 150000,
                "instrumental": False,
                "prompt": (
                    "Grand historical strategy game Age of Enlightenment orchestral soundtrack, philosophy and civic awakening, "
                    "88 BPM, 4/4, warm key of Eb major with poignant C minor shading. Recorded in a spacious concert hall. "
                    "Expressive solo cello and warm grand piano dialogue supported by lush classical strings, noble clarinet, "
                    "and hushed warm wordless chamber choir harmonies evoking timeless human progress. "
                    "Wordless humming only, strictly no lyrics, no synthesizers."
                ),
            },
        ],
        "situation_tracks": [
            {
                "id": "state_prosperity",
                "state": 1,
                "name": "Prosperity",
                "label": "启蒙沙龙 · 羽管键琴古典钢琴与弦乐四重奏",
                "duration_ms": 135000,
                "instrumental": True,
                "prompt": (
                    "Refined 18th-century Enlightenment chamber music for a strategy game, flourishing scientific academy "
                    "and salon culture, 98 BPM, 4/4, luminous Eb major. Intimate Mozart-Haydn chamber ensemble: sparkling "
                    "harpsichord and fortepiano dialogue, nimble classical string quartet, graceful solo oboe and clarinet "
                    "counterpoint. Intelligent, airy, crisp, restrained chamber volume. Strictly no modern symphony bombast, "
                    "no choir, no heavy percussion, purely instrumental."
                ),
            },
            {
                "id": "state_tension",
                "state": 2,
                "name": "Tension",
                "label": "密室暗潮 · 小调古典钢琴琶音与紧绷四重奏",
                "duration_ms": 120000,
                "instrumental": True,
                "prompt": (
                    "Austere 18th-century chamber suspense music for a strategy game, cabinet intrigue and pre-revolutionary "
                    "unrest, 86 BPM, 4/4, tense C minor. Intimate Sturm-und-Drang chamber ensemble: restless dark fortepiano "
                    "minor arpeggios, dry taut string quartet staccato and muted cello pulse, quiet dark bassoon lines. "
                    "Intellectual, cold, taut, understated chamber dynamics. Strictly no loud brass, no epic drums, "
                    "no choir, purely instrumental."
                ),
            },
            {
                "id": "state_war",
                "state": 3,
                "name": "War",
                "label": "线列步兵 · 严整军鼓横笛与冷峻古典快板",
                "duration_ms": 135000,
                "instrumental": True,
                "prompt": (
                    "Disciplined grim 18th-century Napoleonic line-infantry war march for a strategy game, austere "
                    "tactical battlefield, 102 BPM, strict straight 4/4 military march, grave C minor. Period classical "
                    "military chamber orchestra: crisp dry field snare drums, austere fife-and-piccolo martial calls, "
                    "stern Beethoven-like classical strings in relentless minor counterpoint, solemn natural trumpets "
                    "and dry timpani. Serious, disciplined, cold precision, moderate controlled volume. Strictly no "
                    "playful mood, no Hollywood trailer boom, no epic choir, purely instrumental."
                ),
            },
        ],
        "transition": {
            "event_name": "era_exploration_to_enlightenment",
            "file": "transition_exploration_to_enlightenment.wav",
            "duration_ms": 10000,
            "instrumental": True,
            "prompt": (
                "Short radiant classical era-advance orchestral fanfare transition, 98 BPM, "
                "modulating elegantly from Bb major to luminous Eb major. Recorded in a grand European concert hall. "
                "Sparkling classical piano and harpsichord flourish, soaring strings, noble French horn cadence, "
                "ending on a warm sustained Eb major orchestral chord tail for seamless handoff. Purely instrumental, no vocals."
            ),
        },
    },
    "steam": {
        "folder": "SteamAge",
        "bank": "Music_steam",
        "bpm": 104,
        "key": "Ab Major / F Minor",
        "explore_tracks": [
            {
                "id": "explore_iron_railways",
                "label": "钢铁铁路 · 维多利亚浪漫交响与律动弦乐",
                "duration_ms": 150000,
                "instrumental": True,
                "prompt": (
                    "Grand historical strategy game Victorian Steam and Industrial Age orchestral soundtrack, railways and "
                    "grand iron bridges, 104 BPM, 4/4, soaring key of Ab major. Full late-romantic symphony orchestra recorded "
                    "in a grand concert hall. Rhythmic chugging low-string and pizzicato locomotive pulse beneath sweeping "
                    "emotional violins, noble heroic French horns, warm piano chords, and subtle rhythmic metallic anvil percussion. "
                    "Visionary, muscular, deeply musical AAA cinema score. Purely instrumental, no vocals, no electronic beats."
                ),
            },
            {
                "id": "explore_victorian_metropolis",
                "label": "雾都宏图 · 浪漫派大提琴铜管与空灵女声",
                "duration_ms": 150000,
                "instrumental": False,
                "prompt": (
                    "Grand historical strategy game Steam Age orchestral soundtrack, grand Victorian metropolis at dusk, "
                    "92 BPM, 4/4, rich emotional Ab major with F minor shading. Full romantic symphony orchestra in a vast hall. "
                    "Singing solo cello and lush sweeping strings, warm low brass, grand piano arpeggios, gentle mechanical "
                    "clockwork percussion texture, and hauntingly beautiful wordless soprano vocalize rising through the mist. "
                    "Wordless vocalize only, strictly no lyrics, no pop drums."
                ),
            },
            {
                "id": "explore_world_exposition",
                "label": "万国博览 · 蒸汽浪漫华尔兹与厚重无词合唱",
                "duration_ms": 150000,
                "instrumental": False,
                "prompt": (
                    "Grand historical strategy game Industrial Steam Age soundtrack, Crystal Palace world exposition and "
                    "transcontinental steamships, 100 BPM, 3/4 sweeping romantic waltz energy, key of Ab major. Full symphony "
                    "orchestra with brilliant violins, resonant brass, sparkling glockenspiel and harp, and warm uplifting "
                    "wordless choir harmonies celebrating human engineering. Wordless choir only, strictly no lyrics."
                ),
            },
        ],
        "situation_tracks": [
            {
                "id": "state_prosperity",
                "state": 1,
                "name": "Prosperity",
                "label": "维多利亚博览 · 蒸汽律动弦乐与优雅沙龙钢琴",
                "duration_ms": 135000,
                "instrumental": True,
                "prompt": (
                    "Charming Victorian Steam Age chamber soundtrack for a strategy game, grand railway exposition and "
                    "industrial craftsmanship, 102 BPM, 4/4 steady locomotive pulse, warm Ab major. Refined 19th-century "
                    "salon orchestra: rhythmic chugging cello and viola engine-like ostinato, graceful grand piano and "
                    "warm singing violin melody, delicate glockenspiel and subtle clockwork percussion. Optimistic, "
                    "industrious, restrained elegant dynamics. Strictly no epic choir, no loud trailer brass, purely instrumental."
                ),
            },
            {
                "id": "state_tension",
                "state": 2,
                "name": "Tension",
                "label": "雾都暗潮 · 侦探大提琴机械滴答与冷寂钢琴",
                "duration_ms": 120000,
                "instrumental": True,
                "prompt": (
                    "Foggy Victorian industrial suspense chamber music for a strategy game, London factory unrest and "
                    "diplomatic crisis, 80 BPM, 4/4, brooding F minor. Intimate Sherlock-Holmes-like dark chamber ensemble: "
                    "mournful solo cello, sparse cold upright piano single notes, subtle mechanical pocket-watch ticking "
                    "and distant dull iron clinks, hushed low clarinet drone. Moody, foggy, restrained and eerie. Strictly "
                    "no symphony bombast, no choir, no synths, purely instrumental."
                ),
            },
            {
                "id": "state_war",
                "state": 3,
                "name": "War",
                "label": "铁甲重炮 · 维多利亚悲壮弦乐主旋律与工业律动",
                "duration_ms": 135000,
                "instrumental": True,
                "prompt": (
                    "Grim dramatic 19th-century Victorian Industrial Steam Age war movement for a strategy game, "
                    "ironclad fleets and railway frontline campaign, 98 BPM, strict straight 4/4 drive, dark F minor. "
                    "Expressive medium-sized late-romantic orchestra led by a clear, tense, evolving minor melody in "
                    "cellos, violas, and violins, answered by stern Victorian French horns and trombones with rich "
                    "harmonic progression and dark grand piano bass chords. Beneath the melody, a steady locomotive-like "
                    "low string rhythm and very subtle distant metallic percussion accents. Serious, grim, musical, "
                    "controlled moderate volume. Strictly no monotonous anvil-only noise, no percussion-only loop, "
                    "no epic fantasy choir, purely instrumental."
                ),
            },
        ],
        "transition": {
            "event_name": "era_enlightenment_to_steam",
            "file": "transition_enlightenment_to_steam.wav",
            "duration_ms": 10000,
            "instrumental": True,
            "prompt": (
                "Short dramatic industrial era-advance symphonic fanfare transition, 104 BPM, "
                "modulating powerfully from Eb major to majestic Ab major. Recorded in a grand concert hall. "
                "Accelerating rhythmic low strings, rising heroic brass choir, crisp metallic chime and timpani swell, "
                "ending on a grand sustained Ab major chord tail for seamless handoff. Purely instrumental, no vocals."
            ),
        },
    },
    "electric": {
        "folder": "ElectricAge",
        "bank": "Music_electric",
        "bpm": 102,
        "key": "Db Major / Bb Minor",
        "explore_tracks": [
            {
                "id": "explore_gilded_skyline",
                "label": "霓虹天际 · Art Deco 都会爵士交响与女声",
                "duration_ms": 150000,
                "instrumental": False,
                "prompt": (
                    "Grand historical strategy game early 20th-century Electric Age symphonic soundtrack, Art Deco skyscrapers "
                    "and illuminated boulevards, 102 BPM, 4/4, lush key of Db major. Full modern symphony orchestra with "
                    "tasteful Gershwin-inspired symphonic jazz harmony, radiant grand piano, expressive clarinet and muted "
                    "warm trumpet, sweeping romantic strings, subtle brushed percussion, and silky wordless soprano vocalize. "
                    "Sophisticated, glamorous, optimistic AAA game score. Wordless vocalize only, strictly no lyrics."
                ),
            },
            {
                "id": "explore_power_grid",
                "label": "电流脉动 · 钢琴木管与现代管弦乐团",
                "duration_ms": 150000,
                "instrumental": True,
                "prompt": (
                    "Grand historical strategy game Electric Age orchestral soundtrack, hydroelectric dams, radio towers, and "
                    "early aviation, 106 BPM, 4/4, bright key of Db major. Crisp modern symphony orchestra recorded in a grand hall. "
                    "Sparkling rhythmic grand piano ostinato, vibrant woodwind flourishes, soaring heroic strings, warm jazz-tinged "
                    "French horns and vibraphone shimmer. Energetic, forward-looking AAA cinema score. Purely instrumental, no vocals."
                ),
            },
            {
                "id": "explore_midnight_radio",
                "label": "午夜电台 · 温暖萨克斯大提琴与都市冥想",
                "duration_ms": 150000,
                "instrumental": False,
                "prompt": (
                    "Grand historical strategy game Electric Age nocturnal orchestral soundtrack, rain-lit early modern metropolis, "
                    "86 BPM, 4/4, poignant Db major with Bb minor noir warmth. Lush symphonic strings, velvety solo tenor saxophone "
                    "and singing cello dialogue, warm Rhodes-like acoustic piano voicings, and distant dreamy wordless humming choir. "
                    "Wordless humming only, strictly no lyrics, no modern trap beats."
                ),
            },
        ],
        "situation_tracks": [
            {
                "id": "state_prosperity",
                "state": 1,
                "name": "Prosperity",
                "label": "镀金都会 · 1930s Art Deco 摇摆爵士室内乐",
                "duration_ms": 135000,
                "instrumental": True,
                "prompt": (
                    "Refined 1930s Art Deco metropolis jazz soundtrack for a strategy game, bustling electrified city "
                    "prosperity, 108 BPM, 4/4 light swing feel, warm Db major. Intimate jazz combo: sparkling acoustic "
                    "grand piano comping, warm melodic alto saxophone and clarinet, steady walking upright double bass, "
                    "soft brushed snare drum and ride cymbal, delicate vibraphone chords. Classy, upbeat, relaxed and "
                    "restrained dynamics. Strictly no symphony orchestra, no epic choir, no bombastic drums, purely instrumental."
                ),
            },
            {
                "id": "state_tension",
                "state": 2,
                "name": "Tension",
                "label": "黑色电影暗流 · 弱音小号萨克斯与立式贝斯",
                "duration_ms": 120000,
                "instrumental": True,
                "prompt": (
                    "1940s film noir jazz suspense soundtrack for a strategy game, interwar espionage and economic crisis, "
                    "82 BPM, 4/4, smoky Bb minor. Intimate midnight noir jazz ensemble: lonely expressive muted trumpet "
                    "and velvety tenor saxophone phrases, moody dark vibraphone chords, slow tense walking upright bass, "
                    "sparse soft brushed drums, and restrained low piano notes. Cool, understated, spacious suspense. "
                    "Strictly no symphony orchestra, no epic trailer percussion, no choir, purely instrumental."
                ),
            },
            {
                "id": "state_war",
                "state": 3,
                "name": "War",
                "label": "钢铁前线 · 1940s 冷峻战时军鼓与现代主义铜管进行曲",
                "duration_ms": 135000,
                "instrumental": True,
                "prompt": (
                    "Grim serious 1940s World War II era military march soundtrack for a strategy game, mechanized "
                    "frontline advance in documentary style, 108 BPM, strict straight 4/4 march feel, stark Bb minor. "
                    "Shostakovich-inspired austere modernist small orchestra: tight dry military snare drum cadence, "
                    "stern solemn low trombones and muted cold trumpet calls, relentless mechanical low cello and "
                    "contrabass ostinato, austere dark piano octave chords. Serious, grim, disciplined, controlled "
                    "moderate dynamics, zero playfulness. Strictly no jazz, no swing, no saxophone, no big band, "
                    "no epic fantasy choir, purely instrumental."
                ),
            },
        ],
        "transition": {
            "event_name": "era_steam_to_electric",
            "file": "transition_steam_to_electric.wav",
            "duration_ms": 10000,
            "instrumental": True,
            "prompt": (
                "Short dazzling modern era-advance orchestral fanfare transition, 102 BPM, "
                "modulating brightly from Ab major to luminous Db major. Recorded in a grand concert hall. "
                "Sparkling grand piano arpeggio, rising symphonic brass and soaring violins with vibraphone shimmer, "
                "ending on a radiant sustained Db major chord tail for seamless handoff. Purely instrumental, no vocals."
            ),
        },
    },
    "atomic": {
        "folder": "AtomicAge",
        "bank": "Music_atomic",
        "bpm": 98,
        "key": "Gb Major / Eb Minor",
        "explore_tracks": [
            {
                "id": "explore_orbital_dawn",
                "label": "轨道黎明 · 太空竞赛交响与模拟合成器女声",
                "duration_ms": 150000,
                "instrumental": False,
                "prompt": (
                    "Grand historical strategy game Atomic and Space Age hybrid orchestral soundtrack, first orbital satellites "
                    "and scientific awe, 98 BPM, 4/4, expansive key of Gb major. Full modern symphony orchestra blended with warm "
                    "vintage analog synthesizer pads and gentle pulsing Moog bass, soaring strings, noble French horns, shimmering "
                    "celesta, and ethereal wordless soprano vocalize evoking the cosmos. Wordless vocalize only, strictly no lyrics."
                ),
            },
            {
                "id": "explore_nuclear_horizon",
                "label": "原子地平线 · 现代主义管弦与极简脉冲",
                "duration_ms": 150000,
                "instrumental": True,
                "prompt": (
                    "Grand historical strategy game Atomic Age hybrid orchestral soundtrack, mid-century scientific breakthroughs "
                    "and radar horizons, 96 BPM, 4/4, sophisticated key of Gb major and Eb Dorian. Modern symphony orchestra paired "
                    "with warm analog synth arpeggios, expressive piano, resonant woodwinds, and spacious contemplative strings. "
                    "Purely instrumental, no vocals, no harsh EDM."
                ),
            },
            {
                "id": "explore_lunar_vigil",
                "label": "月球守望 · 空灵管弦与深邃太空合唱",
                "duration_ms": 150000,
                "instrumental": False,
                "prompt": (
                    "Grand historical strategy game Space Age contemplative soundtrack, looking back at Earth from orbit, "
                    "84 BPM, 4/4, majestic Gb major with poignant Eb minor shading. Lush slow-breathing orchestral strings, "
                    "warm analog synthesizer horizon drone, solo French horn, and solemn transcendent wordless mixed choir. "
                    "Wordless choir only, strictly no lyrics."
                ),
            },
        ],
        "situation_tracks": [
            {
                "id": "state_prosperity",
                "state": 1,
                "name": "Prosperity",
                "label": "阿波罗曙光 · 复古模拟合成器电钢琴与太空乐观",
                "duration_ms": 135000,
                "instrumental": True,
                "prompt": (
                    "Warm retro-futuristic 1960s Space Age soundtrack for a strategy game, Apollo era scientific optimism "
                    "and economic boom, 98 BPM, 4/4, luminous Gb major. Vintage mid-century electronic-chamber blend: warm "
                    "Moog analog synthesizer arpeggios, shimmering Rhodes electric piano chords, airy muted French horn "
                    "and chamber strings, light crisp brushed percussion. Nostalgic, hopeful, clean, restrained volume. "
                    "Strictly no epic symphony bombast, no choir, purely instrumental."
                ),
            },
            {
                "id": "state_tension",
                "state": 2,
                "name": "Tension",
                "label": "冷战雷达 · 极简模拟低频脉冲与核威慑暗战",
                "duration_ms": 120000,
                "instrumental": True,
                "prompt": (
                    "Chilling minimalist 1960s Cold War suspense music for a strategy game, nuclear deterrence bunker and "
                    "early-warning radar watch, 84 BPM, 4/4, cold Eb minor. Sparse vintage analog synth soundscape: slow "
                    "ominous pulsing Moog bass, subtle sonar-like radar pings, icy high violin harmonics, quiet dark tape "
                    "echo atmosphere, plenty of tense stillness. Cold, austere, understated. Strictly no loud brass, "
                    "no epic drums, no choir, purely instrumental."
                ),
            },
            {
                "id": "state_war",
                "state": 3,
                "name": "War",
                "label": "冷战危机 · 冰冷模拟合成贝斯与压抑重低音推进",
                "duration_ms": 135000,
                "instrumental": True,
                "prompt": (
                    "Grim oppressive Cold War Atomic Age military tension score for a strategy game, strategic missile "
                    "alert and jet-age crisis, 92 BPM, strict straight 4/4 heavy pulse, dark Eb minor. Austere vintage "
                    "analog-orchestral blend: deep gritty Moog analog synth bass ostinato, heavy muted low timpani and "
                    "dry military thuds, stark cold low brass sustains and grim contrabass drones. Heavy, dread-filled, "
                    "serious, controlled moderate dynamics. Strictly no upbeat synthwave, no dance beat, no epic fantasy "
                    "choir, purely instrumental."
                ),
            },
        ],
        "transition": {
            "event_name": "era_electric_to_atomic",
            "file": "transition_electric_to_atomic.wav",
            "duration_ms": 10000,
            "instrumental": True,
            "prompt": (
                "Short awe-inspiring Space and Atomic era-advance hybrid orchestral fanfare transition, 98 BPM, "
                "modulating expansively from Db major to radiant Gb major. Warm analog synth swell blooming into full "
                "symphonic brass and soaring strings with shimmering celesta, ending on a glowing sustained Gb major chord tail. "
                "Purely instrumental, no vocals."
            ),
        },
    },
    "information": {
        "folder": "InformationAge",
        "bank": "Music_information",
        "bpm": 110,
        "key": "B Major / G# Minor",
        "explore_tracks": [
            {
                "id": "explore_fiber_networks",
                "label": "光纤互联 · 极简主义钢琴弦乐与电子脉冲",
                "duration_ms": 150000,
                "instrumental": True,
                "prompt": (
                    "Grand historical strategy game Information Age hybrid orchestral soundtrack, global fiber-optic networks "
                    "and silicon cities, 110 BPM, 4/4, crisp luminous key of B major. Minimalist flowing grand piano and "
                    "staccato chamber string arpeggios seamlessly fused with warm modern electronic synth plucks, subtle clean "
                    "electronic pulse percussion, and soaring lyrical cello melody. Intelligent, sleek, uplifting AAA game score. "
                    "Purely instrumental, no vocals, no aggressive dubstep."
                ),
            },
            {
                "id": "explore_global_village",
                "label": "地球村 · 现代混合交响与空灵女声吟唱",
                "duration_ms": 150000,
                "instrumental": False,
                "prompt": (
                    "Grand historical strategy game Information Age hybrid orchestral soundtrack, connected global civilization, "
                    "104 BPM, 4/4, warm glowing key of B major. Sweeping modern symphony strings blended with crystalline "
                    "synthesizer textures, delicate acoustic guitar harmonics, gentle subtle electronic heartbeat, and pure "
                    "ethereal wordless female vocalize floating above. Wordless vocalize only, strictly no lyrics."
                ),
            },
            {
                "id": "explore_silicon_twilight",
                "label": "硅谷夜色 · 极简弦乐大提琴与温暖合成音景",
                "duration_ms": 150000,
                "instrumental": False,
                "prompt": (
                    "Grand historical strategy game modern Information Age contemplative soundtrack, glowing data centers and "
                    "night-time megacities, 96 BPM, 4/4, poignant B major and G# minor. Warm ambient synthesizer pads beneath "
                    "minimalist pulsing piano, expressive solo cello, lush modern strings, and hushed atmospheric wordless choir. "
                    "Wordless choir only, strictly no lyrics."
                ),
            },
        ],
        "situation_tracks": [
            {
                "id": "state_prosperity",
                "state": 1,
                "name": "Prosperity",
                "label": "数字盛世 · 极简毛毡钢琴与明净电子脉冲",
                "duration_ms": 135000,
                "instrumental": True,
                "prompt": (
                    "Clean contemporary minimalist electronic soundtrack for a modern strategy game, thriving digital "
                    "economy and global connectivity, 110 BPM, 4/4, bright B major. Delicate felt piano arpeggios, crisp "
                    "warm glass-like synth plucks, light subtle electronic hi-hat and soft kick pulse, and airy chamber "
                    "cello harmonic support. Sleek, optimistic, translucent, calm restrained dynamics. Strictly no big "
                    "symphony orchestra, no brass fanfares, no choir, purely instrumental."
                ),
            },
            {
                "id": "state_tension",
                "state": 2,
                "name": "Tension",
                "label": "信息暗战 · 冷冽极简钢琴与精密数字脉冲",
                "duration_ms": 120000,
                "instrumental": True,
                "prompt": (
                    "Minimalist modern tech-thriller suspense music for a strategy game, cyber espionage and market "
                    "instability, 102 BPM, 4/4, cool G# minor. Sparse icy minimalist piano repeating motif, subtle ticking "
                    "micro-electronic percussion and delicate digital pulse, deep clean restrained sub-bass, and quiet "
                    "ambient space. Analytical, tense, understated, modern corporate-thriller aesthetic. Strictly no "
                    "orchestra, no brass swells, no epic drums, no choir, purely instrumental."
                ),
            },
            {
                "id": "state_war",
                "state": 3,
                "name": "War",
                "label": "现代战情室 · 冷峻深沉暗色电子脉动与低音弦乐",
                "duration_ms": 135000,
                "instrumental": True,
                "prompt": (
                    "Stark grim contemporary military war-room soundtrack for a strategy game, modern satellite and "
                    "precision drone warfare, Sicario-inspired dark minimalist tension, 94 BPM, 4/4, cold G# minor. "
                    "Deep ominous pulsing analog sub-bass drone, heavy sparse muffled tactical percussion thuds, "
                    "cold austere low cellos and contrabasses playing grim sustained minor chords, stark icy single-note "
                    "piano accents, and subtle dark radar-like digital textures. Heavy, serious, cold, ominous, "
                    "restrained controlled dynamics. Strictly no upbeat electronic drums, no dance beat, no EDM, "
                    "no synthwave, no bright arpeggios, no epic choir, purely instrumental."
                ),
            },
        ],
        "transition": {
            "event_name": "era_atomic_to_information",
            "file": "transition_atomic_to_information.wav",
            "duration_ms": 10000,
            "instrumental": True,
            "prompt": (
                "Short sleek luminous Information era-advance hybrid orchestral fanfare transition, 110 BPM, "
                "modulating crisply from Gb major to radiant B major. Crystalline piano and synth arpeggio cascade blooming "
                "into bright modern strings and noble brass chord, ending on a clean shimmering sustained B major tail. "
                "Purely instrumental, no vocals."
            ),
        },
    },
    "intelligence": {
        "folder": "IntelligenceAge",
        "bank": "Music_intelligence",
        "bpm": 94,
        "key": "E Major / C# Minor",
        "explore_tracks": [
            {
                "id": "explore_singularity_dawn",
                "label": "奇点破晓 · 未来星际交响与天籁女声圣咏",
                "duration_ms": 150000,
                "instrumental": False,
                "prompt": (
                    "Grand historical strategy game futuristic Intelligence and AI Singularity era soundtrack, transcendent "
                    "human-AI harmony and orbital habitats, 94 BPM, 4/4, radiant ethereal key of E major. World-class hybrid "
                    "sci-fi symphony orchestra with shimmering crystalline synthesizer soundscapes, glass harp, vast sweeping "
                    "strings, warm noble French horns, and breathtaking ethereal wordless soprano and angelic choir pads. "
                    "Sublime, visionary, awe-inspiring AAA cinema finale. Wordless vocalize only, strictly no lyrics."
                ),
            },
            {
                "id": "explore_quantum_garden",
                "label": "量子星穹 · 晶莹合成器与空灵未来管弦",
                "duration_ms": 150000,
                "instrumental": True,
                "prompt": (
                    "Grand historical strategy game futuristic Intelligence Age orchestral soundtrack, quantum computing and "
                    "clean fusion arcologies, 98 BPM, 4/4, luminous key of E major and E Lydian. Crystalline generative-style "
                    "harp and synth bell arpeggios interwoven with warm lush symphonic strings, expressive solo cello, and "
                    "expansive futuristic acoustic depth. Purely instrumental, no vocals."
                ),
            },
            {
                "id": "explore_interstellar_ark",
                "label": "星际方舟 · 宏阔星海慢板与超然合唱",
                "duration_ms": 150000,
                "instrumental": False,
                "prompt": (
                    "Grand historical strategy game futuristic interstellar civilization soundtrack, humanity departing for the "
                    "stars, 82 BPM, 4/4, deeply moving E major with poignant C# minor depth. Vast slow-moving orchestral strings, "
                    "deep cosmic synthesizer horizon pads, noble solo French horn, and transcendent wordless mixed choir carrying "
                    "the culmination of all human history. Wordless choir only, strictly no lyrics."
                ),
            },
        ],
        "situation_tracks": [
            {
                "id": "state_prosperity",
                "state": 1,
                "name": "Prosperity",
                "label": "生态未来城 · 水晶合成竖琴与明净星穹环境乐",
                "duration_ms": 135000,
                "instrumental": True,
                "prompt": (
                    "Luminous serene futuristic ambient-chamber soundtrack for a strategy game, post-scarcity eco-city "
                    "and orbital harmony, 90 BPM, 4/4, radiant E major. Delicate crystalline glass-harp synth arpeggios, "
                    "warm ethereal ambient pads, gentle floating subtle electronic pulse, and intimate solo cello melody. "
                    "Transcendent, clean, weightless, calm restrained volume. Strictly no big orchestral fanfare, "
                    "no choir, no heavy drums, purely instrumental."
                ),
            },
            {
                "id": "state_tension",
                "state": 2,
                "name": "Tension",
                "label": "奇点临界 · 极简量子合成脉冲与深空留白",
                "duration_ms": 120000,
                "instrumental": True,
                "prompt": (
                    "Enigmatic ultra-minimalist sci-fi suspense soundscape for a strategy game, AI singularity alignment "
                    "dilemma and deep-space standoff, 76 BPM, 4/4, icy C# minor. Vast quiet cosmic space: sparse crystalline "
                    "bell overtones, slow deep sub-bass quantum pulse, delicate micro-granular electronic textures, faint "
                    "icy solo violin harmonic. Alien, calm, cerebral, deeply restrained. Strictly no loud brass, no epic "
                    "drums, no choir, purely instrumental."
                ),
            },
            {
                "id": "state_war",
                "state": 3,
                "name": "War",
                "label": "轨道算力战 · 冰冷超然深空低频与精密未来打击",
                "duration_ms": 135000,
                "instrumental": True,
                "prompt": (
                    "Cold austere futuristic orbital warfare soundtrack for a strategy game, autonomous space fleet "
                    "engagement in silent vacuum, Dune-and-Blade-Runner-inspired dark sci-fi minimalism, 90 BPM, strict "
                    "straight 4/4 slow-heavy pulse, stark C# minor. Monumental yet restrained deep sub-bass synth drones, "
                    "cold metallic futuristic percussion impacts, austere low bowed strings and icy crystalline synth "
                    "chords. Serious, vast, emotionless precision, controlled moderate dynamics. Strictly no upbeat EDM, "
                    "no dance rhythm, no heroic brass fanfare, no epic fantasy choir, purely instrumental."
                ),
            },
        ],
        "transition": {
            "event_name": "era_information_to_intelligence",
            "file": "transition_information_to_intelligence.wav",
            "duration_ms": 10000,
            "instrumental": True,
            "prompt": (
                "Short transcendent futuristic era-advance hybrid symphonic fanfare transition, 94 BPM, "
                "modulating luminously from B major to radiant cosmic E major. Shimmering crystalline synth and glass harp "
                "ascent blooming into majestic full strings and noble brass choir, ending on an awe-inspiring sustained E major "
                "chord tail for seamless handoff. Purely instrumental, no vocals."
            ),
        },
    },
}


def _generate_or_load(
    client: AudioAPIClient | None,
    era_key: str,
    track_id: str,
    prompt: str,
    duration_ms: int,
    instrumental: bool,
    no_api: bool,
) -> tuple[bytes, str]:
    digest = hashlib.sha256(
        json.dumps({"p": prompt, "ms": duration_ms, "inst": instrumental}, sort_keys=True).encode("utf-8")
    ).hexdigest()[:12]
    cache_dir = CACHE_ROOT / era_key
    cache_dir.mkdir(parents=True, exist_ok=True)
    raw_cache = cache_dir / f"{track_id}_{digest}.bin"
    fmt_cache = cache_dir / f"{track_id}_{digest}.fmt"

    if raw_cache.exists() and fmt_cache.exists():
        print(f"[PLAYLIST-V5] Reusing cached {era_key}/{track_id} ({digest})", flush=True)
        return raw_cache.read_bytes(), fmt_cache.read_text(encoding="utf-8").strip()

    if no_api or client is None:
        raise RuntimeError(f"Missing cache for {era_key}/{track_id} in --no-api mode")

    mode_str = "instrumental" if instrumental else "with wordless vocalize/choir"
    print(f"[PLAYLIST-V5] Generating {era_key}/{track_id} ({duration_ms / 1000.0:.0f}s, {mode_str})...", flush=True)
    raw, fmt = client.generate_music(
        prompt=prompt,
        music_length_ms=duration_ms,
        force_instrumental=instrumental,
        timeout=600,
    )
    raw_cache.write_bytes(raw)
    fmt_cache.write_text(fmt, encoding="utf-8")
    return raw, fmt


def _finalize_track(raw: bytes, fmt: str, target_lufs: float, fade_in_s: float, fade_out_s: float) -> tuple[np.ndarray, float, float]:
    audio = decode_to_stereo_48k(raw, fmt)
    fi = min(int(fade_in_s * SR), len(audio) // 8)
    fo = min(int(fade_out_s * SR), len(audio) // 6)
    if fi > 0:
        audio[:fi] *= np.linspace(0.0, 1.0, fi)[:, None]
    if fo > 0:
        audio[-fo:] *= np.linspace(1.0, 0.0, fo)[:, None]
    return normalize_audio(audio, target_lufs=target_lufs, ceiling_dbtp=-1.0)


def build_era(client: AudioAPIClient | None, era_key: str, spec: dict, no_api: bool, rng: np.random.Generator) -> None:
    out_dir = OUT_ROOT / spec["folder"]
    out_dir.mkdir(parents=True, exist_ok=True)

    manifest: dict = {
        "schema": "playlist_v5",
        "era": era_key,
        "folder": spec["folder"],
        "bank": spec["bank"],
        "bpm": spec["bpm"],
        "key": spec["key"],
        "explore_tracks": [],
        "situation_tracks": [],
        "transition": None,
    }

    for tr in spec["explore_tracks"]:
        raw, fmt = _generate_or_load(
            client, era_key, tr["id"], tr["prompt"], tr["duration_ms"], tr["instrumental"], no_api
        )
        audio, lufs, peak = _finalize_track(raw, fmt, MUSIC_TARGET_LUFS, fade_in_s=0.15, fade_out_s=1.2)
        dest = out_dir / f"{tr['id']}.wav"
        write_wav16_tpdf(dest, audio, rng)
        info = {
            "id": tr["id"],
            "label": tr["label"],
            "file": dest.name,
            "duration_seconds": round(len(audio) / SR, 3),
            "lufs": round(lufs, 2),
            "peak_db": round(peak, 2),
        }
        manifest["explore_tracks"].append(info)
        print(f"  -> {dest.name}: {info['duration_seconds']:.2f}s | {info['lufs']} LUFS | peak {info['peak_db']} dBTP", flush=True)

    for st in spec["situation_tracks"]:
        raw, fmt = _generate_or_load(
            client, era_key, st["id"], st["prompt"], st["duration_ms"], st["instrumental"], no_api
        )
        audio, lufs, peak = _finalize_track(raw, fmt, MUSIC_TARGET_LUFS, fade_in_s=0.15, fade_out_s=1.2)
        dest = out_dir / f"{st['id']}.wav"
        write_wav16_tpdf(dest, audio, rng)
        info = {
            "id": st["id"],
            "state": st["state"],
            "name": st["name"],
            "label": st["label"],
            "file": dest.name,
            "duration_seconds": round(len(audio) / SR, 3),
            "lufs": round(lufs, 2),
            "peak_db": round(peak, 2),
        }
        manifest["situation_tracks"].append(info)
        print(f"  -> {dest.name}: {info['duration_seconds']:.2f}s | {info['lufs']} LUFS | peak {info['peak_db']} dBTP", flush=True)

    tr_spec = spec.get("transition")
    if tr_spec:
        raw, fmt = _generate_or_load(
            client, era_key, tr_spec["event_name"], tr_spec["prompt"], tr_spec["duration_ms"], tr_spec["instrumental"], no_api
        )
        audio, lufs, peak = _finalize_track(raw, fmt, TRANSITION_TARGET_LUFS, fade_in_s=0.03, fade_out_s=1.2)
        dest = out_dir / tr_spec["file"]
        write_wav16_tpdf(dest, audio, rng)
        manifest["transition"] = {
            "event_name": tr_spec["event_name"],
            "file": dest.name,
            "duration_seconds": round(len(audio) / SR, 3),
            "lufs": round(lufs, 2),
            "peak_db": round(peak, 2),
        }
        print(f"  -> {dest.name}: {manifest['transition']['duration_seconds']:.2f}s | {lufs:.1f} LUFS", flush=True)

    (out_dir / "manifest.json").write_text(
        json.dumps(manifest, indent=2, ensure_ascii=False) + "\n",
        encoding="utf-8",
    )
    print(f"ERA_PLAYLIST_V5_OK={era_key} dir={out_dir}", flush=True)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--eras", nargs="+", default=["agrarian"])
    parser.add_argument("--no-api", action="store_true")
    parser.add_argument("--dry-run", action="store_true")
    args = parser.parse_args()

    eras = list(ERA_PLAYLISTS.keys()) if "all" in args.eras else [e.lower() for e in args.eras]
    if args.dry_run:
        for era in eras:
            sp = ERA_PLAYLISTS[era]
            print(f"[DRY-RUN] {era}: {len(sp['explore_tracks'])} explore + {len(sp['situation_tracks'])} situation + transition")
        return

    client = None if args.no_api else AudioAPIClient(provider="auto")
    rng = np.random.default_rng(20261226)
    for era in eras:
        build_era(client, era, ERA_PLAYLISTS[era], args.no_api, rng)


if __name__ == "__main__":
    main()
