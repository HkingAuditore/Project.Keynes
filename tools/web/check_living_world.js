// Serve the game with tools/serve_web.py, then run with Playwright installed:
// node tools/web/check_living_world.js http://127.0.0.1:8060/ProjectKeynes.html output-dir high|medium
const {chromium} = require('playwright');
const fs = require('node:fs');
const path = require('node:path');

// Count actual instanced draws, not compilation (the menu can prewarm shaders).
function installCounter() {
    const gl = WebGL2RenderingContext.prototype;
    const shaders = new WeakSet();
    const programs = new WeakSet();
    const active = new WeakSet();
    const stats = window.livingStats = {frames: 0, draws: 0, maxInstances: 0, gpuNs: [], disjoint: 0};
    // Only instrument the marked draw, never synchronously wait for a result.
    // A disjoint event invalidates every outstanding sample from this context.
    const timers = new Map();
    function collect() {
        for (const [ctx, {ext, pending}] of timers) {
            if (!pending.length) continue;
            if (ctx.getParameter(ext.GPU_DISJOINT_EXT)) {
                stats.disjoint += pending.length;
                for (const {query} of pending) ctx.deleteQuery(query);
                pending.length = 0;
                continue;
            }
            while (pending.length && ctx.getQueryParameter(pending[0].query, ctx.QUERY_RESULT_AVAILABLE)) {
                const {query, id} = pending.shift();
                stats.gpuNs.push({id, ns: ctx.getQueryParameter(query, ctx.QUERY_RESULT)});
                ctx.deleteQuery(query);
            }
        }
    }
    function wrap(name, observe) {
        const original = gl[name];
        gl[name] = function (...args) {
            observe(this, ...args);
            return original.apply(this, args);
        };
    }
    wrap('shaderSource', (_, shader, source) => {
        // Godot 4.6 prefixes user identifiers in generated GLSL with m_.
        if (['m_quay', 'm_trip', 'm_linger'].every(id => source.includes(id))) shaders.add(shader);
    });
    wrap('attachShader', (_, program, shader) => {
        if (shaders.has(shader)) programs.add(program);
    });
    wrap('useProgram', (ctx, program) => {
        if (programs.has(program)) active.add(ctx);
        else active.delete(ctx);
    });
    for (const name of ['drawElementsInstanced', 'drawArraysInstanced']) {
        const draw = gl[name];
        gl[name] = function (...args) {
            if (!active.has(this)) return draw.apply(this, args);
            stats.draws++;
            stats.maxInstances = Math.max(stats.maxInstances, args.at(-1));
            if (!timers.has(this)) timers.set(this, {
                ext: this.getExtension('EXT_disjoint_timer_query_webgl2'), pending: []
            });
            const {ext, pending} = timers.get(this);
            if (!ext || pending.length >= 16 || this.getQuery(ext.TIME_ELAPSED_EXT, this.CURRENT_QUERY)) {
                return draw.apply(this, args);
            }
            const query = this.createQuery();
            if (!query) return draw.apply(this, args);
            this.beginQuery(ext.TIME_ELAPSED_EXT, query);
            try {
                return draw.apply(this, args);
            } finally {
                this.endQuery(ext.TIME_ELAPSED_EXT);
                pending.push({query, id: stats.draws});
            }
        };
    }
    requestAnimationFrame(function frame() {
        collect();
        stats.frames++;
        requestAnimationFrame(frame);
    });
}

async function run() {
    const [, , address, output, quality] = process.argv;
    const url = new URL(address);
    if (url.protocol !== 'http:' || !['127.0.0.1', 'localhost'].includes(url.hostname)
            || !output || !['high', 'medium'].includes(quality)) throw Error('Expected local URL, output directory and high|medium');
    // The explored-area camera constraint otherwise keeps the initial map at
    // ~72 px/hex even after zooming out. Test fog separately in living_world_test.
    url.search = `?autotest=1&days=180&speed=10&seed=20260718&size=60x40&fog=off&quality=${quality}`;
    fs.mkdirSync(output, {recursive: true});
    const browser = await chromium.launch({executablePath: process.env.PK_EDGE_PATH});
    try {
        const page = await browser.newPage({viewport: {width: 1440, height: 900}, serviceWorkers: 'block'});
        const errors = [];
        let ready = false, pass = false;
        page.on('pageerror', e => errors.push(e.message));
        page.on('console', msg => {
            const line = msg.text();
            if (line.includes('[autotest] autotest_ready')) ready = true;
            if (line.includes('[autotest] autotest_pass')) pass = true;
            if (/ERROR:|autotest_fail|\[mapgen\]\[fatal\]|GL_INVALID/.test(line)) errors.push(line);
            if (line.includes('[autotest]') || errors.length) console.log(line.slice(0, 350));
        });
        await page.addInitScript(installCounter);
        await page.goto(url.href);
        const deadline = Date.now() + 210000;
        async function waitUntil(done) {
            while (!done() && !errors.length && Date.now() < deadline) await page.waitForTimeout(250);
            if (errors.length || !done()) throw Error(errors[0] || 'Web game soak timed out');
        }
        await waitUntil(() => ready);
        async function sample(label, steps, delta) {
            await page.mouse.move(720, 450);
            for (let i = 0; i < steps; i++) {
                await page.mouse.wheel(0, delta);
                await page.waitForTimeout(130);
            }
            await page.waitForTimeout(2500);
            await page.screenshot({path: path.join(output, `${quality}-${label}.png`)});
            const start = await page.evaluate(() => window.livingStats);
            await page.waitForTimeout(3000);
            const end = await page.evaluate(() => window.livingStats);
            const result = {frames: end.frames - start.frames, draws: end.draws - start.draws,
                total: end.draws, maxInstances: end.maxInstances};
            // Query results arrive later: filter by submission, not readback time.
            const samples = end.gpuNs.filter(q => q.id > start.draws && q.id <= end.draws)
                .map(q => q.ns).sort((a, b) => a - b);
            const percentile = p => samples[Math.ceil(samples.length * p) - 1] / 1e6;
            result.disjoint = end.disjoint - start.disjoint;
            result.gpuSamples = samples.length;
            result.zeroSamples = samples.filter(n => n === 0).length;
            // Quantized zeros aren't evidence of free rendering. Never report
            // statistics for a sparse, disjoint, or below-resolution sample.
            result.gpuMs = samples.length >= 30 && !result.disjoint && samples.length >= result.draws * 0.9
                && samples.every(n => n > 0 && Number.isFinite(n))
                ? {p50: percentile(0.5), p95: percentile(0.95)} : null;
            fs.writeFileSync(path.join(output, `${quality}-${label}.json`), JSON.stringify({result, samplesNs: samples}));
            console.log(quality, label, result);
            if (!result.frames) throw Error('No browser frames during measurement');
            return result;
        }
        const near = await sample('near', 12, -120);
        const far = await sample('far', 25, 120);
        await waitUntil(() => pass);
        if (far.draws || far.maxInstances > 144 || (quality === 'high'
                ? !near.draws || !near.maxInstances || near.draws > near.frames + 1 : far.total !== 0)) {
            throw Error('Unexpected ambient draw count or Web instance budget');
        }
    } finally {
        await browser.close();
    }
}
run().catch(e => { console.error(e); process.exitCode = 1; });
