// Takes screenshots of web pages with one hidden Chrome: [{url,out,w,h,scale}]
import { spawn } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';

const chrome = process.env.CHROME || 'C:/Program Files/Google/Chrome/Application/chrome.exe';
const wait = (ms) => new Promise((r) => setTimeout(r, ms));

export async function shoot(jobs) {
  const profile = fs.mkdtempSync(path.join(os.tmpdir(), 'shot-'));
  spawn(chrome, ['--headless=new', '--remote-debugging-port=0', `--user-data-dir=${profile}`,
    '--no-first-run', '--disable-component-update', '--disable-background-networking',
    '--allow-file-access-from-files', 'about:blank'], { stdio: 'ignore' });
  const portFile = path.join(profile, 'DevToolsActivePort');
  for (let i = 0; !fs.existsSync(portFile) || !fs.readFileSync(portFile, 'utf8').includes('/'); i++) {
    if (i > 150) throw new Error('Chrome did not start');
    await wait(200);
  }
  const [port, endpoint] = fs.readFileSync(portFile, 'utf8').trim().split('\n');
  const ws = new WebSocket(`ws://127.0.0.1:${port}${endpoint}`);
  await new Promise((ok, no) => { ws.onopen = ok; ws.onerror = no; });
  let id = 0;
  const calls = new Map(), loaded = new Map();
  ws.onmessage = ({ data }) => {
    const m = JSON.parse(data);
    if (m.id) {
      const [ok, no] = calls.get(m.id);
      calls.delete(m.id);
      if (m.error) no(new Error(m.error.message)); else ok(m.result);
    } else if (m.method === 'Page.loadEventFired') loaded.get(m.sessionId)?.();
  };
  const send = (method, params = {}, sessionId) => new Promise((ok, no) => {
    calls.set(++id, [ok, no]);
    ws.send(JSON.stringify({ id, method, params, sessionId }));
  });
  try {
    for (const { url, out, w, h, scale = 1, read } of jobs) {
      const { targetId } = await send('Target.createTarget', { url: 'about:blank' });
      const { sessionId } = await send('Target.attachToTarget', { targetId, flatten: true });
      await send('Page.enable', {}, sessionId);
      await send('Emulation.setDeviceMetricsOverride',
        { width: w, height: h, deviceScaleFactor: scale, mobile: false }, sessionId);
      const load = new Promise((ok) => loaded.set(sessionId, ok));
      await send('Page.navigate', { url }, sessionId);
      await load;
      await send('Runtime.evaluate',
        { expression: 'document.fonts.ready.then(() => new Promise(r => setTimeout(r, 600)))', awaitPromise: true }, sessionId);
      if (read) { // hand a value from the page to the caller instead
        read((await send('Runtime.evaluate', { expression: 'window.result', awaitPromise: true, returnByValue: true }, sessionId)).result.value);
        await send('Target.closeTarget', { targetId });
        continue;
      }
      const { data } = await send('Page.captureScreenshot', { format: 'png' }, sessionId);
      const png = Buffer.from(data, 'base64');
      fs.writeFileSync(out, png);
      console.log(path.basename(out), `${png.readUInt32BE(16)}x${png.readUInt32BE(20)} type${png[25]}`);
      await send('Target.closeTarget', { targetId });
    }
  } finally {
    await send('Browser.close').catch(() => {});
    ws.close();
    await wait(800);
    try { fs.rmSync(profile, { recursive: true, force: true, maxRetries: 8, retryDelay: 250 }); } catch { /* Windows still holds a file; it is only a temp folder. */ }
  }
}
