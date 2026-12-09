# CloakTools identity and captures

A silver spanner and an amber screwdriver sit in a frosted cobalt tool case. The case uses `#2862DA` in light appearance and `#427BE4` in dark appearance, against Air’s cool gray and graphite surfaces.

## Product marks

`icon/CloakTools.icon` is the editable macOS 27 Icon Composer document. Its three depth groups hold the rear tray, both tools, and the case and latch. Xcode supplies the platform mask and compiles the layered icon and ICNS fallback directly into the application.

`logo/cloaktools-app-icon.svg` is the square vector version. `logo/cloaktools-mark.svg` is the circular, appearance-aware web mark. The website header uses the matching `-light.svg` and `-dark.svg` circular assets in a picture element to respond to live appearance changes.

From the repository root, regenerate the native previews, About assets, sidebar artwork and website copies with:

```sh
swift scripts/make-app-icon.swift
apps/macos/scripts/export-sidebar-icon.sh assets/icon/CloakTools.icon
node scripts/render-web-icons.mjs
node scripts/sync-brand.mjs
```

The exporter writes Default, Dark, Clear and Tinted previews into `icon/Previews` plus small sizes and the About catalog. The web icon renderer uses the same Chrome and `PUPPETEER_MODULE` settings as the social renderer. It exports a transparent 180 px circular favicon and an opaque 512 px square for home-screen bookmarks to `apps/site/public`. Website development and production builds copy the editable web masters, screenshots and social card. The installer background uses the fixed light family mark from its own source directory.

## Website captures and social card

`screenshots/workbench-light.png` and `screenshots/workbench-dark.png` are 2000 × 1504 captures of the native Workbench on macOS 27.2.1. Both show the Maintenance tab in App Management, including Homebrew and App Store updates, cleanup and security advisories. The site build copies them into `apps/site/public/images/`, and the root README uses the same pair.

The older `roadmap-{light,dark}.png` Conversions captures remain historical evidence for the November 16 native audit. They are no longer website inputs. Other dated screenshots referenced by verification documents also remain intact.

`social/og.png` is a designed Air 1.7.5 card, not an app screenshot. Its configuration is `artwork/social.json`; the full shared template and renderer are in `docs/air`. Build the site, run `node docs/air/render-social.mjs` with the documented browser-authoring dependency, rebuild and run website verification. The initial November 17 card was captured through the host’s approved browser-control tool using that exact template, light appearance, reduced motion, a 2× settled-artwork crop and a 1× 1200 × 630 PNG export. Browser layout evidence accompanies the Air audit.

The sidebar uses 44- and 88-pixel renditions of the 44-point product icon for standard and Retina displays. Regenerate its light and dark artwork from the repository root with `apps/macos/scripts/export-sidebar-icon.sh assets/icon/CloakTools.icon`. The exporter downsamples a 1024-pixel Icon Composer render of each appearance.
