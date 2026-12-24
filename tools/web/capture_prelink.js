// Capture the slow shader pairs a local Web build actually links (menu + in game).
// Usage: node tools/web/capture_prelink.js http://127.0.0.1:8126/ProjectKeynes.html output-dir
//        node tools/web/capture_prelink.js <url> tools/web/prelink --check
// Serve a current release with tools/serve_web.py first. --check writes nothing and
// exits 1 when the captures cover too little of the measured link wait.
// PK_EDGE_PATH selects the browser; PK_PLAYWRIGHT the playwright(-core) module.
const {chromium} = require(process.env.PK_PLAYWRIGHT || 'playwright');
const fs = require('node:fs');
const path = require('node:path');
const crypto = require('node:crypto');
const {execFileSync} = require('node:child_process');

const SLOW_MS = 150;
const MIN_COVERAGE = 0.8;

async function collect(browser, base, mobile) {
    const page = await browser.newPage(mobile ? {isMobile:true,hasTouch:true,
        userAgent:'Mozilla/5.0 (Linux; Android 13) AppleWebKit/537.36 Mobile Safari/537.36',
        viewport:{width:960,height:540}, deviceScaleFactor:2} : {viewport:{width:1600,height:900}});
    await page.addInitScript(() => {
        const proto = WebGL2RenderingContext.prototype;
        const source = proto.shaderSource, link = proto.linkProgram, query = proto.getProgramParameter;
        const sources = new WeakMap(), entries = new WeakMap();
        window.pkLinks = [];
        proto.shaderSource = function(shader, code) {
            sources.set(shader,code);
            return source.call(this,shader,code);
        };
        proto.linkProgram = function(program) {
            const pair = this.getAttachedShaders(program).map(shader => sources.get(shader));
            if (pair.length === 2 && pair.every(Boolean)) {
                if (!pair[0].includes('gl_Position')) pair.reverse();
                const entry = {pair, wait:0};
                entries.set(program,entry);
                window.pkLinks.push(entry);
            }
            return link.call(this,program);
        };
        proto.getProgramParameter = function(program, name) {
            const start = performance.now(), result = query.call(this,program,name);
            const entry = entries.get(program);
            if (entry && name === this.LINK_STATUS) entry.wait += performance.now() - start;
            return result;
        };
    });
    let outcome = '';
    page.on('console', message => {
        const match = /\[autotest\] (autotest_pass|autotest_fail)/.exec(message.text());
        if (match) outcome = match[1];
    });
    const url = new URL(base);
    url.search = '?prelink=off&autotest=1&days=30';
    await page.goto(url.href,{waitUntil:'domcontentloaded'});
    const started = Date.now();
    let count = 0, stable = Date.now();
    while (!(outcome === 'autotest_pass' && Date.now() - stable > 15000)) {
        if (outcome === 'autotest_fail') throw Error('autotest failed; the capture would miss in-game shaders');
        if (Date.now() - started > 420000) throw Error('timed out before the autotest passed');
        await new Promise(resolve => setTimeout(resolve,1000));
        const next = await page.evaluate(() => window.pkLinks.length).catch(() => count);
        if (next !== count) { count = next; stable = Date.now(); }
    }
    const links = await page.evaluate(() => window.pkLinks);
    await page.close();
    return links;
}

async function capture() {
    const url = new URL(process.argv[2]);
    if (url.protocol !== 'http:' || !['localhost', '127.0.0.1'].includes(url.hostname)) {
        throw Error('Serve a local release over HTTP');
    }
    const output = process.argv[3];
    const check = process.argv[4] === '--check';
    if (process.argv.length !== (check ? 5 : 4)) throw Error('Expected URL, directory and optional --check');
    if (!check) fs.mkdirSync(output, {recursive:true});
    const browser = await chromium.launch({executablePath:process.env.PK_EDGE_PATH,
        args:['--use-angle=d3d11','--enable-gpu','--ignore-gpu-blocklist','--disable-gpu-shader-disk-cache']});
    const files = {};
    try {
        for (const mobile of [false, true]) {
            const mode = mobile ? 'mobile' : 'desktop';
            const slow = (await collect(browser,url,mobile)).filter(entry => entry.wait > SLOW_MS);
            if (check) {
                const known = new Set(JSON.parse(fs.readFileSync(path.join(output,`pk_${mode}.json`))).map(p => p.join('\0')));
                const total = slow.reduce((sum,entry) => sum + entry.wait, 0);
                const hit = slow.filter(entry => known.has(entry.pair.join('\0'))).reduce((sum,entry) => sum + entry.wait, 0);
                const coverage = total ? hit / total : 0;
                console.log(mode,`covered ${Math.round(hit)} of ${Math.round(total)} ms (${Math.round(coverage*100)}%)`);
                if (coverage < MIN_COVERAGE) process.exitCode = 1;
            } else {
                const pairs = new Map(slow.map(entry => [entry.pair.join('\0'), entry.pair]));
                if (!pairs.size) throw Error(`no slow ${mode} programs captured; is the GPU in use?`);
                files[mode] = JSON.stringify([...pairs.values()]);
                console.log(mode,pairs.size,'pairs',crypto.createHash('sha256').update(files[mode]).digest('hex'));
            }
        }
    } finally { await browser.close(); }
    if (check) return;
    for (const [mode, bytes] of Object.entries(files)) fs.writeFileSync(path.join(output,`pk_${mode}.json`),bytes);
    execFileSync(process.env.PK_PYTHON || 'python',
        [path.join(__dirname,'..','web_prelink.py'),'--stamp',output], {stdio:'inherit'});
}

capture().catch(error => {console.error(error); process.exitCode=1;});
