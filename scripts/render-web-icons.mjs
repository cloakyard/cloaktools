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
  for (const [input, output, size, homeScreen] of [
    ['cloaktools-mark-light.svg', 'cloaktools-favicon.png', 180, false],
    ['cloaktools-app-icon.svg', 'cloaktools.png', 512, true],
  ]) {
    const svg = await readFile(new URL(input, source));
    await page.setViewport({ width: size, height: size, deviceScaleFactor: 1 });
    await page.setContent('<style>body{margin:0}img{display:block;width:100%;height:100%}</style><img alt="">');
    await page.evaluate(async ({ source, homeScreen }) => {
      const svg = new DOMParser().parseFromString(source, 'image/svg+xml');
      if (homeScreen) {
        // iOS supplies the outer mask. Extend the field without rescaling the artwork.
        const field = svg.querySelector('#field > .air-icon-field');
        const contour = svg.querySelector('.air-icon-contour');
        if (!field || !contour) throw new Error('Expected the Air field and contour');
        svg.documentElement.insertBefore(field.cloneNode(false), field.parentElement.parentElement);
        contour.remove();
      }
      const image = document.images[0];
      image.src = 'data:image/svg+xml;charset=utf-8,' + encodeURIComponent(
        new XMLSerializer().serializeToString(svg)
      );
      await image.decode();
    }, { source: svg.toString('utf8'), homeScreen });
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
