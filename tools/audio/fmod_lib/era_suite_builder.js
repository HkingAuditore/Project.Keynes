// Shared FMOD Studio 2.03.15 builder for Project.Keynes era music suites (v3 audio pipeline).
//
// v3 stems are exact-sum layers. Legacy eras use Base_Core + Pop_Rhythm + Pop_Chorus; Kingdom and Empire use
// Base_Core + Pulse + Theme + Color + Impact == the composed master at unity gain.
// So every music layer tops out at 0 dB (no +1 dB boosts that over-drive the reconstructed mix), and the
// camera-zoom EQ is gentle so zooming out never turns the score dull. Ambience beds are pre-levelled by the
// generator to about -28 LUFS (music is -18 LUFS), so they sit under the score at 0 dB.

var POP_RHYTHM_CURVE = [[0.00, -80.0], [0.18, -80.0], [0.30, -12.0], [0.42, -3.0], [0.50, 0.0], [1.00, 0.0]];
var POP_RHYTHM_ZOOM_CURVE = [[0.00, 0.0], [0.60, 0.0], [1.00, -3.0]];
var POP_CHORUS_CURVE = [[0.00, -80.0], [0.52, -80.0], [0.64, -12.0], [0.76, -3.0], [0.85, 0.0], [1.00, 0.0]];
var LEGACY_TENSION_RHYTHM_CURVE = [[0.00, -6.0], [0.30, -3.0], [0.65, -1.0], [1.00, 0.0]];
var LEGACY_TENSION_CHORUS_CURVE = [[0.00, 0.0], [0.50, -1.0], [1.00, -3.0]];
var FIVE_POP_PULSE_CURVE = [[0.00, -12.0], [0.18, -9.0], [0.38, -3.0], [0.62, 0.0], [1.00, 0.0]];
var FIVE_POP_THEME_CURVE = [[0.00, -9.0], [0.20, -6.0], [0.45, -2.0], [0.70, 0.0], [1.00, 0.0]];
var TENSION_PULSE_CURVE = [[0.00, -6.0], [0.35, -3.0], [0.70, -1.0], [1.00, 0.0]];
var TENSION_IMPACT_CURVE = [[0.00, -80.0], [0.25, -36.0], [0.55, -12.0], [0.82, -3.0], [1.00, 0.0]];
var WAR_PULSE_CURVE = [[0.00, 0.0], [0.30, 0.0], [0.65, -1.0], [1.00, -2.0]];
var WAR_IMPACT_CURVE = [[0.00, -80.0], [0.20, -30.0], [0.50, -9.0], [0.80, -2.0], [1.00, 0.0]];
var CEREMONY_COLOR_CURVE = [[0.00, -80.0], [0.20, -30.0], [0.50, -9.0], [0.78, -2.0], [1.00, 0.0]];
var CEREMONY_THEME_CURVE = [[0.00, -3.0], [0.50, -1.0], [1.00, 0.0]];
var ZOOM_CLOSE_CURVE = [[0.00, 0.0], [0.25, -4.0], [0.42, -14.0], [0.50, -80.0], [1.00, -80.0]];
var ZOOM_FAR_CURVE = [[0.00, -80.0], [0.50, -80.0], [0.60, -14.0], [0.80, -4.0], [1.00, 0.0]];
var EQ_HIGH_CURVE = [[0.00, 1.0], [0.50, 0.0], [1.00, -3.0]];
var EQ_LOW_CURVE = [[0.00, 0.0], [0.50, 0.0], [1.00, 1.0]];

function project() {
    return studio.project;
}

function musicRootFolder() {
    var proto = project().lookup("event:/Music/Prototype");
    if (!proto) throw new Error("Cannot find event:/Music/Prototype");
    return proto.folder;
}

function musicBank() {
    var bank = project().lookup("bank:/Music");
    if (!bank) throw new Error("Cannot find bank:/Music");
    return bank;
}

function musicBus() {
    return project().lookup("bus:/Music");
}

function routeToMusicBus(ev) {
    var bus = musicBus();
    if (bus && ev && ev.masterTrack && ev.masterTrack.mixerGroup) {
        ev.masterTrack.mixerGroup.output = bus;
    }
}

function getOrCreateFolder(name) {
    var folder = project().lookup("event:/Music/" + name);
    if (!folder) {
        folder = project().create("EventFolder");
        folder.name = name;
        folder.folder = musicRootFolder();
    }
    return folder;
}

function addOrGetParam(evObj, def) {
    var preset = project().lookup("parameter:/" + def.name);
    var proxy = preset ? evObj.addGameParameter(preset) : evObj.addGameParameter(def);
    return proxy.preset ? (proxy.preset.parameter ? proxy.preset.parameter : proxy.preset) : proxy;
}

function automatePoints(automatable, propName, paramObj, points) {
    var automator = automatable.addAutomator(propName);
    var curve = automator.addAutomationCurve(paramObj);
    for (var i = 0; i < points.length; i++) {
        curve.addAutomationPoint(points[i][0], points[i][1]);
    }
    return curve;
}

function addStem(ev, audioDir, trackName, fileName) {
    var af = project().importAudioFile(audioDir + fileName);
    if (!af) throw new Error("Failed to import " + audioDir + fileName);
    var trk = ev.addGroupTrack(trackName);
    var snd = trk.addSound(ev.timeline, "SingleSound", 0, af.length);
    if (!snd) throw new Error("Failed to addSound for " + fileName);
    snd.audioFile = af;
    snd.looping = false;
    trk.mixerGroup.volume = 0.0;
    console.log("  Added [" + trackName + "] <- " + fileName + " (" + af.length.toFixed(2) + "s)");
    return trk;
}

function addRoleStem(ev, audioDir, trackName, fileName, popParam, tensionParam, warParam, ceremonyParam) {
    var trk = addStem(ev, audioDir, trackName, fileName);
    if (trackName === "Pulse") {
        automatePoints(trk.mixerGroup, "volume", popParam, FIVE_POP_PULSE_CURVE);
        automatePoints(trk.mixerGroup, "volume", tensionParam, TENSION_PULSE_CURVE);
        automatePoints(trk.mixerGroup, "volume", warParam, WAR_PULSE_CURVE);
    } else if (trackName === "Theme") {
        automatePoints(trk.mixerGroup, "volume", popParam, FIVE_POP_THEME_CURVE);
        automatePoints(trk.mixerGroup, "volume", ceremonyParam, CEREMONY_THEME_CURVE);
    } else if (trackName === "Color") {
        automatePoints(trk.mixerGroup, "volume", ceremonyParam, CEREMONY_COLOR_CURVE);
        try {
            var reverb = trk.mixerGroup.effectChain.addEffect("SFXReverbEffect");
            if (reverb) {
                reverb.decayTime = 2200;
                reverb.earlyDelay = 16;
                reverb.lateDelay = 48;
                reverb.HFDecayRatio = 62;
                reverb.wetLevel = -19;
                reverb.dryLevel = 0;
            }
        } catch (eColorReverb) {
            console.log("  Color reverb note: " + eColorReverb);
        }
    } else if (trackName === "Impact") {
        automatePoints(trk.mixerGroup, "volume", tensionParam, TENSION_IMPACT_CURVE);
        automatePoints(trk.mixerGroup, "volume", warParam, WAR_IMPACT_CURVE);
        automatePoints(trk.mixerGroup, "volume", ceremonyParam, CEREMONY_COLOR_CURVE);
        try {
            var impactReverb = trk.mixerGroup.effectChain.addEffect("SFXReverbEffect");
            if (impactReverb) {
                impactReverb.decayTime = 1600;
                impactReverb.earlyDelay = 10;
                impactReverb.lateDelay = 36;
                impactReverb.HFDecayRatio = 54;
                impactReverb.wetLevel = -22;
                impactReverb.dryLevel = 0;
            }
        } catch (eImpactReverb) {
            console.log("  Impact reverb note: " + eImpactReverb);
        }
    }
    return trk;
}

// cfg: { folder, audioDir, prefix (file prefix incl. trailing underscore), introSec, loopSec, loopCount, fiveStem }
function buildSuite(cfg) {
    var P = project();
    var eventPath = "event:/Music/" + cfg.folder + "/Suite";
    var existing = P.lookup(eventPath);
    if (existing) {
        console.log("Removing existing " + eventPath + " for clean rebuild...");
        P.deleteObject(existing);
    }
    var ev = P.workspace.addEvent("Suite", false);
    ev.folder = getOrCreateFolder(cfg.folder);
    console.log("Created event: " + ev.getPath());

    var popParam = addOrGetParam(ev, { name: "Population", type: P.parameterType.User, min: 0.0, max: 1.0 });
    var zoomParam = addOrGetParam(ev, { name: "CameraZoom", type: P.parameterType.User, min: 0.0, max: 1.0 });
    var loopCount = cfg.loopCount || 3;
    var sectionParam = addOrGetParam(ev, { name: "LoopSection", type: P.parameterType.UserDiscrete, min: 0, max: loopCount });
    var tensionParam = addOrGetParam(ev, { name: "Tension", type: P.parameterType.User, min: 0.0, max: 1.0 });
    var warParam = addOrGetParam(ev, { name: "War", type: P.parameterType.User, min: 0.0, max: 1.0 });
    var ceremonyParam = addOrGetParam(ev, { name: "Ceremony", type: P.parameterType.User, min: 0.0, max: 1.0 });
    var stateParam = addOrGetParam(ev, { name: "MusicState", type: P.parameterType.UserDiscrete, min: 0, max: 4 });
    var activityParam = addOrGetParam(ev, { name: "Activity", type: P.parameterType.User, min: 0.0, max: 1.0 });
    try {
        popParam.initialValue = 0.0;
        popParam.seekSpeed = 0.35;
        zoomParam.initialValue = 0.5;
        zoomParam.seekSpeed = 0.65;
        sectionParam.initialValue = 0;
        // Quantize loop selection over a short musical hand-off. Runtime calls
        // that do not explicitly request a seek then change at the next region
        // boundary instead of hard-cutting the active phrase.
        sectionParam.seekSpeed = 0.85;
        tensionParam.initialValue = 0.0;
        warParam.initialValue = 0.0;
        ceremonyParam.initialValue = 0.0;
        stateParam.initialValue = 0;
        activityParam.initialValue = 0.0;
        activityParam.seekSpeed = 0.5;
    } catch (eParam) {
        console.log("  parameter property note: " + eParam);
    }

    addStem(ev, cfg.audioDir, "Base_Core", cfg.prefix + "base_core.wav");

    if (cfg.fiveStem) {
        addRoleStem(ev, cfg.audioDir, "Pulse", cfg.prefix + "pulse.wav", popParam, tensionParam, warParam, ceremonyParam);
        addRoleStem(ev, cfg.audioDir, "Theme", cfg.prefix + "theme.wav", popParam, tensionParam, warParam, ceremonyParam);
        addRoleStem(ev, cfg.audioDir, "Color", cfg.prefix + "color.wav", popParam, tensionParam, warParam, ceremonyParam);
        addRoleStem(ev, cfg.audioDir, "Impact", cfg.prefix + "impact.wav", popParam, tensionParam, warParam, ceremonyParam);
    } else {
        var trkRhythm = addStem(ev, cfg.audioDir, "Pop_Rhythm", cfg.prefix + "pop_rhythm.wav");
        automatePoints(trkRhythm.mixerGroup, "volume", popParam, POP_RHYTHM_CURVE);
        automatePoints(trkRhythm.mixerGroup, "volume", zoomParam, POP_RHYTHM_ZOOM_CURVE);
        automatePoints(trkRhythm.mixerGroup, "volume", tensionParam, LEGACY_TENSION_RHYTHM_CURVE);

        var trkChorus = addStem(ev, cfg.audioDir, "Pop_Chorus", cfg.prefix + "pop_chorus.wav");
        automatePoints(trkChorus.mixerGroup, "volume", popParam, POP_CHORUS_CURVE);
        automatePoints(trkChorus.mixerGroup, "volume", tensionParam, LEGACY_TENSION_CHORUS_CURVE);
    }

    var trkClose = addStem(ev, cfg.audioDir, "Zoom_Close", cfg.prefix + "zoom_close.wav");
    automatePoints(trkClose.mixerGroup, "volume", zoomParam, ZOOM_CLOSE_CURVE);

    var trkFar = addStem(ev, cfg.audioDir, "Zoom_Far", cfg.prefix + "zoom_far.wav");
    automatePoints(trkFar.mixerGroup, "volume", zoomParam, ZOOM_FAR_CURVE);

    try {
        var comp = ev.masterTrack.mixerGroup.effectChain.addEffect("CompressorEffect");
        if (comp) {
            comp.threshold = -18;
            comp.ratio = 1.5;
            comp.attackTime = 30;
        }
        var eq = ev.masterTrack.mixerGroup.effectChain.addEffect("ThreeEQEffect");
        if (eq) {
            automatePoints(eq, "highGain", zoomParam, EQ_HIGH_CURVE);
            automatePoints(eq, "lowGain", zoomParam, EQ_LOW_CURVE);
        }
    } catch (eEq) {
        console.log("  ThreeEQEffect note: " + eEq);
    }

    var loopA = cfg.introSec;
    var loopB = cfg.introSec + cfg.loopSec;
    var loopC = cfg.introSec + 2.0 * cfg.loopSec;

    var mt = ev.addMarkerTrack();
    if (cfg.bpm && cfg.bpm > 0) {
        try {
            mt.addTempoMarker(0.0, cfg.bpm, cfg.timeSigNum || 4, cfg.timeSigDen || 4);
        } catch (eTempo) {
            console.log("  TempoMarker note: " + eTempo);
        }
    }
    mt.addNamedMarker("Intro_Start", 0.0);
    mt.addNamedMarker("Loop_A_Start", loopA);
    mt.addNamedMarker("Loop_B_Start", loopB);
    mt.addNamedMarker("Loop_C_Start", loopC);
    var regFull = mt.addRegion(loopA, loopCount * cfg.loopSec, "Loop_All_ABC", P.regionLoopMode.Looping);
    regFull.addParameterCondition(sectionParam, 0, 0);

    var mtSub = ev.addMarkerTrack();
    for (var i = 0; i < loopCount; i++) {
        var start = loopA + i * cfg.loopSec;
        var label = i < 3 ? ["Loop_A_Only", "Loop_B_Only", "Loop_C_Only"][i] : "Loop_" + (i + 1) + "_Only";
        mtSub.addRegion(start, cfg.loopSec, label, P.regionLoopMode.Looping).addParameterCondition(sectionParam, i + 1, i + 1);
    }

    routeToMusicBus(ev);
    ev.relationships.banks.add(musicBank());
    return ev;
}

// Build an AoE4-style horizontal re-sequencing suite with quantized Transition Regions
// and dedicated interlude/bridge Transition Timelines (no raw fade-out hard cuts).
// cfg: {
//   folder, audioDir, bpm, timeSigNum, timeSigDen,
//   introFile, sections: [{ state, name, file, loopSec }],
//   interludes: [{ fromState, toState, file, lengthSec, quantizeInterval }],
//   zoomCloseFile, zoomFarFile, bankName
// }
function buildAdaptiveInterludeSuite(cfg) {
    var P = project();
    var eventPath = "event:/Music/" + cfg.folder + "/Suite";
    var existing = P.lookup(eventPath);
    if (existing) {
        console.log("Removing existing " + eventPath + " for v4 interlude rebuild...");
        P.deleteObject(existing);
    }
    var ev = P.workspace.addEvent("Suite", false);
    ev.folder = getOrCreateFolder(cfg.folder);
    console.log("Created v4 adaptive interlude suite: " + ev.getPath());

    var popParam = addOrGetParam(ev, { name: "Population", type: P.parameterType.User, min: 0.0, max: 1.0 });
    var zoomParam = addOrGetParam(ev, { name: "CameraZoom", type: P.parameterType.User, min: 0.0, max: 1.0 });
    var sectionParam = addOrGetParam(ev, { name: "LoopSection", type: P.parameterType.UserDiscrete, min: 0, max: 3 });
    var tensionParam = addOrGetParam(ev, { name: "Tension", type: P.parameterType.User, min: 0.0, max: 1.0 });
    var warParam = addOrGetParam(ev, { name: "War", type: P.parameterType.User, min: 0.0, max: 1.0 });
    var ceremonyParam = addOrGetParam(ev, { name: "Ceremony", type: P.parameterType.User, min: 0.0, max: 1.0 });
    var stateParam = addOrGetParam(ev, { name: "MusicState", type: P.parameterType.UserDiscrete, min: 0, max: 4 });
    var activityParam = addOrGetParam(ev, { name: "Activity", type: P.parameterType.User, min: 0.0, max: 1.0 });

    try {
        popParam.initialValue = 0.0;
        popParam.seekSpeed = 0.35;
        zoomParam.initialValue = 0.5;
        zoomParam.seekSpeed = 0.65;
        sectionParam.initialValue = 0;
        tensionParam.initialValue = 0.0;
        warParam.initialValue = 0.0;
        ceremonyParam.initialValue = 0.0;
        stateParam.initialValue = 0;
        activityParam.initialValue = 0.0;
        activityParam.seekSpeed = 0.5;
    } catch (eParam) {
        console.log("  v4 parameter note: " + eParam);
    }

    var trkScore = ev.addGroupTrack("Score_Main");
    var trkInterlude = ev.addGroupTrack("Interlude_Bridge");
    trkScore.mixerGroup.volume = 0.0;
    trkInterlude.mixerGroup.volume = 0.0;

    var mt = ev.addMarkerTrack();
    var tm = P.create("TempoMarker");
    tm.position = 0.0;
    tm.tempo = cfg.bpm || 92;
    tm.timeSignatureNumerator = cfg.timeSigNum || 4;
    tm.timeSignatureDenominator = cfg.timeSigDen || 4;
    tm.timeline = ev.timeline;
    tm.markerTrack = mt;
    mt.addNamedMarker("Intro_Start", 0.0);

    var cursor = 0.0;
    if (cfg.introFile) {
        var introAf = P.importAudioFile(cfg.audioDir + cfg.introFile);
        if (!introAf) throw new Error("Failed to import intro " + cfg.introFile);
        var introLen = cfg.introLengthSec || introAf.length;
        var introSnd = trkScore.addSound(ev.timeline, "SingleSound", 0.0, introLen);
        introSnd.audioFile = introAf;
        introSnd.looping = false;
        cursor = introLen;
    }

    var sectionBounds = {};
    var sectionMarkers = {};
    var mtSub = ev.addMarkerTrack();
    for (var i = 0; i < cfg.sections.length; i++) {
        var sec = cfg.sections[i];
        var af = P.importAudioFile(cfg.audioDir + sec.file);
        if (!af) throw new Error("Failed to import section " + sec.file);
        var secLen = sec.loopSec || af.length;
        var snd = trkScore.addSound(ev.timeline, "SingleSound", cursor, secLen);
        snd.audioFile = af;
        snd.looping = false;

        var destMarker = mt.addNamedMarker("State_" + sec.name, cursor);
        if (i === 0) mt.addNamedMarker("Loop_A_Start", cursor);
        if (i === 1) mt.addNamedMarker("Loop_B_Start", cursor);
        if (i === 2) mt.addNamedMarker("Loop_C_Start", cursor);

        var loopReg = mt.addRegion(cursor, secLen, "Loop_" + sec.name, P.regionLoopMode.Looping);
        loopReg.addParameterCondition(stateParam, sec.state, sec.state);
        loopReg.addParameterCondition(sectionParam, 0, 0);

        if (i < 3) {
            var subLabel = ["Loop_A_Only", "Loop_B_Only", "Loop_C_Only"][i];
            mtSub.addRegion(cursor, secLen, subLabel, P.regionLoopMode.Looping)
                .addParameterCondition(sectionParam, i + 1, i + 1);
        }

        sectionBounds[sec.state] = { start: cursor, length: secLen, name: sec.name };
        sectionMarkers[sec.state] = destMarker;
        cursor += secLen;
    }

    // Wire quantized Transition Regions with dedicated Transition Timelines (interludes).
    var mtTrans = ev.addMarkerTrack();
    var interludes = cfg.interludes || [];
    for (var k = 0; k < interludes.length; k++) {
        var it = interludes[k];
        var src = sectionBounds[it.fromState];
        var dstMarker = sectionMarkers[it.toState];
        if (!src || !dstMarker) continue;
        var transReg = P.create("TransitionRegion");
        transReg.position = src.start;
        transReg.length = src.length;
        transReg.timeline = ev.timeline;
        transReg.markerTrack = mtTrans;
        transReg.destination = dstMarker;
        transReg.quantizationInterval = it.quantizeInterval || 5;
        transReg.addParameterCondition(stateParam, it.toState, it.toState);
        transReg.addParameterCondition(sectionParam, 0, 0);
        if (it.file) {
            var itAf = P.importAudioFile(cfg.audioDir + it.file);
            if (itAf) {
                var tl = P.create("TransitionTimeline");
                var tlLen = it.lengthSec || itAf.length;
                tl.length = tlLen;
                transReg.transitionTimeline = tl;
                var bridgeSnd = trkInterlude.addSound(tl, "SingleSound", 0.0, tlLen);
                bridgeSnd.audioFile = itAf;
                bridgeSnd.looping = false;
            }
        }
    }

    // Optional camera-zoom ambience beds.
    if (cfg.zoomCloseFile) {
        var trkClose = addStem(ev, cfg.audioDir, "Zoom_Close", cfg.zoomCloseFile);
        automatePoints(trkClose.mixerGroup, "volume", zoomParam, ZOOM_CLOSE_CURVE);
    }
    if (cfg.zoomFarFile) {
        var trkFar = addStem(ev, cfg.audioDir, "Zoom_Far", cfg.zoomFarFile);
        automatePoints(trkFar.mixerGroup, "volume", zoomParam, ZOOM_FAR_CURVE);
    }

    try {
        var eq = ev.masterTrack.mixerGroup.effectChain.addEffect("ThreeEQEffect");
        if (eq) {
            automatePoints(eq, "highGain", zoomParam, EQ_HIGH_CURVE);
            automatePoints(eq, "lowGain", zoomParam, EQ_LOW_CURVE);
        }
    } catch (eEq) {
        console.log("  v4 EQ note: " + eEq);
    }

    routeToMusicBus(ev);
    var targetBank = null;
    if (cfg.bankName) {
        targetBank = P.lookup("bank:/" + cfg.bankName);
        if (!targetBank) {
            targetBank = P.create("Bank");
            targetBank.name = cfg.bankName;
            targetBank.folder = P.workspace.masterBankFolder;
            console.log("Created new FMOD bank: bank:/" + cfg.bankName);
        }
    }
    ev.relationships.banks.add(targetBank || musicBank());
    return ev;
}

// Build a Civilization-style multi-track era playlist + independent situation score suite
// with smooth crossfade Transition Timelines between states (Explore Playlist <-> Prosperity/Tension/War).
function buildPlaylistAdaptiveSuite(cfg) {
    var P = project();
    var eventPath = "event:/Music/" + cfg.folder + "/Suite";
    var existing = P.lookup(eventPath);
    if (existing) {
        console.log("Removing existing " + eventPath + " for v5 playlist rebuild...");
        P.deleteObject(existing);
    }
    var ev = P.workspace.addEvent("Suite", false);
    ev.folder = getOrCreateFolder(cfg.folder);
    console.log("Created v5 playlist adaptive suite: " + ev.getPath());

    var popParam = addOrGetParam(ev, { name: "Population", type: P.parameterType.User, min: 0.0, max: 1.0 });
    var zoomParam = addOrGetParam(ev, { name: "CameraZoom", type: P.parameterType.User, min: 0.0, max: 1.0 });
    var sectionParam = addOrGetParam(ev, { name: "LoopSection", type: P.parameterType.UserDiscrete, min: 0, max: 3 });
    var tensionParam = addOrGetParam(ev, { name: "Tension", type: P.parameterType.User, min: 0.0, max: 1.0 });
    var warParam = addOrGetParam(ev, { name: "War", type: P.parameterType.User, min: 0.0, max: 1.0 });
    var ceremonyParam = addOrGetParam(ev, { name: "Ceremony", type: P.parameterType.User, min: 0.0, max: 1.0 });
    var stateParam = addOrGetParam(ev, { name: "MusicState", type: P.parameterType.UserDiscrete, min: 0, max: 4 });
    var activityParam = addOrGetParam(ev, { name: "Activity", type: P.parameterType.User, min: 0.0, max: 1.0 });
    var exploreEntryParam = addOrGetParam(ev, { name: "ExploreEntry", type: P.parameterType.UserDiscrete, min: 0, max: 2 });

    try {
        popParam.initialValue = 0.0;
        popParam.seekSpeed = 0.35;
        zoomParam.initialValue = 0.5;
        zoomParam.seekSpeed = 0.65;
        sectionParam.initialValue = 0;
        tensionParam.initialValue = 0.0;
        warParam.initialValue = 0.0;
        ceremonyParam.initialValue = 0.0;
        stateParam.initialValue = 0;
        activityParam.initialValue = 0.0;
        activityParam.seekSpeed = 0.5;
        exploreEntryParam.initialValue = 0;
    } catch (eParam) {
        console.log("  v5 parameter note: " + eParam);
    }

    var trkScore = ev.addGroupTrack("Score_Main");
    trkScore.mixerGroup.volume = 0.0;

    var mt = ev.addMarkerTrack();
    var mtSub = ev.addMarkerTrack();
    var mtTrans = ev.addMarkerTrack();
    var tm = P.create("TempoMarker");
    tm.position = 0.0;
    tm.tempo = cfg.bpm || 80;
    tm.timeSignatureNumerator = 4;
    tm.timeSignatureDenominator = 4;
    tm.timeline = ev.timeline;
    tm.markerTrack = mt;
    mt.addNamedMarker("Intro_Start", 0.0);

    function makeFadeCurve(entityName, startPos, startVal, endPos, endVal) {
        var curve = P.create(entityName);
        var p0 = P.create("AutomationPoint");
        p0.position = startPos;
        p0.value = startVal;
        var p1 = P.create("AutomationPoint");
        p1.position = endPos;
        p1.value = endVal;
        curve.startPoint = p0;
        curve.endPoint = p1;
        return curve;
    }

    var overlap = 2.0;
    var cursor = 0.0;
    var exploreTracks = cfg.exploreTracks || [];
    var exploreStart = 0.0;
    var exploreMarker = mt.addNamedMarker("State_Explore", 0.0);
    var exploreEntryMarkers = [];

    for (var i = 0; i < exploreTracks.length; i++) {
        var tr = exploreTracks[i];
        var af = P.importAudioFile(cfg.audioDir + tr.file);
        if (!af) throw new Error("Failed to import explore track " + tr.file);
        var trLen = tr.durationSec || af.length;
        var snd = trkScore.addSound(ev.timeline, "SingleSound", cursor, trLen);
        snd.audioFile = af;
        snd.looping = false;

        if (i > 0) {
            snd.fadeInCurve = makeFadeCurve("FadeCurve", cursor, 0.0, cursor + Math.min(overlap, trLen * 0.25), 1.0);
        }
        if (i < exploreTracks.length - 1) {
            snd.fadeOutCurve = makeFadeCurve("FadeCurve", cursor + Math.max(0.0, trLen - overlap), 1.0, cursor + trLen, 0.0);
        }

        if (i === 0) exploreEntryMarkers.push(mt.addNamedMarker("Loop_A_Start", cursor));
        if (i === 1) exploreEntryMarkers.push(mt.addNamedMarker("Loop_B_Start", cursor));
        if (i === 2) exploreEntryMarkers.push(mt.addNamedMarker("Loop_C_Start", cursor));

        if (i < 3) {
            var subLabel = ["Loop_A_Only", "Loop_B_Only", "Loop_C_Only"][i];
            mtSub.addRegion(cursor, trLen, subLabel, P.regionLoopMode.Looping)
                .addParameterCondition(sectionParam, i + 1, i + 1);
        }
        if (i < exploreTracks.length - 1) {
            cursor += Math.max(1.0, trLen - overlap);
        } else {
            cursor += trLen;
        }
    }

    var exploreTotalLen = Math.max(1.0, cursor - exploreStart);
    var exploreLoop = mt.addRegion(exploreStart, exploreTotalLen, "Loop_Explore_Playlist", P.regionLoopMode.Looping);
    exploreLoop.addParameterCondition(stateParam, 0, 0);
    exploreLoop.addParameterCondition(sectionParam, 0, 0);

    var stateBounds = {};
    var stateMarkers = {};
    stateBounds[0] = { start: exploreStart, length: exploreTotalLen, name: "Explore" };
    stateMarkers[0] = exploreMarker;

    var sitGap = 1.0;
    cursor += sitGap;
    var sitTracks = cfg.situationTracks || [];
    for (var s = 0; s < sitTracks.length; s++) {
        var st = sitTracks[s];
        var saf = P.importAudioFile(cfg.audioDir + st.file);
        if (!saf) throw new Error("Failed to import situation track " + st.file);
        var sLen = st.durationSec || saf.length;
        var sSnd = trkScore.addSound(ev.timeline, "SingleSound", cursor, sLen);
        sSnd.audioFile = saf;
        sSnd.looping = false;

        var sMarker = mt.addNamedMarker("State_" + st.name, cursor);
        var sLoop = mt.addRegion(cursor, sLen, "Loop_" + st.name, P.regionLoopMode.Looping);
        sLoop.addParameterCondition(stateParam, st.state, st.state);
        sLoop.addParameterCondition(sectionParam, 0, 0);

        stateBounds[st.state] = { start: cursor, length: sLen, name: st.name };
        stateMarkers[st.state] = sMarker;

        // Share Prosperity as Ceremony (state 4) when no separate ceremony track is provided.
        if (st.state === 1 && !stateMarkers[4]) {
            var cLoop = mtSub.addRegion(cursor, sLen, "Loop_Ceremony", P.regionLoopMode.Looping);
            cLoop.addParameterCondition(stateParam, 4, 4);
            cLoop.addParameterCondition(sectionParam, 0, 0);
            stateBounds[4] = { start: cursor, length: sLen, name: "Ceremony" };
            stateMarkers[4] = sMarker;
        }
        cursor += sLen + sitGap;
    }

    // Wire true 2.8s crossfade Transition Regions between all MusicStates
    // (source fades out smoothly while destination fades in — never a silent gap or hard cut).
    // Returning to Explore (state 0) routes through ExploreEntry (0/1/2) so the playlist
    // rotates across Loop_A/B/C instead of always restarting track 1 at 0.0s.
    var xfadeLen = 2.8;
    function addCrossfadeTransition(srcBound, dstMarker, toStateVal, entryIdx) {
        var transReg = P.create("TransitionRegion");
        transReg.position = srcBound.start;
        transReg.length = srcBound.length;
        transReg.timeline = ev.timeline;
        transReg.markerTrack = mtTrans;
        transReg.destination = dstMarker;
        transReg.quantizationInterval = 0; // Immediate smooth crossfade on state change
        transReg.addParameterCondition(stateParam, toStateVal, toStateVal);
        transReg.addParameterCondition(sectionParam, 0, 0);
        if (entryIdx !== null && entryIdx !== undefined) {
            transReg.addParameterCondition(exploreEntryParam, entryIdx, entryIdx);
        }
        var tl = P.create("TransitionTimeline");
        tl.length = xfadeLen;
        transReg.transitionTimeline = tl;

        var srcSnd = trkScore.addSound(tl, "TransitionSourceSound", 0.0, xfadeLen);
        var dstSnd = trkScore.addSound(tl, "TransitionDestinationSound", 0.0, xfadeLen);

        var foCurve = makeFadeCurve("TransitionSourceFadeOutCurve", 0.0, 1.0, xfadeLen, 0.0);
        foCurve.relatedModule = dstSnd;
        srcSnd.fadeOutCurve = foCurve;

        var fiCurve = makeFadeCurve("TransitionDestinationFadeInCurve", 0.0, 0.0, xfadeLen, 1.0);
        fiCurve.relatedModule = srcSnd;
        dstSnd.fadeInCurve = fiCurve;
    }

    var allStates = [0, 1, 2, 3, 4];
    for (var a = 0; a < allStates.length; a++) {
        var fromSt = allStates[a];
        var src = stateBounds[fromSt];
        if (!src) continue;
        for (var b = 0; b < allStates.length; b++) {
            var toSt = allStates[b];
            if (fromSt === toSt) continue;
            var dstMarker = stateMarkers[toSt];
            if (!dstMarker) continue;
            if (fromSt === 1 && toSt === 4) continue;
            if (fromSt === 4 && toSt === 1) continue;
            if (toSt === 0 && exploreEntryMarkers.length >= 2) {
                for (var eIdx = 0; eIdx < exploreEntryMarkers.length; eIdx++) {
                    addCrossfadeTransition(src, exploreEntryMarkers[eIdx], 0, eIdx);
                }
            } else {
                addCrossfadeTransition(src, dstMarker, toSt, null);
            }
        }
    }

    // Master ADSR envelope so starting/stopping the suite (ALLOWFADEOUT) never hard-cuts.
    try {
        var adsr = ev.masterTrack.mixerGroup.addModulator("ADSRModulator", "volume");
        if (adsr) {
            adsr.initialValue = -80.0;
            adsr.peakValue = 0.0;
            adsr.sustainValue = 0.0;
            adsr.finalValue = -80.0;
            adsr.attackTime = 350;
            adsr.releaseTime = 1800;
        }
    } catch (eAdsr) {
        console.log("  v5 ADSR note: " + eAdsr);
    }

    if (cfg.zoomCloseFile) {
        var trkClose = addStem(ev, cfg.audioDir, "Zoom_Close", cfg.zoomCloseFile);
        automatePoints(trkClose.mixerGroup, "volume", zoomParam, ZOOM_CLOSE_CURVE);
    }
    if (cfg.zoomFarFile) {
        var trkFar = addStem(ev, cfg.audioDir, "Zoom_Far", cfg.zoomFarFile);
        automatePoints(trkFar.mixerGroup, "volume", zoomParam, ZOOM_FAR_CURVE);
    }
    try {
        var eq = ev.masterTrack.mixerGroup.effectChain.addEffect("ThreeEQEffect");
        if (eq) {
            automatePoints(eq, "highGain", zoomParam, EQ_HIGH_CURVE);
            automatePoints(eq, "lowGain", zoomParam, EQ_LOW_CURVE);
        }
    } catch (eEq) {
        console.log("  v5 EQ note: " + eEq);
    }

    routeToMusicBus(ev);
    var targetBank = null;
    if (cfg.bankName) {
        targetBank = P.lookup("bank:/" + cfg.bankName);
        if (!targetBank) {
            targetBank = P.create("Bank");
            targetBank.name = cfg.bankName;
            targetBank.folder = P.workspace.masterBankFolder;
            console.log("Created new FMOD bank: bank:/" + cfg.bankName);
        }
    }
    ev.relationships.banks.add(targetBank || musicBank());
    return ev;
}

function buildTransition(eventName, audioPath) {
    var P = project();
    var fullPath = "event:/Music/Transition/" + eventName;
    var existing = P.lookup(fullPath);
    if (existing) {
        console.log("Removing existing " + fullPath + " for clean rebuild...");
        P.deleteObject(existing);
    }
    var ev = P.workspace.addEvent(eventName, false);
    ev.folder = getOrCreateFolder("Transition");
    var af = P.importAudioFile(audioPath);
    if (!af) throw new Error("Failed to import " + audioPath);
    var trk = ev.addGroupTrack("Era_Transition_Fanfare");
    var snd = trk.addSound(ev.timeline, "SingleSound", 0, af.length);
    snd.audioFile = af;
    snd.looping = false;
    trk.mixerGroup.volume = 0.0;
    routeToMusicBus(ev);
    ev.relationships.banks.add(musicBank());
    console.log("Created transition event: " + ev.getPath() + " (" + af.length.toFixed(2) + "s)");
    return ev;
}

module.exports = {
    buildSuite: buildSuite,
    buildAdaptiveInterludeSuite: buildAdaptiveInterludeSuite,
    buildPlaylistAdaptiveSuite: buildPlaylistAdaptiveSuite,
    buildTransition: buildTransition,
};
