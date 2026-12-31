# CloakTools dependency verification · 2026-12-31

## Dependencies and project skills

Astro 7.5.5 and Wrangler 4.177.0 were verified with a clean npm install. TypeScript remains at 6.0.3 because @astrojs/check 0.9.12 supports TypeScript 5 and 6. The production build, Worker dry run, Knip, Air 1.11.5 contract and portability checks passed. The package audit reported zero known vulnerabilities. The family check verified the installed skills, locked revisions and Claude Code links. The updated animation skills are `emil-design-eng` and `improve-animations`.

## Landing and recovery

The local production preview passed 120 home layouts and 48 secondary layouts in Chrome, including privacy and missing pages. The matrix covered 30 widths from 320 to 1920 pixels, light and dark appearances, and two text sizes. Screenshots were reviewed at 390, 1280 and 1440 pixels. Chrome and WebKit passed the menu and script-free recovery checks. These are browser simulations. Physical device testing remains separate.

## Feature checks

Across seven website routes, 1,088 layout and state checks and 432 keyboard checks passed. The refreshed codec sources built locally. The dependency check, native build with Sparkle 2.11.2, 278 core tests and 83 hosted tests passed. Manual Finder integration and physical-device acceptance remain outside this run. No native release was published.
