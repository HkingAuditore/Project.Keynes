// Submit hints after the last known startup canvas program. Godot owns all
// real shaders, bindings and draws. No program handles cross this boundary.
let pkPrelinkPairs;
(async function() {
    if (typeof window === 'undefined' || typeof window.__pkIsMobileWeb !== 'boolean') return;
    try {
        const query = new URLSearchParams(window.location.search);
        if (['tier','micro','cellfield'].some(key => query.has(key)) || query.get('prelink') === 'off') return;
        if (!('integrity' in Request.prototype)) return;
        const mobile = window.__pkIsMobileWeb;
        const url = mobile ? 'pk_mobile.json' : 'pk_desktop.json';
        const digest = mobile ? '__mobile__' : '__desktop__';
        const response = await fetch(url + '?v=' + encodeURIComponent(digest), {integrity:'sha256-' + digest});
        if (!response.ok) return;
        const pairs = await response.json();
        if (pkPrelinkPairs === undefined) pkPrelinkPairs = pairs;
    } catch (_) { /* Missing or rejected hint. */ }
})();

async function pkPrelink(gl, hash, fragmentHash) {
    if (pkPrelinkPairs === null || hash !== 0xb367f261) return;
    const pairs = pkPrelinkPairs;
    pkPrelinkPairs = null;
    if (!pairs) return;
    const programs = [];
    // Reviewed mobile and desktop land/water fragment fingerprints. Older or
    // unrelated hints can still warm the driver without delaying a real draw.
    const terrainHashes = new Set([0xfb36ad67, 0xd852b675, 0xb92d3637, 0x19c5bb2e]);
    const terrain = [];
    try {
        const ext = gl.getExtension('KHR_parallel_shader_compile');
        if (!ext || gl.isContextLost()) return;
        const started = performance.now();
        window.pkFrontShaders?.(true);
        for (const pair of pairs) {
            const program = gl.createProgram();
            if (!program) return;
            programs.push(program);
            for (let i = 0; i < 2; ++i) {
                const shader = gl.createShader(i ? gl.FRAGMENT_SHADER : gl.VERTEX_SHADER);
                if (!shader) return;
                try {
                    gl.shaderSource(shader, pair[i]);
                    gl.compileShader(shader);
                    gl.attachShader(program, shader);
                } finally { gl.deleteShader(shader); }
            }
            gl.linkProgram(program);
            if (pair[1].length >= 75000 && terrainHashes.has(fragmentHash(pair[1]))) {
                terrain.push(program);
            }
        }
        gl.flush();
        const complete = program => gl.getProgramParameter(program, ext.COMPLETION_STATUS_KHR);
        window.__pkTerrainPrelinkPending = terrain.length > 0;
        while (!gl.isContextLost() && performance.now() - started < 15000) {
            await new Promise(resolve => setTimeout(resolve, 100));
            if (gl.isContextLost()) break;
            if (window.__pkTerrainPrelinkPending && terrain.every(complete)) {
                window.__pkTerrainPrelinkPending = false;
            }
            if (programs.every(complete)) break;
        }
    } catch (_) {
        // The engine still compiles its own programs.
    } finally {
        window.__pkTerrainPrelinkPending = false;
        window.pkFrontShaders?.(false);
        for (const p of programs) gl.deleteProgram(p);
    }
}
