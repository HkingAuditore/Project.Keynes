// Compile generated v4 adaptive interlude music suites from Audio/ProjectKeynes/Assets/Music_v4/
// into FMOD Studio 2.03.15 using buildAdaptiveInterludeSuite (TempoMarker + quantized Transition Regions
// + Transition Timelines with dedicated musical interludes).
//
// Safe to run for any subset of eras that have Music_v4/<Era>/manifest.json generated.

var B = studio.system.require("fmod_lib/era_suite_builder.js");
var P = studio.project;

var ERA_FOLDERS = [
    "StoneAge",
    "AgrarianAge",
    "KingdomAge",
    "EmpireAge",
    "ExplorationAge",
    "EnlightenmentAge",
    "SteamAge",
    "ElectricAge",
    "AtomicAge",
    "InformationAge",
    "IntelligenceAge",
];
var ZOOM_PREFIX = {
    "StoneAge": "stem_",
    "AgrarianAge": "stem_agr_",
    "KingdomAge": "stem_kng_",
    "EmpireAge": "stem_emp_",
};

function readJsonFile(path) {
    var f = studio.system.getFile(path);
    if (!f || !f.exists()) return null;
    if (!f.open(studio.system.openMode.ReadOnly)) return null;
    var text = f.readText(f.size());
    f.close();
    return JSON.parse(text);
}

function main() {
    var root = P.filePath.replace(/\\/g, "/").replace(/\/[^\/]+$/, "");
    var builtCount = 0;

    for (var i = 0; i < ERA_FOLDERS.length; i++) {
        var folder = ERA_FOLDERS[i];
        var zPrefix = ZOOM_PREFIX[folder] || "";
        var closeExists = zPrefix ? studio.system.getFile(root + "/Assets/" + zPrefix + "zoom_close.wav").exists() : false;
        var farExists = zPrefix ? studio.system.getFile(root + "/Assets/" + zPrefix + "zoom_far.wav").exists() : false;

        var v5ManifestPath = root + "/Assets/Music_v5/" + folder + "/manifest.json";
        var m5 = readJsonFile(v5ManifestPath);
        if (m5 && m5.schema === "playlist_v5") {
            var v5Dir = root + "/Assets/Music_v5/" + folder + "/";
            var exTracks = [];
            for (var e = 0; e < (m5.explore_tracks || []).length; e++) {
                exTracks.push({
                    file: m5.explore_tracks[e].file,
                    durationSec: m5.explore_tracks[e].duration_seconds,
                });
            }
            var sitTracks = [];
            for (var stIdx = 0; stIdx < (m5.situation_tracks || []).length; stIdx++) {
                var stItem = m5.situation_tracks[stIdx];
                sitTracks.push({
                    state: stItem.state,
                    name: stItem.name,
                    file: stItem.file,
                    durationSec: stItem.duration_seconds,
                });
            }
            B.buildPlaylistAdaptiveSuite({
                folder: folder,
                audioDir: v5Dir,
                bpm: m5.bpm || 80,
                exploreTracks: exTracks,
                situationTracks: sitTracks,
                zoomCloseFile: null,
                zoomFarFile: null,
                bankName: m5.bank || "Music",
            });
            if (m5.transition && m5.transition.event_name && m5.transition.file) {
                B.buildTransition(m5.transition.event_name, v5Dir + m5.transition.file);
            }
            builtCount++;
            continue;
        }

        var manifestPath = root + "/Assets/Music_v4/" + folder + "/manifest.json";
        var m = readJsonFile(manifestPath);
        if (!m) {
            console.log("Skipping " + folder + " (no Music_v4/v5 manifest yet)");
            continue;
        }
        var audioDir = root + "/Assets/Music_v4/" + folder + "/";
        var secs = m.sections || {};
        var its = m.interludes || {};
        var stateOrder = [
            { state: 0, name: "Explore", key: "explore" },
            { state: 1, name: "Prosperity", key: "prosperity" },
            { state: 2, name: "Tension", key: "tension" },
            { state: 3, name: "War", key: "war" },
            { state: 4, name: "Ceremony", key: "ceremony" },
        ];
        var sectionList = [];
        for (var s = 0; s < stateOrder.length; s++) {
            var st = stateOrder[s];
            if (secs[st.key] && secs[st.key].file) {
                sectionList.push({
                    state: st.state,
                    name: st.name,
                    file: secs[st.key].file,
                    loopSec: secs[st.key].duration_seconds,
                });
            }
        }

        // Wire interlude transitions between every source state and target state.
        var interludeList = [];
        var targetMap = [
            { toState: 0, key: "to_explore" },
            { toState: 1, key: "to_prosperity" },
            { toState: 2, key: "to_tension" },
            { toState: 3, key: "to_war" },
        ];
        for (var src = 0; src < sectionList.length; src++) {
            var srcState = sectionList[src].state;
            for (var t = 0; t < targetMap.length; t++) {
                var tm = targetMap[t];
                if (tm.toState === srcState) continue;
                var itMeta = its[tm.key];
                interludeList.push({
                    fromState: srcState,
                    toState: tm.toState,
                    file: itMeta ? itMeta.file : null,
                    lengthSec: itMeta ? itMeta.duration_seconds : 4.0,
                    quantizeInterval: 4, // 1 bar quantization
                });
            }
        }

        B.buildAdaptiveInterludeSuite({
            folder: folder,
            audioDir: audioDir,
            bpm: m.bpm || 92,
            timeSigNum: 4,
            timeSigDen: 4,
            introFile: secs.intro ? secs.intro.file : null,
            introLengthSec: secs.intro ? secs.intro.duration_seconds : null,
            sections: sectionList,
            interludes: interludeList,
            zoomCloseFile: closeExists ? ("../../" + zPrefix + "zoom_close.wav") : null,
            zoomFarFile: farExists ? ("../../" + zPrefix + "zoom_far.wav") : null,
            bankName: m.bank || "Music",
        });
        if (m.transition && m.transition.event_name && m.transition.file) {
            B.buildTransition(m.transition.event_name, audioDir + m.transition.file);
        }
        builtCount++;
    }

    if (builtCount > 0) {
        P.save();
    }
    console.log("V4_ADAPTIVE_SUITES_BUILT=" + builtCount);
}

main();
