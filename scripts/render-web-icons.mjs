// Authoring tool. Uses the same browser setup as docs/air/render-social.mjs.
import { readFile, writeFile } from 'node:fs/promises';
import { Buffer } from 'node:buffer';

const source = new URL('../assets/logo/', import.meta.url);
const target = new URL('../apps/site/public/', import.meta.url);
const { default: puppeteer } = await import(process.env.PUPPETEER_MODULE || 'puppeteer-core');
const browser = await puppeteer.launch({
  executablePath: process.env.CHROME_PATH || process.env.CHROME_BIN || '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome',
});
try {
  const page = await browser.newPage();
  await page.emulateMediaFeatures([{ name: 'prefers-color-scheme', value: 'light' }]);
  for (const [input, output, size, background] of [
    ['cloaktools-mark-light.svg', 'cloaktools-favicon.png', 180, 'transparent'],
    ['cloaktools-app-icon.svg', 'cloaktools.png', 512, '#F0F2F6'],
  ]) {
    const svg = await readFile(new URL(input, source));
    await page.setViewport({ width: size, height: size, deviceScaleFactor: 1 });
    await page.setContent(`<style>body{margin:0;background:${background}}img{display:block;width:100%;height:100%}</style><img src="data:image/svg+xml;base64,${svg.toString('base64')}">`);
    await page.evaluate(() => document.images[0].decode());
    const rendered = Buffer.from(await page.screenshot({ omitBackground: true }));
    const destination = new URL(output, target);
    if (process.argv.includes('--check')) {
      if (!rendered.equals(await readFile(destination))) throw new Error(`Regenerate ${output}`);
    } else {
      await writeFile(destination, rendered);
    }
  }
} finally {
  await browser.close();
}
