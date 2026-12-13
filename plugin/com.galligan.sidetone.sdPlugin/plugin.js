const { execFile } = require('node:child_process');
const path = require('node:path');
const { promisify } = require('node:util');
const run = promisify(execFile);
const action = 'com.galligan.sidetone.maxwell';
const port = Number(process.argv[process.argv.indexOf('-port') + 1]);
const registration = process.argv[process.argv.indexOf('-registerEvent') + 1];
const uuid = process.argv[process.argv.indexOf('-pluginUUID') + 1];
if (port < 1 || port > 65535 || !Number.isInteger(port) || !registration || !uuid) {
    throw new Error('Launch this plugin from Stream Deck.');
}
const socket = new WebSocket('ws://127.0.0.1:' + port);
const contexts = new Set();
let percent = null;
let ticks = 0;
let busy = false;
let queued = null;

function display(value, status) {
    for (const context of contexts) {
        if (socket.readyState === WebSocket.OPEN) {
            socket.send(JSON.stringify({
                event: 'setFeedback', context,
                payload: { title: 'Maxwell Sidetone', value: status ?? (Math.round(value) + '%'), indicator: value ?? 0 }
            }));
        }
    }
}

async function sidetone(target) {
    const executable = path.join(process.env.SystemRoot, 'System32', 'WindowsPowerShell', 'v1.0', 'powershell.exe');
    const args = ['-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass',
        '-File', path.join(__dirname, 'sidetone-native.ps1'), 'maxwell'];
    args.push(...(target === null ? ['get'] : ['set', String(target)]));
    const { stdout } = await run(executable, args, { windowsHide: true, timeout: 20000 });
    const result = JSON.parse(stdout);
    if (!Number.isFinite(result.percent) || result.percent < 0 || result.percent > 100) {
        throw new Error('Invalid sidetone readback.');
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
        schedule(ticks ? 65 : 2200);
    }
}

socket.addEventListener('open', () => socket.send(JSON.stringify({event: registration, uuid})));
socket.addEventListener('message', ({ data }) => {
    const { action: id, context, event, payload } = JSON.parse(data);
    if (id !== action) return;
    if (event === 'willAppear') {
        contexts.add(context);
        socket.send(JSON.stringify({ event: 'setFeedbackLayout', context, payload: { layout: 'centered.json' } }));
        display(percent, percent === null ? '--' : undefined);
        schedule(0);
    } else if (event === 'willDisappear') {
        contexts.delete(context);
        if (!contexts.size) {
            ticks = 0;
            percent = null;
            schedule(0);
        }
    } else if (contexts.has(context) && event === 'dialRotate' && Number.isSafeInteger(payload?.ticks)) {
        ticks += payload.ticks;
        schedule(65);
    }
});
socket.addEventListener('close', () => process.exit(0));
socket.addEventListener('error', () => process.exit(1));
