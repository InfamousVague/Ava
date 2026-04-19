// Bake rendered frames into the Ava Watch App bundle.
// Reads from out/<slug>/*.png (1024x1024) and writes 480x480 PNGs
// to "Ava Watch App/Resources/Animations/<slug>/*.png".
//
// Usage: node bake.js
//
// Keeps 30fps (every frame). Uses PNG with transparency preserved.
// To reduce bundle size later, drop SIZE or switch to HEIC.

import { readdir, mkdir, rm, stat } from 'node:fs/promises';
import { existsSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import sharp from 'sharp';

const __dirname = dirname(fileURLToPath(import.meta.url));
const SRC = join(__dirname, 'out');
const DST = join(__dirname, '..', '..', 'Ava Watch App', 'Resources', 'Animations');
const SIZE = 480;

async function dirSize(dir) {
  let total = 0;
  async function walk(d) {
    const entries = await readdir(d, { withFileTypes: true });
    for (const e of entries) {
      const p = join(d, e.name);
      if (e.isDirectory()) await walk(p);
      else total += (await stat(p)).size;
    }
  }
  await walk(dir);
  return total;
}

async function main() {
  if (existsSync(DST)) await rm(DST, { recursive: true, force: true });
  await mkdir(DST, { recursive: true });

  const slugs = (await readdir(SRC))
    .filter((s) => !s.startsWith('.'))
    .sort();

  let totalFrames = 0;
  for (const slug of slugs) {
    const srcDir = join(SRC, slug);
    const dstDir = join(DST, slug);
    await mkdir(dstDir, { recursive: true });

    const files = (await readdir(srcDir))
      .filter((f) => f.endsWith('.png'))
      .sort();

    await Promise.all(
      files.map((f) =>
        sharp(join(srcDir, f))
          .resize(SIZE, SIZE, {
            fit: 'contain',
            background: { r: 0, g: 0, b: 0, alpha: 0 },
          })
          // Palette PNG ≈ 5× smaller than truecolor for this kind of content
          // (character on transparent bg). Quality 80 is visually lossless for
          // our gradient-heavy shading on a Watch-size display.
          .png({ compressionLevel: 9, palette: true, quality: 80 })
          .toFile(join(dstDir, f))
      )
    );

    totalFrames += files.length;
    console.log(`  ${slug.padEnd(16)} ${files.length} frames`);
  }

  const bytes = await dirSize(DST);
  console.log(
    `\nbaked ${slugs.length} animations, ${totalFrames} frames, ` +
      `${(bytes / 1024 / 1024).toFixed(1)} MB total`
  );
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
