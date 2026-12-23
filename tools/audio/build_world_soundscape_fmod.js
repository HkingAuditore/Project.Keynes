// Build event:/Ambience/WorldSoundscape in FMOD Studio 2.03.15 from Assets/Ambience_v4/manifest.json.
//
// Features:
//   - 6 continuous looping BGS tracks (Ocean, Grassland, Mountain, Jungle, City, Road),
//     each driven smoothly by its own 0..1 parameter (AmbOcean..AmbRoad) with seekSpeed smoothing.
//   - 6 spatial ScattererSound detail tracks (waves/gulls, birds/gusts, hawk/scree, canopy/brook,
//     blacksmith/wagons, caravan/gravel) that trigger organically at randomized intervals with
//     subtle stereo spread whenever the biome is prominent and the camera is zoomed in.
//   - CameraZoom (0=close detail, 1=high globe overview) gently ducks ground-level details &
//     applies subtle high-cut airiness when zoomed far out so the overview never sounds cluttered.
//   - Packed into bank:/UI so it loads automatically across Desktop/HTML5/Mobile without
//     changing platform bank load manifests.

var P = studio.project;

function readJsonFile(path) {
    var f = studio.system.getFile(path);
    if (!f || !f.exists()) return null;
    if (!f.open(studio.system.openMode.ReadOnly)) return null;
    var text = f.readText(f.size());
    f.close();
    return JSON.parse(text);
}

function addOrGetContinuousParam(ev, name, initialVal, seekSpd) {
    var preset = P.lookup("parameter:/" + name);
    var proxy = preset ? ev.addGameParameter(preset) : ev.addGameParameter({
        name: name,
        type: P.parameterType.User,
        min: 0.0,
        max: 1.0
    });
    var param = proxy.preset ? (proxy.preset.parameter ? proxy.preset.parameter : proxy.preset) : proxy;
    try {
        param.initialValue = initialVal;
        if (seekSpd > 0) param.seekSpeed = seekSpd;
    } catch (e) {}
    return param;
}

function automatePoints(targetObj, propName, param, pts) {
    var track = targetObj.addAutomator(propName);
    var curve = track.addAutomationCurve(param);
    for (var i = 0; i < pts.length; i++) {
        curve.addAutomationPoint(pts[i][0], pts[i][1]);
    }
    return curve;
}

function ensureAmbienceFolder() {
    var existing = P.lookup("event:/Ambience");
    if (existing) return existing;
    var f = P.create("EventFolder");
    f.name = "Ambience";
    f.folder = P.workspace.masterEventFolder;
    return f;
}

function main() {
    var root = P.filePath.replace(/\\/g, "/").replace(/\/[^\/]+$/, "");
    var manifest = readJsonFile(root + "/Assets/Ambience_v4/manifest.json");
    if (!manifest || !manifest.biomes) {
        throw new Error("Missing Assets/Ambience_v4/manifest.json");
    }

    var eventPath = "event:/Ambience/WorldSoundscape";
    var oldEv = P.lookup(eventPath);
    if (oldEv) {
        console.log("Removing existing " + eventPath + " for clean rebuild...");
        P.deleteObject(oldEv);
    }

    var ev = P.workspace.addEvent("WorldSoundscape", false);
    ev.folder = ensureAmbienceFolder();

    var zoomParam = addOrGetContinuousParam(ev, "CameraZoom", 0.5, 0.8);
    var sfxBus = P.lookup("bus:/SFX") || P.lookup("bus:/Master");
    var uiBank = P.lookup("bank:/UI");
    if (!uiBank) throw new Error("Missing bank:/UI");

    var loopLen = 12.0;
    var mt = ev.addMarkerTrack();
    mt.addRegion(0.0, loopLen, "Ambience_Loop", P.regionLoopMode.Looping);

    var biomeKeys = Object.keys(manifest.biomes);
    // Ambience_v4 stems average -31..-40 dB (BGM is -19..-23 dB), kept restrained so ocean/wind
    // beds sit softly beneath music & UI. Runtime also applies AMBIENCE_GAIN_TRIM and an independent
    // ambience_volume slider until banks are rebuilt with these updated curves.
    var bgsCurve = [[0.00, -80.0], [0.03, -26.0], [0.18, -11.0], [0.55, -4.0], [1.00, 0.0]];
    var detailCurve = [[0.00, -80.0], [0.15, -30.0], [0.35, -11.0], [0.70, -3.5], [1.00, 0.0]];
    // Closer camera (CameraZoom -> 0.0) keeps the visible biome/city soundscape present without
    // overpowering the mix; zooming out to globe overview (CameraZoom -> 1.0) recedes smoothly.
    var masterZoomCurve = [[0.00, 0.0], [0.25, -2.5], [0.50, -6.5], [0.75, -13.0], [1.00, -24.0]];

    for (var i = 0; i < biomeKeys.length; i++) {
        var bKey = biomeKeys[i];
        var spec = manifest.biomes[bKey];
        var param = addOrGetContinuousParam(ev, spec.param, 0.0, 0.75);

        // 1. Continuous looping BGS bed
        var bgsPath = root + "/" + spec.bgs.file;
        var bgsAf = P.importAudioFile(bgsPath);
        if (!bgsAf) throw new Error("Failed to import BGS " + bgsPath);
        var trkBgs = ev.addGroupTrack("BGS_" + bKey);
        var bgsSnd = trkBgs.addSound(ev.timeline, "SingleSound", 0.0, loopLen);
        bgsSnd.audioFile = bgsAf;
        bgsSnd.looping = true;
        automatePoints(trkBgs.mixerGroup, "volume", param, bgsCurve);

        // 2. Spatial SoundScatterer one-shot details (randomized stereo spread + interval)
        var details = spec.details || [];
        if (details.length > 0) {
            var trkDet = ev.addGroupTrack("SE_" + bKey);
            var scat = trkDet.addSound(ev.timeline, "SoundScatterer", 0.0, loopLen);
            scat.looping = true;
            try {
                scat.minimumTimeBetweenSounds = 3800;
                scat.maximumTimeBetweenSounds = 10500;
                scat.minimumScatterDistance = 1.5;
                scat.maximumScatterDistance = 6.0;
                scat.polyphony = 2;
                scat.pitchRandomization = 1.2;
                scat.volumeRandomization = -4.0;
            } catch (eScat) {
                console.log("  scatterer prop note (" + bKey + "): " + eScat);
            }
            var playlist = scat.sound;
            if (!playlist) {
                playlist = P.create("MultiSound");
                scat.sound = playlist;
            }
            for (var d = 0; d < details.length; d++) {
                var dAf = P.importAudioFile(root + "/" + details[d].file);
                if (dAf && playlist) {
                    var single = P.create("SingleSound");
                    single.audioFile = dAf;
                    playlist.relationships.sounds.add(single);
                }
            }
            automatePoints(trkDet.mixerGroup, "volume", param, detailCurve);
        }
        console.log("Added spatial soundscape layer: " + bKey + " (param=" + spec.param + ")");
    }

    // Master zoom attenuation + gentle distant airiness EQ + smooth start/stop ADSR
    automatePoints(ev.masterTrack.mixerGroup, "volume", zoomParam, masterZoomCurve);
    try {
        var adsr = ev.masterTrack.mixerGroup.addModulator("ADSRModulator", "volume");
        if (adsr) {
            adsr.initialValue = -80.0;
            adsr.peakValue = 0.0;
            adsr.sustainValue = 0.0;
            adsr.finalValue = -80.0;
            adsr.attackTime = 800;
            adsr.releaseTime = 1200;
        }
    } catch (eAdsr) {}
    try {
        var eq = ev.masterTrack.mixerGroup.effectChain.addEffect("ThreeEQEffect");
        if (eq) {
            automatePoints(eq, "highGain", zoomParam, [[0.0, 1.5], [0.5, 0.0], [1.0, -5.0]]);
            automatePoints(eq, "lowGain", zoomParam, [[0.0, 0.5], [0.6, -1.0], [1.0, -3.5]]);
        }
    } catch (eEq) {}

    ev.masterTrack.mixerGroup.output = sfxBus;
    ev.relationships.banks.add(uiBank);
    P.save();
    console.log("WORLD_SOUNDSCAPE_FMOD_OK=true event=" + eventPath);
}

main();
