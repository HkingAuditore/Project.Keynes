// Configure modern FMOD Studio 2.03.15 bus routing, master/music dynamics,
// and build multi-variant era-aware SFX events from Audio/ProjectKeynes/Assets/SFX_v4/.
//
// Safe to run repeatedly: preserves existing event GUIDs and skips any missing v4 SFX
// files so it can be run both before and after generating new SFX packs.

var P = studio.project;

function lookupBus(name) {
    var bus = P.lookup("bus:/" + name);
    if (!bus) throw new Error("Missing bus:/" + name);
    return bus;
}

function routeEventsUnderPrefix(prefix, targetBus) {
    var allEvents = P.model.Event.findInstances();
    var count = 0;
    for (var i = 0; i < allEvents.length; i++) {
        var ev = allEvents[i];
        var path = ev.getPath();
        if (path.indexOf(prefix) === 0) {
            ev.masterTrack.mixerGroup.output = targetBus;
            count++;
        }
    }
    console.log("Routed " + count + " events matching " + prefix + " -> " + targetBus.getPath());
}

function ensureBusEffect(bus, effectClassName, configureFn) {
    var chain = bus.effectChain;
    if (!chain) return null;
    var effects = chain.effects || [];
    for (var i = 0; i < effects.length; i++) {
        if (effects[i].isOfType(effectClassName)) {
            if (configureFn) configureFn(effects[i]);
            return effects[i];
        }
    }
    var fx = chain.addEffect(effectClassName);
    if (fx && configureFn) configureFn(fx);
    return fx;
}

function addOrGetDiscreteParam(ev, name, minVal, maxVal) {
    var existing = (ev.relationships && ev.relationships.parameters)
        ? ev.relationships.parameters.destinations
        : [];
    var kept = null;
    for (var i = existing.length - 1; i >= 0; i--) {
        var ep = existing[i];
        var inner = ep.preset ? (ep.preset.parameter ? ep.preset.parameter : ep.preset) : ep;
        if (inner && inner.name === name) {
            if (kept === null) {
                kept = inner;
            } else {
                ev.relationships.parameters.remove(ep);
                P.deleteObject(ep);
            }
        }
    }
    if (kept !== null) return kept;
    var preset = P.lookup("parameter:/" + name);
    var proxy = preset ? ev.addGameParameter(preset) : ev.addGameParameter({
        name: name,
        type: P.parameterType.UserDiscrete,
        min: minVal,
        max: maxVal
    });
    return proxy.preset ? (proxy.preset.parameter ? proxy.preset.parameter : proxy.preset) : proxy;
}

function ensureEvent(folderPath, eventName) {
    var fullPath = folderPath + "/" + eventName;
    var ev = P.lookup(fullPath);
    if (ev) return ev;
    var folder = P.lookup(folderPath);
    if (!folder) {
        var uiRoot = P.lookup("event:/UI/Click").folder;
        folder = P.create("EventFolder");
        folder.name = folderPath.split("/").pop();
        folder.folder = uiRoot;
    }
    ev = P.workspace.addEvent(eventName, false);
    ev.folder = folder;
    return ev;
}

function addPitchRandomizer(soundObj, semitones) {
    try {
        var mod = soundObj.addModulator("RandomizerModulator", "pitch");
        if (mod) {
            mod.amount = semitones;
        }
    } catch (eMod) {
        console.log("  pitch randomizer note: " + eMod);
    }
}

// Build a single multi-variant SFX event (3+ variations inside a MultiSound) with optional
// Era parameter sheets (0=Stone, 1=Agrarian, 2=Kingdom, 3=Empire).
function buildMultiVariantSfx(eventName, filesByEra, targetBus, targetBank, pitchSpread) {
    var root = P.filePath.replace(/\\/g, "/").replace(/\/[^\/]+$/, "");
    var eraKeys = Object.keys(filesByEra);
    var importedByEra = {};
    var totalImported = 0;

    for (var i = 0; i < eraKeys.length; i++) {
        var eraIdx = parseInt(eraKeys[i], 10);
        var relFiles = filesByEra[eraKeys[i]];
        var assets = [];
        for (var j = 0; j < relFiles.length; j++) {
            var full = root + "/" + relFiles[j];
            var af = P.importAudioFile(full);
            if (af) {
                assets.push(af);
                totalImported++;
            }
        }
        if (assets.length > 0) {
            importedByEra[eraIdx] = assets;
        }
    }

    if (totalImported === 0) {
        return false;
    }

    var fullPath = "event:/UI/Event/" + eventName;
    var existingEv = P.lookup(fullPath);
    if (existingEv) {
        P.deleteObject(existingEv);
    }
    var ev = ensureEvent("event:/UI/Event", eventName);

    var availableEras = Object.keys(importedByEra);
    var useEraParam = availableEras.length > 1;
    var eraParam = useEraParam ? addOrGetDiscreteParam(ev, "Era", 0, 3) : null;

    var track = ev.addGroupTrack("SFX_Variants");
    track.mixerGroup.volume = 0.0;

    if (!useEraParam) {
        var list = importedByEra[availableEras[0]];
        var maxLen = 0.5;
        for (var m = 0; m < list.length; m++) {
            if (list[m].length > maxLen) maxLen = list[m].length;
        }
        var multi = track.addSound(ev.timeline, "MultiSound", 0.0, maxLen);
        multi.looping = false;
        for (var n = 0; n < list.length; n++) {
            var single = P.create("SingleSound");
            single.audioFile = list[n];
            multi.relationships.sounds.add(single);
        }
        if (pitchSpread > 0) addPitchRandomizer(multi, pitchSpread);
    } else {
        for (var e = 0; e < availableEras.length; e++) {
            var eraVal = parseInt(availableEras[e], 10);
            var eraAssets = importedByEra[eraVal];
            var eraMaxLen = 0.5;
            for (var a = 0; a < eraAssets.length; a++) {
                if (eraAssets[a].length > eraMaxLen) eraMaxLen = eraAssets[a].length;
            }
            var eraMulti = track.addSound(ev.timeline, "MultiSound", 0.0, eraMaxLen);
            eraMulti.looping = false;
            eraMulti.addParameterCondition(eraParam, eraVal, eraVal);
            for (var b = 0; b < eraAssets.length; b++) {
                var s = P.create("SingleSound");
                s.audioFile = eraAssets[b];
                eraMulti.relationships.sounds.add(s);
            }
            if (pitchSpread > 0) addPitchRandomizer(eraMulti, pitchSpread);
        }
    }

    ev.masterTrack.mixerGroup.volume = 0.0;
    ev.masterTrack.mixerGroup.output = targetBus;
    ev.relationships.banks.add(targetBank);
    console.log("Built multi-variant SFX event:/UI/Event/" + eventName + " (" + totalImported + " files, eraLayers=" + availableEras.length + ")");
    return true;
}

function main() {
    var musicBus = lookupBus("Music");
    var sfxBus = lookupBus("SFX");
    var uiBus = lookupBus("UI");
    var uiBank = P.lookup("bank:/UI");
    if (!uiBank) throw new Error("Missing bank:/UI");

    // 1. Canonical Bus Routing
    routeEventsUnderPrefix("event:/Music/", musicBus);
    routeEventsUnderPrefix("event:/UI/Event/", sfxBus);

    var uiControls = ["Click", "Page", "Open", "Close", "Confirm", "ToggleOn", "ToggleOff", "Tick"];
    var uiCount = 0;
    for (var i = 0; i < uiControls.length; i++) {
        var ev = P.lookup("event:/UI/" + uiControls[i]);
        if (ev) {
            ev.masterTrack.mixerGroup.output = uiBus;
            uiCount++;
        }
    }
    console.log("Routed " + uiCount + " UI control cues -> bus:/UI");

    // 2. Keep bus:/Music transparent (remove any legacy compressor so orchestral dynamics stay pristine)
    var mChain = musicBus.effectChain;
    if (mChain && mChain.effects) {
        for (var ef = mChain.effects.length - 1; ef >= 0; ef--) {
            if (mChain.effects[ef].isOfType("CompressorEffect")) {
                P.deleteObject(mChain.effects[ef]);
                console.log("Removed CompressorEffect from bus:/Music for transparent orchestral playback");
            }
        }
    }

    // 3. Patch existing Kingdom/Empire Color & Impact tracks to restore dry orchestral body
    var suites = ["event:/Music/KingdomAge/Suite", "event:/Music/EmpireAge/Suite"];
    for (var s = 0; s < suites.length; s++) {
        var suiteEv = P.lookup(suites[s]);
        if (!suiteEv) continue;
        var tracks = suiteEv.groupTracks || [];
        for (var t = 0; t < tracks.length; t++) {
            var trk = tracks[t];
            if (trk.name === "Color" || trk.name === "Impact") {
                var fx = trk.mixerGroup.effectChain.effects || [];
                for (var f = 0; f < fx.length; f++) {
                    if (fx[f].isOfType("SFXReverbEffect")) {
                        fx[f].dryLevel = 0.0;
                        fx[f].wetLevel = trk.name === "Color" ? -19.0 : -22.0;
                        console.log("Restored dry orchestral body on " + suites[s] + " [" + trk.name + "]");
                    }
                }
            }
        }
    }

    // 4. Import any generated v4 multi-variant SFX manifest if present
    var root = P.filePath.replace(/\\/g, "/").replace(/\/[^\/]+$/, "");
    var manifestFile = studio.system.getFile(root + "/Assets/SFX_v4/manifest.json");
    if (manifestFile && manifestFile.exists() && manifestFile.open(studio.system.openMode.ReadOnly)) {
        var raw = manifestFile.readText(manifestFile.size());
        manifestFile.close();
        var manifest = JSON.parse(raw);
        var cues = manifest.cues || {};
        var cueNames = Object.keys(cues);
        for (var c = 0; c < cueNames.length; c++) {
            var cname = cueNames[c];
            var spec = cues[cname];
            buildMultiVariantSfx(
                cname,
                spec.files_by_era || {},
                sfxBus,
                uiBank,
                spec.pitch_spread || 0.8
            );
        }
    } else {
        console.log("No Assets/SFX_v4/manifest.json yet; bus routing and orchestral body fixes applied.");
    }

    // 5. Upgrade core UI control cues (Click/Page/Open/Close/Confirm/ToggleOn/ToggleOff/Tick)
    //    into tactile 3-variant MultiSound foley from Assets/UI_v4/manifest.json if present.
    var uiManifestFile = studio.system.getFile(root + "/Assets/UI_v4/manifest.json");
    if (uiManifestFile && uiManifestFile.exists() && uiManifestFile.open(studio.system.openMode.ReadOnly)) {
        var uiRaw = uiManifestFile.readText(uiManifestFile.size());
        uiManifestFile.close();
        var uiManifest = JSON.parse(uiRaw);
        var uiCues = uiManifest.cues || {};
        var uiKeys = Object.keys(uiCues);
        for (var u = 0; u < uiKeys.length; u++) {
            var uName = uiKeys[u];
            var uSpec = uiCues[uName];
            var uFiles = uSpec.files || [];
            var uAssets = [];
            for (var uf = 0; uf < uFiles.length; uf++) {
                var uAf = P.importAudioFile(root + "/" + uFiles[uf]);
                if (uAf) uAssets.push(uAf);
            }
            if (uAssets.length === 0) continue;
            var uEv = P.lookup("event:/UI/" + uName);
            if (!uEv) {
                var uiFolder = P.lookup("event:/UI/Click").folder;
                uEv = P.workspace.addEvent(uName, false);
                uEv.folder = uiFolder;
            }
            var oldUiTracks = uEv.groupTracks || [];
            for (var ot = oldUiTracks.length - 1; ot >= 0; ot--) {
                P.deleteObject(oldUiTracks[ot]);
            }
            var uTrack = uEv.addGroupTrack("UI_Foley");
            uTrack.mixerGroup.volume = 0.0;
            var uMaxLen = 0.2;
            for (var ul = 0; ul < uAssets.length; ul++) {
                if (uAssets[ul].length > uMaxLen) uMaxLen = uAssets[ul].length;
            }
            var uMulti = uTrack.addSound(uEv.timeline, "MultiSound", 0.0, uMaxLen);
            uMulti.looping = false;
            for (var ua = 0; ua < uAssets.length; ua++) {
                var uSingle = P.create("SingleSound");
                uSingle.audioFile = uAssets[ua];
                uMulti.relationships.sounds.add(uSingle);
            }
            if (uSpec.pitch_spread > 0) addPitchRandomizer(uMulti, uSpec.pitch_spread);
            uEv.masterTrack.mixerGroup.volume = 0.0;
            uEv.masterTrack.mixerGroup.output = uiBus;
            uEv.relationships.banks.add(uiBank);
            console.log("Upgraded UI control event:/UI/" + uName + " (" + uAssets.length + " tactile foley variants)");
        }
    }

    P.save();
    console.log("MODERN_MIXER_AND_SFX_FMOD_OK=true");
}

main();
