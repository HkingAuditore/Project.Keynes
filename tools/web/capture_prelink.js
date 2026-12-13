// Capture the actual linked shader pairs from a local unmodified Web build.
// Usage: node tools/web/capture_prelink.js http://127.0.0.1:8126/ProjectKeynes.html output-dir [--extended | --menu]
const {chromium} = require('playwright');
const fs = require('node:fs');
const path = require('node:path');
const crypto = require('node:crypto');

async function capture() {
    const url = new URL(process.argv[2]);
    if (url.protocol !== 'http:' || !['localhost', '127.0.0.1'].includes(url.hostname)) {
        throw Error('Serve an unmodified local release over HTTP');
    }
    url.search = '?prelink=off';
    const output = process.argv[3];
    const menu = process.argv[4] === '--menu';
    const extended = menu || process.argv[4] === '--extended';
    if (process.argv.length !== (extended ? 5 : 4)) throw Error('Expected URL, output directory and optional --extended or --menu');
    fs.mkdirSync(output, {recursive:true});
    const browser = await chromium.launch({executablePath:process.env.PK_EDGE_PATH});
    try {
        for (const mobile of [false, true]) {
            const mode = mobile ? 'mobile' : 'desktop';
            const page = await browser.newPage(mobile ? {isMobile:true,hasTouch:true,
                userAgent:'Mozilla/5.0 (Linux; Android 13) AppleWebKit/537.36 Mobile Safari/537.36',
                viewport:{width:960,height:540}, deviceScaleFactor:2} : {viewport:{width:1600,height:900}});
            const keys = mobile ? [0xfb36ad67,0x02dbba52] : [0xb92d3637,0x3a886131];
            if (extended) {
                if (mobile) keys.push(0x272f23f8);
                else keys.unshift(0x951fc5ca,0x087d6d94);
                keys.push(0x4279c261);
            }
            if (menu && !mobile) keys.push(0x808c7987);
            await page.addInitScript(keys => {
                const proto = WebGL2RenderingContext.prototype;
                const source = proto.shaderSource, link = proto.linkProgram;
                const sources = new WeakMap();
                window.pkCaptured = Array(keys.length).fill(null);
                proto.shaderSource = function(shader, code) {
                    sources.set(shader,code);
                    return source.call(this,shader,code);
                };
                proto.linkProgram = function(program) {
                    const pair = this.getAttachedShaders(program).map(shader => sources.get(shader));
                    if (pair.length === 2 && pair.every(Boolean)) {
                        if (!pair[0].includes('gl_Position')) pair.reverse();
                        let hash = 0;
                        for (let i=0; i<pair[1].length; i++) hash = Math.imul(hash ^ pair[1].charCodeAt(i),16777619);
                        const index = keys.indexOf(hash >>> 0);
                        if (index >= 0) window.pkCaptured[index] = pair;
                    }
                    return link.call(this,program);
                };
            }, keys);
            await page.goto(url.href,{waitUntil:'domcontentloaded'});
            if (menu && !mobile) {
                const entry = page.locator('#pk-front [data-page="new"]');
                if (await entry.count()) await entry.click();
                else {
                    // A stock shell has no HTML menu. Wait for all extended
                    // warmup pairs before using the focused New Game button.
                    await page.waitForFunction(() => window.pkCaptured.slice(0,-1).every(Boolean),null,{timeout:90000});
                    await page.keyboard.press('Enter');
                }
            }
            await page.waitForFunction(() => window.pkCaptured.every(Boolean),null,{timeout:90000});
            const bytes = await page.evaluate(() => JSON.stringify(window.pkCaptured));
            await page.close();
            fs.writeFileSync(path.join(output,`pk_${mode}.json`),bytes,{flag:'wx'});
            console.log(mode,crypto.createHash('sha256').update(bytes).digest('hex'));
        }
    } finally { await browser.close(); }
}

capture().catch(error => {console.error(error); process.exitCode=1;});
