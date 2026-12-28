# Morphe_Builds

Automated Morphe-patched APKs for my phone — **arm64-v8a, non-root**.

## Apps built

<!-- apps-table-start -->
| App | Version | Patches source | Description | Last updated (IST) | Download |
|---|---|---|---|---|---|
| YouTube | 21.35.448 | Morphe Patches (144 patches) | Ad-free with SponsorBlock, background playback, downloads, picture-in-picture, Return YouTube Dislike, DeArrow, Shorts controls, swipe controls, playback speed/quality and theme/layout tweaks | 10:04 pm on 25/12 | [Download](https://github.com/batmann777/Morphe_Builds/releases/download/morphe-2.8.0/YouTube-Morphe-21.35.448-arm64-v8a.apk) |
| YT Music | 9.35.54 | Morphe Patches (73 patches) | Ad-free with background playback, downloads and smart downloads, crossfade, SponsorBlock, third-party lyrics, scrobbling and Android Auto support | 10:04 pm on 25/12 | [Download](https://github.com/batmann777/Morphe_Builds/releases/download/morphe-2.8.0/YTMusic-Morphe-9.35.54-arm64-v8a.apk) |
| Reddit | 2026.40.0 | Morphe Patches (101 patches) | Ad-free with downloads, guest and private browsing, NSFW fixes, tracker blocking, and feed/comment/layout customization | 10:03 pm on 25/12 | [Download](https://github.com/batmann777/Morphe_Builds/releases/download/morphe-2.8.0/Reddit-Morphe-2026.40.0-arm64-v8a.apk) |
| Google Photos | 8.2.1.1030128190 | De-Vanced Patches (3 patches — Photos isn't covered by official Morphe patches) | Unlimited storage and Pixel-exclusive features (device spoof), with MicroG sign-in | 10:06 pm on 26/12 | [Download](https://github.com/batmann777/Morphe_Builds/releases/download/devanced-2.0.0/Photos-Morphe-8.2.1.1030128190-arm64-v8a.apk) |
| Lagguy Wallpapers | 40.0.44 | hxreborn Patches (2 patches) | Premium unlocked — Pro collections, wide walls, original-size downloads and unlimited saves (needs a signed-in account), with MicroG sign-in | 12:49 am on 29/12 | [Download](https://github.com/batmann777/Morphe_Builds/releases/download/hxreborn-1.115.0/Lagguy-Morphe-40.0.44-arm64-v8a.apk) |
| MicroG-RE | 8.0.1 | Morphe MicroG-RE (not patched — companion app) | Google sign-in for the patched apps on non-root phones — install this first, then the app, and sign in through it | 4:04 am on 28/12 | [Download](https://github.com/batmann777/Morphe_Builds/releases/download/morphe-2.8.0/microg-8.0.1.apk) |
<!-- apps-table-end -->

Versions are not hardcoded — the builder asks the Morphe CLI
(`list-versions`) what each patch bundle currently recommends, and it
keeps this table (version, last-updated time, direct download link)
current automatically: an app's time changes only when that app is
actually rebuilt, not when it is carried over unchanged.

## How it works

A GitHub Actions workflow (`.github/workflows/build-youtube-morphe.yml`) runs
**every two hours** (on the hour IST) and executes [`scripts/build.sh`](scripts/build.sh),
which for each app:

1. Checks the latest stable releases of
   [Morphe Desktop](https://github.com/MorpheApp/morphe-desktop),
   [Morphe Patches](https://github.com/MorpheApp/morphe-patches),
   [De-Vanced Patches](https://github.com/RookieEnough/De-Vanced),
   [hxreborn Patches](https://github.com/hxreborn/morphe-patches)
   (downloads verified against the SHA-256 digests GitHub publishes).
2. Works out the recommended app version for the current patch bundles.
3. Downloads the stock APK from the archive.org `jhc-apks` archive (the
   same source the community builders use; size-verified), patches it with
   the default patch set, strips every ABI except **arm64-v8a**, verifies
   the result, and signs it. Exception: Lagguy stock is
   **self-hosted** in this repo (release tagged `stock-lagguy-<version>`)
   because the APK mirrors block CI downloads
   behind Cloudflare; if a patch bundle ever requires a newer base, that
   one stock file has to be refreshed manually and that app's build
   retries until it appears.
4. Publishes **one GitHub Release per patch bundle**, so each bundle's
   apps update independently:
   - `morphe-<morphepatchver>` — YouTube, YT Music, Reddit
   - `devanced-<devancedver>` — Google Photos
   - `hxreborn-<hxrebornver>` — Lagguy Wallpapers

   Each release also carries a copy of Morphe MicroG-RE.
5. **Incremental:** a bundle's release is created only when that bundle's
   version changes — an hxreborn update never touches the Morphe release.
   Within a release, only apps whose recommended version changed are
   repatched; unchanged apps are carried over from that bundle's previous
   release — the APK is copied across and verified against the SHA-256
   digest GitHub recorded for it. The release notes mark each app
   **Rebuilt** or **Carried over**.

Apps already current in their bundle's release are skipped. If one app
fails (e.g. a new recommended version isn't in the stock archive yet),
the other bundles still publish and the failed app retries on the next
run (two hours later). You can also trigger a build manually from the
**Actions** tab (*Build YouTube Morphe → Run workflow*, with an optional
force-rebuild).

## Install on the phone

- **YouTube / YT Music / Google Photos / Lagguy Wallpapers:** install the
  **MicroG-RE** APK from the app's release first (required for Google sign-in on
  non-root), then the patched APK, then sign in via MicroG. Lagguy's
  premium unlock needs a signed-in account.
- **Reddit:** just install the patched APK and sign in as usual.

## Signing

All builds are signed with the keystore in [`keystore/`](keystore/)
(base64-encoded so it can live in git; password `morphe-builds`, alias
`Morphe`). Using one fixed keystore means every new release installs over
the previous one — no uninstall/reinstall dance. This key only signs these
personal sideload builds; don't reuse it for anything else.

## Notes

- For personal use. YouTube, YT Music, Google Photos and Reddit are
  trademarks of their respective owners; Morphe patches are GPLv3, from
  the MorpheApp project; De-Vanced patches are by RookieEnough; Lagguy
  patches are by hxreborn.
