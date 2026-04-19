// Live2D pre-render pipeline for the Ava Watch app.
// Opens the Grasshopper model in a headless browser, applies each expression,
// captures PNG frames, and writes them to out/<slug>/frame_N.png.
//
// Usage: node render.js

import { spawn } from 'node:child_process';
import { writeFile, mkdir, rm, rename, readdir } from 'node:fs/promises';
import { existsSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import puppeteer from 'puppeteer';
import sharp from 'sharp';

const __dirname = dirname(fileURLToPath(import.meta.url));
const PORT = 7458;
const ROOT = __dirname;
const OUT = join(__dirname, 'out');

// Capture strategy: render a long sequence, then post-process to find the best
// seamless loop point by comparing frames pairwise. We pick the (start, end)
// pair with the smallest visual diff where end-start is in [MIN, MAX] frames.
const FPS = 30;
const WARMUP_SECONDS = 8.0;                              // settle physics before capture
const WARMUP_STEPS = Math.round(FPS * WARMUP_SECONDS);
const CAPTURE_SECONDS = 12.0;                            // render 12s of raw frames
const CAPTURE_FRAMES = Math.round(FPS * CAPTURE_SECONDS);
const FRAME_DT_MS = 1000 / FPS;
const MIN_LOOP_SECONDS = 3.5;                            // loop must be at least this long
const MAX_LOOP_SECONDS = 8.0;                            // and at most this long
const MIN_LOOP_FRAMES = Math.round(FPS * MIN_LOOP_SECONDS);
const MAX_LOOP_FRAMES = Math.round(FPS * MAX_LOOP_SECONDS);
// Threshold (per-pixel L1 over 128x128 RGBA) above which we bail out of forward
// looping and fall back to ping-pong/bounce. ~8 per channel is perceptually small.
const LOOP_DIFF_BAILOUT = 8;

// ---- Base idle motion applied to EVERY task ----
// Drives head sway, head nod, breath, body sway, and blinking so the character
// always looks alive. Physics (hair/cloth) reacts to the head/body angle
// movement. Task-specific `anim` entries override any of these (e.g. yawning
// takes over the eyes, winking replaces the left-eye blink with a slow wink).
// Static `task.params` win over anything here.
//
// Periods are picked with clean LCMs: 4s and 8s both fit loop lengths in
// {4, 6, 8}s and don't blow up frame-diff with common task periods.
//
// Blink: `shape: 'blink'` is a brief dip-and-recover on a param that normally
// sits at 1.0. At phase 0 the eye is open, at phase (duration/2) it's fully
// closed, by phase `duration` it's open again. Eyes stay open the rest of the
// period. With period=4s, we get 2 natural blinks per 8s loop.
const BASE_ANIM = {
  ParamBreath:      { base: 0.5, amp: 0.5, period: 4.0 },            // 0..1
  ParamAngleX:      { base: 0.0, amp: 5.0, period: 8.0 },            // head turn
  ParamAngleY:      { base: 0.0, amp: 3.0, period: 4.0 },            // head nod
  ParamBodyAngleX:  { base: 0.0, amp: 3.5, period: 8.0 },            // body sway
  ParamEyeLOpen:    { shape: 'blink', period: 4.0, duration: 0.25 }, // blink
  ParamEyeROpen:    { shape: 'blink', period: 4.0, duration: 0.25 },
};

// Evaluate one anim param at time t. Supports two shapes:
//   - default (sin):   value = base + amp * sin(2π t / period)
//   - 'blink':         eye openness, ~1.0 except a brief close-and-open dip
//                      near phase 0. `duration` = seconds the blink takes.
function evalAnim(tSec, cfg) {
  if (cfg.shape === 'blink') {
    const phase = ((tSec % cfg.period) + cfg.period) % cfg.period; // 0..period
    const dur = cfg.duration ?? 0.2;
    if (phase >= dur) return 1.0; // eye open
    // Smooth close → open curve: 1 → 0 → 1 as phase goes 0 → dur/2 → dur
    return 1.0 - Math.sin((phase / dur) * Math.PI);
  }
  return cfg.base + cfg.amp * Math.sin((tSec * 2 * Math.PI) / cfg.period);
}

// ---- Which expressions to render ----
// Fields:
//   exp      → expression file (or null for none)
//   params   → static param overrides held for the whole loop
//   anim     → per-frame animated params: { ParamX: { base, amp, period } }
//              uses sin() to oscillate: value = base + amp * sin(2π t / period)
//              `t` is in seconds, loops naturally if period divides LOOP_SECONDS.
//              Merged over BASE_ANIM — task entries win for shared param IDs.
//
// Eye params are LEFT UNTOUCHED for most moods so auto-blink runs naturally.
// Only sleeping/winking/tired force eyes closed via params (those override blink).
const TASKS = [
  // Idle — subtle but full-body: breath drives body rise/fall, plus a gentle
  // head nod at the same period so it reads as a whole-body breath, not just
  // a head drifting on a static body.
  { slug: 'idle', exp: null, params: {},
    anim: {
      ParamMouthOpenY: { base: 0.02, amp: 0.02, period: 4 },
      ParamBodyAngleY: { base: 0.0, amp: 3.0, period: 4 },   // body lifts with breath
      ParamBodyAngleZ: { base: 0.0, amp: 2.0, period: 8 },   // slow trunk twist
      ParamAngleY:     { base: 0.0, amp: 4.0, period: 4 },   // head nod matches breath
    } },

  // Idle-while-talking: same full-body idle as above, plus speech-cadence mouth.
  { slug: 'idle_talking', exp: null, params: {},
    anim: {
      ParamMouthOpenY: { base: 0.25, amp: 0.25, period: 1.0 },
      ParamMouthForm:  { base: 0.0, amp: 0.4, period: 2.0 },
      ParamBodyAngleY: { base: 0.0, amp: 3.0, period: 4 },
      ParamBodyAngleZ: { base: 0.0, amp: 2.0, period: 8 },
      ParamAngleY:     { base: 0.0, amp: 4.0, period: 4 },
    } },

  // Happy — bouncy head nod + matching body bounce, wider eyes
  { slug: 'happy', exp: null, params: { ParamMouthForm: 1.0 },
    anim: {
      ParamMouthOpenY: { base: 0.15, amp: 0.08, period: 2 },
      ParamAngleY:     { base: 2.0, amp: 5.0, period: 2 },   // bouncy nod
      ParamBodyAngleY: { base: 0.0, amp: 4.0, period: 2 },   // body bounce
      ParamAngleZ:     { base: 0.0, amp: 3.0, period: 4 },   // head wiggle
    } },

  // Excited — larger, faster everything; head bobs vigorously
  { slug: 'excited', exp: '[star].exp3.json', params: { ParamMouthForm: 1.0 },
    anim: {
      ParamMouthOpenY: { base: 0.3, amp: 0.2, period: 1.5 },
      ParamAngleY:     { base: 0.0, amp: 8.0, period: 1.0 }, // big fast bob
      ParamAngleX:     { base: 0.0, amp: 7.0, period: 2.0 }, // head sweeping
      ParamBodyAngleX: { base: 0.0, amp: 6.0, period: 2.0 },
      ParamBodyAngleY: { base: 0.0, amp: 5.0, period: 1.0 },
    } },

  // Love — slow dreamy side-to-side sway, head tilt
  { slug: 'love', exp: '[love and blush].exp3.json', params: { ParamMouthForm: 1.0 },
    anim: {
      ParamMouthOpenY: { base: 0.1, amp: 0.05, period: 4 },
      ParamAngleX:     { base: 0.0, amp: 7.0, period: 8.0 }, // wide slow sway
      ParamAngleZ:     { base: 0.0, amp: 6.0, period: 8.0 }, // matching tilt
      ParamBodyAngleX: { base: 0.0, amp: 5.0, period: 8.0 },
    } },

  // Laughing — heavy vertical bobbing locked to the laugh rhythm
  { slug: 'laughing', exp: '[star].exp3.json', params: { ParamMouthForm: 1.0 },
    anim: {
      ParamMouthOpenY: { base: 0.4, amp: 0.35, period: 0.8 },
      ParamAngleY:     { base: -2.0, amp: 7.0, period: 0.8 },  // head bobs with laugh
      ParamBodyAngleY: { base: 0.0, amp: 5.0, period: 0.8 },
      ParamAngleZ:     { base: 0.0, amp: 4.0, period: 1.6 },
    } },

  // Sassy — persistent head tilt + little confident toss, hip-cocked attitude
  { slug: 'sassy', exp: 'protruding tongue.exp3.json',
    params: { ParamAngleZ: -6.0 },                               // static cocky tilt
    anim: {
      ParamAngleX:     { base: 4.0, amp: 4.0, period: 8.0 },   // looking off to side
      ParamBodyAngleX: { base: -3.0, amp: 3.0, period: 8.0 },
    } },

  // Smug — slight head-up tilt, tiny self-satisfied bob
  { slug: 'smug', exp: 'grimace2.exp3.json',
    params: { ParamAngleY: 4.0 },                                // chin up
    anim: {
      ParamMouthOpenY: { base: 0.05, amp: 0.03, period: 4 },
      ParamAngleZ:     { base: 3.0, amp: 2.0, period: 8 },      // subtle tilt
      ParamAngleX:     { base: 0.0, amp: 2.0, period: 4 },
    } },

  // Sad — head drooped, slow gentle sway, downcast
  { slug: 'sad', exp: 'grimace1.exp3.json',
    params: { ParamAngleY: -10.0 },                              // head down
    anim: {
      ParamMouthOpenY: { base: 0.05, amp: 0.02, period: 4 },
      ParamAngleX:     { base: 0.0, amp: 2.0, period: 8.0 },    // gentle slow sway
      ParamBodyAngleX: { base: 0.0, amp: 2.0, period: 8.0 },
    } },

  // Crying — heavy head droop + trembling sob-shakes
  { slug: 'crying', exp: 'grimace1.exp3.json',
    params: { ParamEyeLOpen: 0.3, ParamEyeROpen: 0.3, ParamAngleY: -8.0 },
    anim: {
      ParamMouthOpenY: { base: 0.3, amp: 0.12, period: 0.8 },
      ParamAngleZ:     { base: 0.0, amp: 3.0, period: 0.8 },    // sob-trembles
      ParamBodyAngleY: { base: 0.0, amp: 3.0, period: 0.8 },    // shoulders heave
    } },

  // Tired — droopy head, very slow motion
  { slug: 'tired', exp: null,
    params: { ParamEyeLOpen: 0.4, ParamEyeROpen: 0.4, ParamAngleY: -6.0 },
    anim: {
      ParamMouthOpenY: { base: 0.05, amp: 0.02, period: 4 },
      ParamAngleX:     { base: 0.0, amp: 2.0, period: 8.0 },
      ParamAngleZ:     { base: 2.0, amp: 3.0, period: 8.0 },
    } },

  // Sleeping — head fully tilted, only slow breathing mouth & body
  { slug: 'sleeping', exp: null,
    params: { ParamEyeLOpen: 0.0, ParamEyeROpen: 0.0, ParamAngleZ: 12, ParamAngleY: -6 },
    anim: {
      ParamMouthOpenY: { base: 0.1, amp: 0.08, period: 4 },
      ParamBodyAngleX: { base: 0.0, amp: 1.5, period: 8.0 },    // very gentle rise/fall
    } },

  // Yawning — head tilts back during the yawn peak
  { slug: 'yawning', exp: null,
    anim: {
      ParamMouthOpenY: { base: 0.55, amp: 0.45, period: 4 },
      ParamEyeLOpen:   { base: 0.5, amp: 0.4, period: 4 },
      ParamEyeROpen:   { base: 0.5, amp: 0.4, period: 4 },
      ParamAngleY:     { base: 2.0, amp: 7.0, period: 4 },      // head back on yawn
    },
    params: {} },

  // Angry — quick head shakes, tense forward lean
  { slug: 'angry', exp: '[angry].exp3.json',
    params: { ParamAngleY: -3.0 },                               // brow-forward
    anim: {
      ParamMouthOpenY: { base: 0.4, amp: 0.15, period: 0.8 },
      ParamAngleX:     { base: 0.0, amp: 6.0, period: 1.0 },    // shake
      ParamBodyAngleX: { base: 0.0, amp: 4.0, period: 1.0 },
    } },

  // Grumpy — head low, minimal motion, glowering
  { slug: 'grumpy', exp: '[desgust].exp3.json',
    params: { ParamAngleY: -5.0 },
    anim: {
      ParamMouthOpenY: { base: 0.05, amp: 0.03, period: 4 },
      ParamAngleX:     { base: -2.0, amp: 3.0, period: 8.0 },   // side-eye
    } },

  // Surprised — head snaps back, then settles; wide body flinch
  { slug: 'surprised', exp: null,
    params: { ParamEyeLOpen: 1.2, ParamEyeROpen: 1.2 },
    anim: {
      ParamMouthOpenY: { base: 0.55, amp: 0.08, period: 4 },
      ParamAngleY:     { base: 3.0, amp: 4.0, period: 4 },      // jerk back
      ParamBodyAngleY: { base: 0.0, amp: 3.0, period: 4 },
    } },

  // Confused — head rocks side-to-side (ParamAngleZ oscillation)
  { slug: 'confused', exp: '[sweat].exp3.json',
    anim: {
      ParamMouthOpenY: { base: 0.1, amp: 0.05, period: 2 },
      ParamAngleZ:     { base: 0.0, amp: 8.0, period: 4 },      // big tilt rocking
      ParamAngleX:     { base: 0.0, amp: 4.0, period: 4 },
    } },

  // Embarrassed — head turned aside, downward glance
  { slug: 'embarrassed', exp: '[love and blush].exp3.json',
    params: { ParamAngleY: -3.0 },
    anim: {
      ParamMouthOpenY: { base: 0.1, amp: 0.05, period: 2 },
      ParamAngleX:     { base: -7.0, amp: 3.0, period: 8 },     // looking away
      ParamAngleZ:     { base: -3.0, amp: 2.0, period: 8 },
    } },

  // Bored — head loll drifting, slow
  { slug: 'bored', exp: '[desgust].exp3.json',
    params: { ParamEyeLOpen: 0.55, ParamEyeROpen: 0.55, ParamAngleY: -4.0 },
    anim: {
      ParamMouthOpenY: { base: 0.05, amp: 0.02, period: 4 },
      ParamAngleZ:     { base: 0.0, amp: 6.0, period: 8.0 },     // slow head loll
      ParamAngleX:     { base: 0.0, amp: 4.0, period: 8.0 },
    } },

  // Winking — real gesture: left eye closes and reopens quickly once per loop.
  // Right eye stays locked open (no blink, because she's holding eye contact).
  { slug: 'winking', exp: null,
    params: { ParamMouthForm: 1.0, ParamEyeROpen: 1.0 },           // right eye held open
    anim: {
      ParamEyeLOpen:   { shape: 'blink', period: 8.0, duration: 0.6 }, // snappy wink
      ParamMouthOpenY: { base: 0.15, amp: 0.05, period: 2 },
      ParamAngleZ:     { base: 3.0, amp: 3.0, period: 8 },
      ParamAngleX:     { base: 2.0, amp: 3.0, period: 8 },
    } },

  // Eating — head bobs with chewing rhythm, body leans slightly forward
  { slug: 'eating', exp: '[drink].exp3.json',
    params: { ParamAngleY: -3.0 },                                // slight forward lean
    anim: {
      ParamMouthOpenY: { base: 0.3, amp: 0.25, period: 0.8 },
      ParamAngleY:     { base: -2.0, amp: 3.0, period: 0.8 },    // chew bob
      ParamBodyAngleY: { base: 0.0, amp: 2.0, period: 0.8 },
    } },

  // Yes — emphatic head nod. Almost all the motion is on the head (ParamAngleY);
  // body stays nearly still so the head bouncing reads clearly. 2 nods/sec.
  { slug: 'yes', exp: null, params: { ParamBodyAngleX: 0.0 },    // kill base body sway
    anim: {
      ParamMouthOpenY: { base: 0.05, amp: 0.03, period: 4 },
      ParamAngleY:     { base: -4.0, amp: 20.0, period: 0.5 },   // dominant head nod
      ParamBodyAngleY: { base: 0.0, amp: 0.8, period: 0.5 },     // tiny body follow
    } },

  // No — emphatic head shake. Same cadence but on the X axis.
  { slug: 'no', exp: null, params: {},
    anim: {
      ParamMouthOpenY: { base: 0.05, amp: 0.03, period: 4 },
      ParamAngleX:     { base: 0.0, amp: 18.0, period: 0.5 },    // big fast shake
      ParamBodyAngleX: { base: 0.0, amp: 5.0, period: 0.5 },     // body sways with
    } },
];

async function startServer() {
  return new Promise((resolvePromise) => {
    const proc = spawn('npx', [
      'http-server', ROOT,
      '-p', String(PORT),
      '-s',              // silent-ish
      '-c-1',            // no caching
      '--cors',
    ], { stdio: ['ignore', 'pipe', 'pipe'] });
    // Give it a moment to bind the port
    setTimeout(() => resolvePromise(proc), 1500);
  });
}

async function main() {
  console.log('[render] starting http-server...');
  const server = await startServer();
  console.log(`[render] server up at http://127.0.0.1:${PORT}`);

  // Fresh output dir
  if (existsSync(OUT)) await rm(OUT, { recursive: true, force: true });
  await mkdir(OUT, { recursive: true });

  console.log('[render] launching puppeteer...');
  const browser = await puppeteer.launch({
    headless: 'new',
    args: ['--disable-web-security', '--no-sandbox'],
  });

  try {
    const page = await browser.newPage();
    await page.setViewport({ width: 1100, height: 1100, deviceScaleFactor: 1 });

    page.on('console', (msg) => {
      console.log(`[browser] ${msg.type()}: ${msg.text()}`);
    });
    page.on('pageerror', (err) => console.error('[pageerror]', err.toString()));

    await page.goto(`http://127.0.0.1:${PORT}/render.html`, { waitUntil: 'networkidle0' });

    const modelUrl = `http://127.0.0.1:${PORT}/model/Grasshopper.model3.json`;
    console.log('[render] loading model...');
    const loadRes = await page.evaluate((url) => window.loadModel(url), modelUrl);
    if (!loadRes.ok) throw new Error(`load failed: ${loadRes.error}`);
    console.log(`[render] model loaded (${loadRes.width}x${loadRes.height})`);

    // Tiny settle so the model is at rest pose before tasks swap expressions
    await page.evaluate(async () => {
      for (let i = 0; i < 15; i++) window.step(33);
    });

    // Optional filter — `SLUGS=yes,no node render.js` only renders those tasks.
    const filter = process.env.SLUGS?.split(',').map((s) => s.trim()).filter(Boolean);
    const toRender = filter?.length ? TASKS.filter((t) => filter.includes(t.slug)) : TASKS;
    if (filter?.length) console.log(`[render] filtered to: ${toRender.map((t) => t.slug).join(', ')}`);

    for (const task of toRender) {
      console.log(`[render] ${task.slug}  exp=${task.exp ?? '(none)'}  params=${JSON.stringify(task.params)}`);
      await renderTask(page, task);
    }

    console.log('[render] all done ✅');
  } finally {
    await browser.close();
    server.kill('SIGTERM');
  }
}

async function renderTask(page, task) {
  // Reset to default
  await page.evaluate(() => {
    if (window.clearExpression) window.clearExpression();
  });

  // Apply expression if present
  if (task.exp) {
    const expUrl = `http://127.0.0.1:${PORT}/model/${encodeURIComponent(task.exp)}`;
    const res = await page.evaluate((url) => window.applyExpression(url), expUrl);
    if (!res.ok) console.warn(`  expression failed: ${res.error}`);
  }

  // Apply parameter overrides (after expression so they take priority)
  if (task.params) {
    for (const [id, value] of Object.entries(task.params)) {
      await page.evaluate((pid, v) => window.setParam(pid, v), id, value);
    }
  }

  // Merge base idle motion with the task's animated params. Task entries win
  // for shared param ids; a param that's forced statically in task.params gets
  // pulled out of the merged anim entirely (static values must hold).
  const mergedAnim = { ...BASE_ANIM, ...(task.anim || {}) };
  for (const staticId of Object.keys(task.params || {})) {
    delete mergedAnim[staticId];
  }

  // Warmup: drive the same animated+static params for WARMUP_STEPS frames BEFORE
  // capturing anything. This lets physics (hair/cloth) converge to the steady
  // periodic orbit that matches our inputs, so the captured window starts already
  // in a repeating state.
  await page.evaluate(async (steps, dt, fps, statics, anim) => {
    // Inlined evalAnim (can't pass functions through page.evaluate)
    const evalA = (t, cfg) => {
      if (cfg.shape === 'blink') {
        const phase = ((t % cfg.period) + cfg.period) % cfg.period;
        const dur = cfg.duration ?? 0.2;
        if (phase >= dur) return 1.0;
        return 1.0 - Math.sin((phase / dur) * Math.PI);
      }
      return cfg.base + cfg.amp * Math.sin((t * 2 * Math.PI) / cfg.period);
    };
    for (let i = 0; i < steps; i++) {
      const tSec = i / fps;
      for (const [id, cfg] of Object.entries(anim)) window.setParam(id, evalA(tSec, cfg));
      for (const [id, v] of Object.entries(statics)) window.setParam(id, v); // statics win
      window.step(dt);
    }
  }, WARMUP_STEPS, FRAME_DT_MS, FPS, task.params || {}, mergedAnim);

  // Capture the frames — step the simulation between each so physics plays out
  const dir = join(OUT, task.slug);
  await mkdir(dir, { recursive: true });

  // Capture the raw, longer sequence; we'll trim to the optimal loop later.
  // Continue the `t` clock from warmup so the sin phase is continuous.
  const rawDir = join(dir, '.raw');
  await mkdir(rawDir, { recursive: true });

  for (let i = 0; i < CAPTURE_FRAMES; i++) {
    const tSec = (WARMUP_STEPS + i) / FPS;

    const animValues = {};
    for (const [id, cfg] of Object.entries(mergedAnim)) {
      animValues[id] = evalAnim(tSec, cfg);
    }
    const staticParams = { ...(task.params || {}) };

    const dataUrl = await page.evaluate((dt, statics, anims) => {
      for (const [id, v] of Object.entries(anims)) window.setParam(id, v);
      for (const [id, v] of Object.entries(statics)) window.setParam(id, v); // statics win
      window.step(dt);
      return window.capture();
    }, FRAME_DT_MS, staticParams, animValues);

    const buffer = Buffer.from(dataUrl.split(',')[1], 'base64');
    const filename = `frame_${String(i).padStart(3, '0')}.png`;
    await writeFile(join(rawDir, filename), buffer);
  }
  console.log(`  captured ${CAPTURE_FRAMES} raw frames after ${WARMUP_SECONDS}s warmup`);

  // Find the best looping window — frame pair (start, end) with smallest visual diff
  const { startFrame, endFrame, score, perPixel } =
    await findBestLoop(rawDir, MIN_LOOP_FRAMES, MAX_LOOP_FRAMES);
  const loopLen = endFrame - startFrame;
  console.log(`  best loop: frames ${startFrame}..${endFrame} (${loopLen} = ${(loopLen / FPS).toFixed(2)}s)  per-pixel=${perPixel.toFixed(2)}`);

  if (perPixel <= LOOP_DIFF_BAILOUT) {
    // Good forward loop — copy selected frames to the task dir
    for (let i = 0; i < loopLen; i++) {
      const src = join(rawDir, `frame_${String(startFrame + i).padStart(3, '0')}.png`);
      const dst = join(dir, `frame_${String(i).padStart(3, '0')}.png`);
      await rename(src, dst);
    }
  } else {
    // Fallback: ping-pong (bounce). Take frames start..end once forward, then
    // end-1..start+1 backward. This guarantees a seamless loop at the cost of
    // some visual unnaturalness. Warn loudly so we can tune the task instead.
    console.warn(`  ⚠️  per-pixel diff ${perPixel.toFixed(2)} > ${LOOP_DIFF_BAILOUT}; falling back to bounce`);
    const forward = [];
    for (let i = 0; i < loopLen; i++) forward.push(startFrame + i);
    // reverse pass: skip the endpoints so we don't hold them for 2 frames each
    const reverse = [];
    for (let i = loopLen - 2; i > 0; i--) reverse.push(startFrame + i);
    const sequence = [...forward, ...reverse];
    for (let i = 0; i < sequence.length; i++) {
      const src = join(rawDir, `frame_${String(sequence[i]).padStart(3, '0')}.png`);
      const dst = join(dir, `frame_${String(i).padStart(3, '0')}.png`);
      await rename(src, dst);
    }
  }

  // Clean up raw frames
  await rm(rawDir, { recursive: true, force: true });
}

// Find the pair of frames (start, end) with smallest visual diff, constrained so
// that (end - start) is in [minLoopFrames, maxLoopFrames]. We compare 128x128
// RGBA thumbnails (alpha matters — much of the frame is transparent background).
//
// We also penalize motion-direction mismatch: if frame `start` looks like frame
// `end`, we also want frame `start+1` to look like frame `end+1` — otherwise
// the loop point will snap in the opposite direction the animation was heading.
async function findBestLoop(rawDir, minLoopFrames, maxLoopFrames) {
  const files = (await readdir(rawDir))
    .filter((f) => f.endsWith('.png'))
    .sort();

  const SIZE = 128;
  const thumbs = await Promise.all(
    files.map((f) =>
      sharp(join(rawDir, f))
        .resize(SIZE, SIZE, { fit: 'fill' })
        .ensureAlpha()
        .raw()
        .toBuffer()
    )
  );

  // L1 (sum of absolute differences) — cheap, and doesn't saturate like L2
  // does when most pixels are identical. Returns an integer diff.
  function diff(a, b) {
    let s = 0;
    for (let i = 0; i < a.length; i++) {
      const d = a[i] - b[i];
      s += d < 0 ? -d : d;
    }
    return s;
  }

  const n = thumbs.length;
  let bestScore = Infinity;
  let bestS = 0;
  let bestE = Math.min(minLoopFrames, n - 1);

  for (let s = 0; s + minLoopFrames < n; s++) {
    const eMax = Math.min(s + maxLoopFrames, n - 1);
    const eMin = s + minLoopFrames;
    for (let e = eMin; e <= eMax; e++) {
      // Static match: end frame should look like start frame
      const staticDiff = diff(thumbs[s], thumbs[e]);
      // Motion match: the step AFTER end should look like the step after start.
      // This keeps velocity continuous through the loop point.
      let motionDiff = 0;
      if (s + 1 < n && e + 1 < n) {
        motionDiff = diff(thumbs[s + 1], thumbs[e + 1]);
      }
      const score = staticDiff + motionDiff;
      if (score < bestScore) {
        bestScore = score;
        bestS = s;
        bestE = e;
      }
    }
  }

  // Normalize: bestScore is a sum of |a-b| across 128*128*4 channels for two
  // frame pairs (static + motion). Dividing gives the average per-pixel-channel
  // diff — a readable 0..255 number.
  const perPixel = bestScore / (SIZE * SIZE * 4 * 2);
  return { startFrame: bestS, endFrame: bestE, score: bestScore, perPixel };
}

main().catch((err) => {
  console.error('[render] FATAL', err);
  process.exit(1);
});
