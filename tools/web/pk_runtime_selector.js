// Only the thread-specific requirements may be bypassed by the inline runtime.
function pkChooseRuntime(env, requested) {
    if (!env.isSecureContext) throw new Error('请使用 HTTPS 地址，在浏览器中直接打开游戏。');
    if (!env.WebAssembly) throw new Error('当前浏览器缺少 WebAssembly，请更新浏览器后重试。');
    if (typeof env.fetch !== 'function') throw new Error('当前浏览器缺少 Fetch，请更新浏览器后重试。');
    if (requested === 'compat' || env.crossOriginIsolated !== true ||
        typeof env.SharedArrayBuffer !== 'function' || typeof env.Worker !== 'function' || !env.Atomics) return 'compat';
    try {
        const memory = new env.WebAssembly.Memory({initial:1, maximum:1, shared:true});
        return memory.buffer instanceof env.SharedArrayBuffer ? 'standard' : 'compat';
    } catch (_) {
        return 'compat';
    }
}

function pkVersionedUrl(name, versions) {
    if (!versions || typeof name !== 'string' || !name || name.indexOf('?') !== -1) return name;
    const tag = versions[name];
    return tag ? name + '?v=' + encodeURIComponent(tag) : name;
}

function pkInstallVersionedFetch(env, versions) {
    if (!versions || typeof env.fetch !== 'function' || env.__pkVersionedFetchInstalled) return;
    const base = new URL('./', env.location.href);
    const origFetch = env.fetch.bind(env);
    env.fetch = function (input, init) {
        try {
            const rawUrl = typeof input === 'string' ? input : (input && input.url);
            if (rawUrl) {
                const parsed = new URL(rawUrl, env.location.href);
                if (parsed.origin === base.origin && !parsed.search && parsed.pathname.startsWith(base.pathname)) {
                    const rel = parsed.pathname.slice(base.pathname.length);
                    const tag = versions[rel];
                    if (tag) {
                        parsed.searchParams.set('v', tag);
                        if (typeof input === 'string') return origFetch(parsed.href, init);
                        return origFetch(new Request(parsed.href, input), init);
                    }
                }
            }
        } catch (_) {
            // Fall through to original fetch on any non-standard input.
        }
        return origFetch(input, init);
    };
    env.__pkVersionedFetchInstalled = true;
}

function pkStartWeb(standard, compat, versions) {
    const url = new URL(location.href);
    let selected;
    function fail(error, canSwitch = selected === 'standard') {
        console.error('[web-start]', error);
        if (window.pkCloseFront) window.pkCloseFront();
        const overlay = document.getElementById('status');
        const notice = document.getElementById('status-notice');
        overlay.style.visibility = 'visible';
        document.getElementById('status-progress').style.display = 'none';
        notice.style.display = 'block';
        notice.style.pointerEvents = 'auto';
        notice.textContent = error.message || String(error);
        const retry = document.createElement('button');
        retry.style.cssText = 'display:block;margin:1em auto 0;padding:.6em 1em;cursor:pointer';
        retry.textContent = canSwitch ? '尝试兼容版' : '重新加载';
        retry.onclick = () => {
            if (canSwitch) url.searchParams.set('runtime', 'compat');
            location.replace(url.href);
        };
        notice.appendChild(retry);
    }
    try {
        selected = pkChooseRuntime(window, url.searchParams.get('runtime'));
        window.pkRuntime = selected;
        const threaded = selected === 'standard';
        const config = threaded ? standard : compat;
        console.info('[web-start]', selected, config.executable);
        pkInstallVersionedFetch(window, versions);
        const loader = document.createElement('script');
        loader.src = pkVersionedUrl(config.executable + '.js', versions);
        loader.onerror = () => fail(new Error('游戏程序下载失败，请检查网络后重试。'));
        loader.onload = async () => {
            try {
                const missing = Engine.getMissingFeatures({threads:threaded});
                if (missing.length) {
                    const names = missing.map(item => item.split(' - ')[0]);
                    fail(new Error('浏览器缺少以下运行条件，请更新浏览器或在系统浏览器中打开游戏。\n' + names.join('、')), false);
                    return;
                }
                // Delay binary requests until the selected engine confirms WebGL2.
                for (const name of [config.executable+'.wasm', config.executable+'.side.wasm',
                                    ...config.gdextensionLibs, config.mainPack || config.executable+'.pck']) {
                    const hint = document.createElement('link');
                    hint.rel = 'preload';
                    hint.as = 'fetch';
                    hint.crossOrigin = 'anonymous';
                    hint.href = pkVersionedUrl(name, versions);
                    document.head.appendChild(hint);
                }
                window.engine = new Engine(config);
                const progress = document.getElementById('status-progress');
                document.getElementById('status').style.visibility = 'visible';
                progress.style.display = 'block';
                await window.engine.startGame({onProgress(current, total) {
                    if (current > 0 && total > 0) {
                        progress.max = total;
                        progress.value = current;
                    } else {
                        progress.removeAttribute('value');
                    }
                }});
                document.getElementById('status').remove();
                if (window.pkFrontStarted) window.pkFrontStarted();
                if (window.pkCloseFront) setTimeout(() => { if (window.pkCloseFront) window.pkCloseFront(); }, 10000);
            } catch (error) {
                // A browser may expose Worker but reject construction. Restart in
                // a fresh document so the two Emscripten runtimes never coexist.
                if (threaded && /SharedArrayBuffer|pthread_create|Failed to construct 'Worker'|shared memory is disabled/i.test(String(error))) {
                    url.searchParams.set('runtime', 'compat');
                    location.replace(url.href);
                    return;
                }
                fail(error);
            }
        };
        document.head.appendChild(loader);
    } catch (error) {
        fail(error);
    }
}
