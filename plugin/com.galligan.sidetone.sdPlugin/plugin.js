const { execFile } = require('node:child_process');
const path = require('node:path');
const { readFileSync, writeFileSync } = require('node:fs');
const { promisify } = require('node:util');
const run = promisify(execFile);
const astroState = path.join(process.env.APPDATA, 'Elgato', 'StreamDeck', 'galligan-astro-level.json');

const headsetIcon = 'data:image/png;base64,' + readFileSync(path.join(__dirname, 'images', 'headset.png')).toString('base64');
const port = Number(process.argv[process.argv.indexOf('-port') + 1]);
const registration = process.argv[process.argv.indexOf('-registerEvent') + 1];
const uuid = process.argv[process.argv.indexOf('-pluginUUID') + 1];
if (port < 1 || port > 65535 || !Number.isInteger(port) || !registration || !uuid) {
    throw new Error('Launch this plugin from Stream Deck.');
}
const socket = new WebSocket('ws://127.0.0.1:' + port);
function attachSidetoneAction(action, device, title) {
    const contexts = new Set();
    const nativeAstro = device === 'astro-a50';
    let percent = null;
    if (nativeAstro) {
        try {
            const level = JSON.parse(readFileSync(astroState, 'utf8')).percent;
            if ([0, 17, 34, 51, 68, 85, 100].includes(level)) percent = level;
        } catch (error) {
            if (error.code !== 'ENOENT') console.error('Could not read last ASTRO level:', error.message);
        }
    }
    let ticks = 0;
    let busy = false;
    let queued = null;

    function display(value, status) {
        const level = Math.round(value ?? 0);
        for (const context of contexts) {
            if (socket.readyState === WebSocket.OPEN) {
                socket.send(JSON.stringify({
                    event: 'setFeedback', context,
                    payload: { title, value: status ?? (level + '%'), indicator: level, icon: headsetIcon }
                }));
            }
        }
    }

    async function sidetone(target) {
        const executable = path.join(process.env.SystemRoot, 'System32', 'WindowsPowerShell', 'v1.0', 'powershell.exe');
        const args = ['-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass',
            '-File', path.join(__dirname, 'sidetone-native.ps1'), device];
        args.push(...(target === null ? ['get'] : ['set', String(target)]));
        const { stdout } = await run(executable, args, { windowsHide: true, timeout: 20000 });
        const result = JSON.parse(stdout);
        const percent = result.percent ?? result.ui_percent;
        if (!Number.isFinite(percent) || percent < 0 || percent > 100) {
            throw new Error('Invalid sidetone readback.');
        }
        return percent;
    }

    async function setAstroLevel(level) {
        const executable = path.join(process.env.SystemRoot, 'System32', 'WindowsPowerShell', 'v1.0', 'powershell.exe');
        const args = ['-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass',
            '-File', path.join(__dirname, 'astro-sidetone.ps1'), String(level)];
        const { stdout } = await run(executable, args, { windowsHide: true, timeout: 8000 });
        const result = JSON.parse(stdout);
        if (result.device_level !== level || result.percent !== [0, 17, 34, 51, 68, 85, 100][level]) {
            throw new Error('Invalid ASTRO sidetone confirmation.');
        }
        return result.percent;
    }

    function schedule(delay) {
        clearTimeout(queued);
        queued = null;
        if (contexts.size && !busy) queued = setTimeout(update, delay);
    }

    async function update() {
        queued = null;
        if (busy || !contexts.size) return;
        busy = true;
        try {
            if (nativeAstro) {
                const delta = ticks;
                ticks = 0;
                if (delta) {
                    // Before the first confirmation, start from the quiet end of the range.
                    const current = Math.round((percent ?? 0) * 6 / 100);
                    const next = Math.max(0, Math.min(6, current + delta));
                    if (percent === null || next !== current) {

                        percent = await setAstroLevel(next);
                        try {
                            writeFileSync(astroState, JSON.stringify({ percent }));
                        } catch (error) {
                            console.error('Could not save confirmed ASTRO level:', error.message);
                        }
                    }
                    display(percent);
                }
                return;
            }
            const needsRead = percent === null;
            if (needsRead) percent = await sidetone(null);
            if (!contexts.size) return;
            const delta = ticks;
            ticks = 0;
            if (delta) {
                const target = Math.max(0, Math.min(100, Math.round(percent + delta * 5)));
                if (target !== percent) percent = await sidetone(target);
            } else if (!needsRead) {
                percent = await sidetone(null);
            }
            display(percent);
        } catch (error) {
            percent = null;
            ticks = 0;
            console.error(error.stderr?.trim() || error.message);
            display(null, '--');
        } finally {
            busy = false;
            if (ticks || !nativeAstro) schedule(ticks ? 65 : 2200);
        }
    }


    socket.addEventListener('message', ({ data }) => {
        const { action: id, context, event, payload } = JSON.parse(data);
        if (id !== action) return;
        if (event === 'willAppear') {
            contexts.add(context);
            socket.send(JSON.stringify({ event: 'setFeedbackLayout', context, payload: { layout: '$B1' } }));
            display(percent, percent === null ? '--' : undefined);
            schedule(0);
        } else if (event === 'willDisappear') {
            contexts.delete(context);
            if (!contexts.size) {
                ticks = 0;
                if (!nativeAstro) percent = null;
                schedule(0);
            }
        } else if (contexts.has(context) && event === 'dialRotate' && Number.isSafeInteger(payload?.ticks)) {
            if (nativeAstro) {
                if (payload.ticks === 0) return;
                ticks = Math.sign(payload.ticks);
            } else {
                ticks += payload.ticks;
            }
            schedule(65);
        }
    });
}

socket.addEventListener('open', () => socket.send(JSON.stringify({event: registration, uuid})));
attachSidetoneAction('com.galligan.sidetone.maxwell', 'maxwell', 'Maxwell Sidetone');
attachSidetoneAction('com.galligan.sidetone.astro-a50', 'astro-a50', 'ASTRO A50 Sidetone');
socket.addEventListener('close', () => process.exit(0));
socket.addEventListener('error', () => process.exit(1));
