// Quick one-off: launch puppeteer, load model, dump all parameter IDs+ranges.
import { spawn } from 'node:child_process';
import { dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import puppeteer from 'puppeteer';

const __dirname = dirname(fileURLToPath(import.meta.url));
const PORT = 7458;

const server = spawn('npx', ['http-server', __dirname, '-p', String(PORT), '-s', '-c-1', '--cors'], {
  stdio: ['ignore', 'pipe', 'pipe']
});
await new Promise(r => setTimeout(r, 1500));

const browser = await puppeteer.launch({ headless: 'new', args: ['--no-sandbox'] });
try {
  const page = await browser.newPage();
  await page.setViewport({ width: 600, height: 600, deviceScaleFactor: 1 });
  await page.goto(`http://127.0.0.1:${PORT}/render.html`, { waitUntil: 'networkidle0' });
  await page.evaluate((url) => window.loadModel(url),
    `http://127.0.0.1:${PORT}/model/Grasshopper.model3.json`);
  const params = await page.evaluate(() => window.listParams());
  for (const p of params) {
    console.log(`${p.id.padEnd(32)}  range=[${p.min}..${p.max}]  default=${p.default}  current=${p.value.toFixed(3)}`);
  }
} finally {
  await browser.close();
  server.kill('SIGTERM');
}
