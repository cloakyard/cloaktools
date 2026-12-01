import { copyFileSync, mkdirSync } from 'node:fs';
import { resolve } from 'node:path';

const root = resolve(import.meta.dirname, '..');
const site = resolve(root, 'apps/site/public');
for (const name of ['cloaktools-mark.svg', 'cloaktools-mark-light.svg', 'cloaktools-mark-dark.svg', 'cloaktools-app-icon.svg']) {
  copyFileSync(resolve(root, 'assets/logo', name), resolve(site, name));
}
copyFileSync(resolve(root, 'assets/icon/Previews/Default-512.png'), resolve(site, 'cloaktools.png'));
mkdirSync(resolve(site, 'images'), { recursive: true });
for (const appearance of ['light', 'dark']) {
  const name = `workbench-${appearance}.png`;
  copyFileSync(resolve(root, 'assets/screenshots', name), resolve(site, 'images', name));
}
copyFileSync(resolve(root, 'assets/social/og.png'), resolve(site, 'og.png'));
