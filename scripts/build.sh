#!/usr/bin/env bash
# Morphe multi-app builder — ONE combined release (runs every two hours).
# Checks Morphe Desktop + patch bundle releases, resolves the recommended
# version of each app, patches whatever is new (arm64-v8a, non-root, default
# patches) and publishes everything in a SINGLE GitHub Release per
# patch-bundle combination, tagged:
#   build-<desktopVer>-<morphePatchesVer>-<devancedVer>-<pixelboardVer>-<hxrebornVer>-<hevalVer>
#
# Incremental: when a new bundle combination appears, only the apps whose
# own patch bundle (or recommended app version) actually changed are
# repatched. Unchanged apps are carried over from the previous combined
# release — their APK is copied across and verified against the SHA-256
# digest GitHub recorded for it, never repatched.
#
# Apps:
#   YouTube       com.google.android.youtube             Morphe patches
#   YT Music      com.google.android.apps.youtube.music  Morphe patches
#   Reddit        com.reddit.frontpage                   Morphe patches
#   Google Photos com.google.android.apps.photos         De-Vanced patches
#                 (Photos is not covered by official Morphe patches)
#   Gboard        com.google.android.inputmethod.latin   PixelBoard patches
#                 (stock .apkm is self-hosted in this repo under a
#                  stock-gboard-<version> release: APK mirrors block CI
#                  downloads behind Cloudflare)
#   Lagguy        com.lagguy.wallpapers                 hxreborn patches
#                 (stock .xapk is self-hosted in this repo under a
#                  stock-lagguy-<version> release, same reason)
#   Brave         com.brave.browser                    Heval patches
#                 (stock comes straight from brave/brave-browser GitHub
#                  releases, Bravearm64Universal.apk — fully automatic)
set -uo pipefail

ARCH="arm64-v8a"
FORCE="${FORCE:-false}"
REPO="${GITHUB_REPOSITORY:-batmann777/Morphe_Builds}"
FAILED=()
BUILT=()
SKIPPED=()
COPIED=()

WORK="$(pwd)/.build-work"
mkdir -p "$WORK" && cd "$WORK"

api() {
  if [ -n "${GH_TOKEN:-}" ]; then
    curl -sfL -H "Authorization: Bearer $GH_TOKEN" -H "Accept: application/vnd.github+json" "$1"
  else
    curl -sfL "$1"
  fi
}

verify_sha() { # verify_sha <file> <digest like sha256:abc...>
  if [ -n "$2" ]; then
    echo "${2#sha256:}  $1" | sha256sum -c -
  else
    echo "WARNING: no digest published for $1, skipping checksum verification"
  fi
}

echo "== Checking Morphe Desktop (latest stable) =="
api "https://api.github.com/repos/MorpheApp/morphe-desktop/releases/latest" > desktop.json || { echo "ERROR: cannot fetch Morphe Desktop release"; exit 1; }
DESKTOP_VER="$(python3 -c "import json;d=json.load(open('desktop.json'));print(d['tag_name'].lstrip('v'))")"
python3 - <<'PY' > desktop-asset.txt
import json
d = json.load(open('desktop.json'))
for a in d['assets']:
    if a['name'].endswith('-all.jar'):
        print(a['name'], a['browser_download_url'], a.get('digest',''))
        break
PY
read -r JAR_NAME JAR_URL JAR_DIGEST < desktop-asset.txt
curl -sfL -o "$JAR_NAME" "$JAR_URL" || { echo "ERROR: cannot download $JAR_NAME"; exit 1; }
verify_sha "$JAR_NAME" "$JAR_DIGEST" || { echo "ERROR: jar checksum mismatch"; exit 1; }
echo "Morphe Desktop: v$DESKTOP_VER"

fetch_bundle() { # fetch_bundle <repo> <json-out> -> prints "<ver> <file> <url> <digest>"
  local repo="$1" out="$2"
  api "https://api.github.com/repos/${repo}/releases/latest" > "$out" || return 1
  python3 - "$out" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
ver = d['tag_name'].lstrip('v')
for a in d['assets']:
    if a['name'].endswith('.mpp'):
        print(ver, a['name'], a['browser_download_url'], a.get('digest',''))
        break
PY
}

echo "== Checking Morphe Patches (latest stable) =="
read -r MORPHE_PATCHES_VER MPP_NAME MPP_URL MPP_DIGEST < <(fetch_bundle "MorpheApp/morphe-patches" morphe-patches.json) || { echo "ERROR: cannot fetch Morphe patches"; exit 1; }
curl -sfL -o "$MPP_NAME" "$MPP_URL" || { echo "ERROR: cannot download $MPP_NAME"; exit 1; }
verify_sha "$MPP_NAME" "$MPP_DIGEST" || { echo "ERROR: patches checksum mismatch"; exit 1; }
echo "Morphe Patches: v$MORPHE_PATCHES_VER"

echo "== Checking De-Vanced Patches (for Google Photos) =="
read -r DEVANCED_VER DV_NAME DV_URL DV_DIGEST < <(fetch_bundle "RookieEnough/De-Vanced" devanced.json) || { echo "ERROR: cannot fetch De-Vanced patches"; exit 1; }
curl -sfL -o "$DV_NAME" "$DV_URL" || { echo "ERROR: cannot download $DV_NAME"; exit 1; }
verify_sha "$DV_NAME" "$DV_DIGEST" || { echo "ERROR: De-Vanced checksum mismatch"; exit 1; }
echo "De-Vanced Patches: v$DEVANCED_VER"

echo "== Checking PixelBoard Patches (for Gboard) =="
read -r PB_VER PB_NAME PB_URL PB_DIGEST < <(fetch_bundle "Akshayykadam/PixelBoard" pixelboard.json) || { echo "ERROR: cannot fetch PixelBoard patches"; exit 1; }
curl -sfL -o "$PB_NAME" "$PB_URL" || { echo "ERROR: cannot download $PB_NAME"; exit 1; }
verify_sha "$PB_NAME" "$PB_DIGEST" || { echo "ERROR: PixelBoard checksum mismatch"; exit 1; }
echo "PixelBoard Patches: v$PB_VER"

echo "== Checking hxreborn Patches (for Lagguy Wallpapers) =="
read -r HX_VER HX_NAME HX_URL HX_DIGEST < <(fetch_bundle "hxreborn/morphe-patches" hxreborn.json) || { echo "ERROR: cannot fetch hxreborn patches"; exit 1; }
# Prefix the local file name: every bundle ships as patches-<ver>.mpp, so an
# unprefixed download could collide with another bundle's file in $WORK.
curl -sfL -o "hxreborn-$HX_NAME" "$HX_URL" || { echo "ERROR: cannot download $HX_NAME"; exit 1; }
HX_NAME="hxreborn-$HX_NAME"
verify_sha "$HX_NAME" "$HX_DIGEST" || { echo "ERROR: hxreborn checksum mismatch"; exit 1; }
echo "hxreborn Patches: v$HX_VER"

echo "== Checking Heval Patches (for Brave) =="
read -r HEVAL_VER HEVAL_NAME HEVAL_URL HEVAL_DIGEST < <(fetch_bundle "heval99/Heval-Morphe-Patches" heval.json) || { echo "ERROR: cannot fetch Heval patches"; exit 1; }
curl -sfL -o "heval-$HEVAL_NAME" "$HEVAL_URL" || { echo "ERROR: cannot download $HEVAL_NAME"; exit 1; }
HEVAL_NAME="heval-$HEVAL_NAME"
verify_sha "$HEVAL_NAME" "$HEVAL_DIGEST" || { echo "ERROR: Heval checksum mismatch"; exit 1; }
echo "Heval Patches: v$HEVAL_VER"

TAG="build-${DESKTOP_VER}-${MORPHE_PATCHES_VER}-${DEVANCED_VER}-${PB_VER}-${HX_VER}-${HEVAL_VER}"
TITLE="Morphe Builds — Desktop v${DESKTOP_VER} · Patches v${MORPHE_PATCHES_VER} · De-Vanced v${DEVANCED_VER} · PixelBoard v${PB_VER} · hxreborn v${HX_VER} · Heval v${HEVAL_VER}"
echo "Combined release tag: $TAG"

echo "== Fetching stock archive index (archive.org jhc-apks) =="
curl -sfL "https://archive.org/metadata/jhc-apks" > jhc.json || { echo "ERROR: cannot fetch archive index"; exit 1; }

echo "== Fetching Morphe MicroG-RE (needed for sign-in on non-root) =="
api "https://api.github.com/repos/MorpheApp/MicroG-RE/releases/latest" > microg.json
python3 - <<'PY' > microg-asset.txt
import json, re
d = json.load(open('microg.json'))
for a in d['assets']:
    if re.fullmatch(r'microg-[0-9.]+\.apk', a['name']):
        print(a['name'], a['browser_download_url'])
        break
PY
read -r MICROG_NAME MICROG_URL < microg-asset.txt
echo "MicroG-RE: $MICROG_NAME"

echo "== Preparing signing keystore =="
base64 -d "$(pwd)/../keystore/morphe.keystore.b64" > morphe.keystore 2>/dev/null || \
  base64 -d "${GITHUB_WORKSPACE:-..}/keystore/morphe.keystore.b64" > morphe.keystore || { echo "ERROR: cannot decode keystore"; exit 1; }

recommended_version() { # recommended_version <bundle-file> <package>
  java -jar "$JAR_NAME" list-versions --patches="$1" -f "$2" 2>/dev/null \
    | sed -n 's/^[[:space:]]*\([0-9][0-9.]*\).*/\1/p' | head -1
}

echo "== Checking existing combined release =="
EXISTING_ASSETS=""
RELEASE_EXISTS="no"
if api "https://api.github.com/repos/${REPO}/releases/tags/${TAG}" > existing-release.json 2>/dev/null; then
  RELEASE_EXISTS="yes"
  EXISTING_ASSETS="$(python3 -c "
import json
d = json.load(open('existing-release.json'))
print('\n'.join(a['name'] for a in d.get('assets', [])))
")"
  echo "Release $TAG exists with assets:"
  echo "$EXISTING_ASSETS"
else
  echo "Release $TAG does not exist yet."
fi

asset_present() { # asset_present <filename>
  [ "$RELEASE_EXISTS" = "yes" ] && printf '%s\n' "$EXISTING_ASSETS" | grep -qxF "$1"
}

echo "== Checking previous combined release (carry-over source) =="
# State derived from the previous release's tag (bundle versions per source)
# and its asset list (app versions, sizes, digests, download URLs). Apps
# whose bundle + version are unchanged get their APK copied from here.
PREV_TAG=""
echo '{}' > prev-state.json
if api "https://api.github.com/repos/${REPO}/releases?per_page=30" > releases-list.json 2>/dev/null; then
  PREV_TAG="$(python3 - "$TAG" <<'PY'
import json, sys
cur = sys.argv[1]
for r in json.load(open('releases-list.json')):
    t = r.get('tag_name', '')
    if t.startswith('build-') and t != cur and not r.get('draft'):
        print(t)
        break
PY
)"
fi
if [ -n "$PREV_TAG" ]; then
  if api "https://api.github.com/repos/${REPO}/releases/tags/${PREV_TAG}" > prev-release.json 2>/dev/null; then
    python3 - <<'PY'
import json, re
d = json.load(open('prev-release.json'))
parts = d['tag_name'][len('build-'):].split('-')
state = {'tag': d['tag_name'], 'bundles': {}, 'apps': {}, 'microg': {}}
if len(parts) >= 3:
    state['bundles']['morphe'] = parts[1]
    state['bundles']['devanced'] = parts[2]
    if len(parts) >= 4:
        state['bundles']['pixelboard'] = parts[3]
    if len(parts) >= 5:
        state['bundles']['hxreborn'] = parts[4]
    if len(parts) >= 6:
        state['bundles']['heval'] = parts[5]
for a in d.get('assets', []):
    m = re.fullmatch(r'(YouTube|YTMusic|Reddit|Photos|Gboard|Lagguy|Brave)-Morphe-(.+)-arm64-v8a\.apk', a['name'])
    if m:
        state['apps'][m.group(1)] = {'version': m.group(2), 'name': a['name'],
                                     'size': a['size'], 'digest': a.get('digest', ''),
                                     'url': a['browser_download_url']}
    m2 = re.fullmatch(r'microg-([0-9.]+)\.apk', a['name'])
    if m2:
        state['microg'] = {'version': m2.group(1), 'name': a['name'],
                            'size': a['size'], 'digest': a.get('digest', ''),
                            'url': a['browser_download_url']}
json.dump(state, open('prev-state.json', 'w'))
print('Previous state:', json.dumps(state)[:400])
PY
    echo "Previous combined release: $PREV_TAG (unchanged apps are carried over, not repatched)"
  else
    echo "Could not read previous release $PREV_TAG; everything will be patched fresh."
    PREV_TAG=""
  fi
else
  echo "No previous combined release found; everything will be patched fresh."
fi

prev_bundle() { # prev_bundle <morphe|devanced|pixelboard|hxreborn|heval> -> version or empty
  python3 -c "import json; s=json.load(open('prev-state.json')); print(s.get('bundles', {}).get('$1', ''))"
}

prev_app() { # prev_app <prefix> -> "<version> <name> <size> <digest|-> <url>" or empty
  python3 - "$1" <<'PY'
import json, sys
s = json.load(open('prev-state.json'))
a = s.get('apps', {}).get(sys.argv[1])
if a:
    print(a['version'], a['name'], a['size'], a.get('digest') or '-', a['url'])
PY
}

prev_microg() { # -> "<version> <name> <size> <digest|-> <url>" or empty
  python3 - <<'PY'
import json
s = json.load(open('prev-state.json'))
a = s.get('microg') or {}
if a:
    print(a['version'], a['name'], a['size'], a.get('digest') or '-', a['url'])
PY
}

# Gboard: PixelBoard lists several compatible versions ascending and only the
# newest (non-beta) is actually supported — resolve the highest numeric one.
recommended_version_gboard() {
  java -jar "$JAR_NAME" list-versions --patches="$PB_NAME" -f com.google.android.inputmethod.latin 2>/dev/null \
  | python3 -c "
import sys, re
best = None
for line in sys.stdin:
    m = re.match(r'\s*(\d+(?:\.\d+)+)(?:-([a-z]+))?', line)
    if not m or m.group(2) == 'beta':
        continue
    key = tuple(int(x) for x in m.group(1).split('.'))
    if best is None or key > best[0]:
        best = (key, m.group(1))
print(best[1] if best else '')
"
}

# build_one <slug> <display> <prefix> <package> <bundle-file> <stock-suffix> [stock-source] [bundle-key] [bundle-ver]
# stock-source: "jhc" (default, archive.org), "ghstock" (this repo's
# stock-<slug>-<ver> release, used for Gboard and Lagguy) or "brave"
# (official brave/brave-browser GitHub release asset, used for Brave).
# bundle-key/bundle-ver identify this app's patch bundle (morphe / devanced /
# pixelboard / hxreborn / heval + its current version) for the carry-over check.
# On success: sets global OUT_FILE. On skip: returns 2. On failure: returns 1.
build_one() {
  local slug="$1" display="$2" prefix="$3" pkg="$4" bundle="$5" suffix="$6" source="${7:-jhc}" bkey="${8:-}" bver="${9:-}"
  echo ""
  echo "######## $display ########"

  local ver
  if [ "$slug" = "gboard" ]; then
    ver="$(recommended_version_gboard)"
  else
    ver="$(recommended_version "$bundle" "$pkg")"
  fi
  if [ -z "$ver" ]; then echo "ERROR: no recommended version for $pkg"; return 1; fi
  echo "Recommended $display: $ver"
  eval "VER_${slug}=\"$ver\""

  OUT_FILE="${prefix}-Morphe-${ver}-${ARCH}.apk"
  if [ "$FORCE" != "true" ] && asset_present "$OUT_FILE"; then
    echo "UP-TO-DATE: $OUT_FILE already in release $TAG. Skipping."
    SKIPPED+=("$display $ver")
    eval "STATUS_${slug}=\"Unchanged\""
    return 2
  fi

  # Carry over the previous release's APK when neither this app's patch
  # bundle nor its recommended version changed — repatching would produce
  # the same APK, so just copy it across and verify its recorded digest.
  if [ "$FORCE" != "true" ] && [ -n "$bkey" ] && [ -n "$PREV_TAG" ]; then
    local pb_ver=""
    pb_ver="$(prev_bundle "$bkey")"
    if [ "$pb_ver" = "$bver" ]; then
      local p_version="" p_name="" p_size="" p_digest="" p_url=""
      read -r p_version p_name p_size p_digest p_url < <(prev_app "$prefix")
      if [ -n "$p_name" ] && [ "$p_version" = "$ver" ] && [ "$p_name" = "$OUT_FILE" ]; then
        echo "CARRY-OVER: $display unchanged (bundle v$bver, app $ver) — reusing the APK from $PREV_TAG instead of repatching."
        if curl -sfL -o "$OUT_FILE" "$p_url"; then
          local p_actual=""
          p_actual="$(stat -c%s "$OUT_FILE")"
          if [ "$p_actual" != "$p_size" ]; then
            echo "ERROR: carry-over size mismatch: $p_actual != $p_size — falling back to patching."
            rm -f "$OUT_FILE"
          elif [ "$p_digest" != "-" ] && ! verify_sha "$OUT_FILE" "$p_digest"; then
            echo "ERROR: carry-over checksum mismatch — falling back to patching."
            rm -f "$OUT_FILE"
          else
            echo "Carried over: $OUT_FILE ($(du -h "$OUT_FILE" | cut -f1))"
            COPIED+=("$display $ver")
            eval "STATUS_${slug}=\"Carried over\""
            return 0
          fi
        else
          echo "ERROR: carry-over download failed — falling back to patching."
          rm -f "$OUT_FILE"
        fi
      fi
    fi
  fi

  # Keep the real extension (.apk/.apkm/.xapk): the patcher detects bundles by extension.
  local stock="stock-${slug}-${ver}.${suffix##*.}"
  local expected=""
  if [ "$source" = "ghstock" ]; then
    local stock_tag="stock-${slug}-${ver}"
    if ! api "https://api.github.com/repos/${REPO}/releases/tags/${stock_tag}" > "stock-release-${slug}.json" 2>/dev/null; then
      echo "ERROR: no self-hosted stock release '$stock_tag' in $REPO yet."
      echo "       $display stock cannot be fetched from public mirrors by CI (Cloudflare)."
      echo "       Add a release tagged $stock_tag with the stock .apk/.apkm/.xapk asset, then the next run builds it."
      return 1
    fi
    # Stock asset is either one .apk/.apkm/.xapk file, or split parts named
    # <file>.00.part, <file>.01.part, ... (browser uploads cap out well below
    # GitHub's 2 GB release limit, so a large stock bundle is uploaded in
    # parts and reassembled here in name order).
    local asset_list
    asset_list="$(python3 -c "
import json
d = json.load(open('stock-release-${slug}.json'))
assets = d.get('assets', [])
parts = sorted((a for a in assets if a['name'].endswith('.part')), key=lambda a: a['name'])
if parts:
    for a in parts:
        print(a['url'], a['size'])
else:
    for a in assets:
        if a['name'].endswith(('.apkm', '.xapk', '.apk')):
            print(a['url'], a['size']); break
")"
    if [ -z "$asset_list" ]; then echo "ERROR: stock release $stock_tag has no .apk/.apkm/.xapk (or .part) asset"; return 1; fi
    : > "$stock"
    expected=0
    local part_url part_size
    while read -r part_url part_size; do
      [ -n "$part_url" ] || continue
      expected=$((expected + part_size))
      if [ -n "${GH_TOKEN:-}" ]; then
        curl -sfL -H "Authorization: Bearer $GH_TOKEN" -H "Accept: application/octet-stream" "$part_url" >> "$stock" || { echo "ERROR: stock download failed"; return 1; }
      else
        curl -sfL -H "Accept: application/octet-stream" "$part_url" >> "$stock" || { echo "ERROR: stock download failed"; return 1; }
      fi
    done <<< "$asset_list"
  elif [ "$source" = "brave" ]; then
    # Brave publishes official APKs on GitHub per version — fetch the exact
    # recommended version's arm64 universal APK and verify its digest.
    if ! api "https://api.github.com/repos/brave/brave-browser/releases/tags/v${ver}" > "stock-release-${slug}.json" 2>/dev/null; then
      echo "ERROR: no brave/brave-browser release v${ver} yet (next run retries in ~2 hours)"
      return 1
    fi
    local brave_url="" brave_digest=""
    read -r brave_url expected brave_digest < <(python3 -c "
import json
d = json.load(open('stock-release-${slug}.json'))
for a in d.get('assets', []):
    if a['name'] == 'Bravearm64Universal.apk':
        print(a['browser_download_url'], a['size'], a.get('digest', '')); break
else:
    print('', '', '')
")
    if [ -z "$brave_url" ]; then echo "ERROR: Brave v${ver} release has no Bravearm64Universal.apk asset"; return 1; fi
    curl -sfL -o "$stock" "$brave_url" || { echo "ERROR: stock download failed"; return 1; }
    verify_sha "$stock" "$brave_digest" || { echo "ERROR: Brave stock checksum mismatch"; return 1; }
  else
    local stock_path="apks/${pkg}/${pkg}-${ver}-${suffix}"
    expected="$(python3 -c "
import json
d = json.load(open('jhc.json'))
for f in d.get('files', []):
    if f['name'] == '$stock_path':
        print(f['size']); break
else:
    print('')
")"
    if [ -z "$expected" ]; then
      echo "ERROR: stock file not in archive yet: $stock_path (next run retries in ~2 hours)"
      return 1
    fi
    curl -sfL -o "$stock" "https://archive.org/download/jhc-apks/${stock_path}" || { echo "ERROR: stock download failed"; return 1; }
  fi
  local actual
  actual="$(stat -c%s "$stock")"
  if [ "$actual" != "$expected" ]; then echo "ERROR: stock size mismatch: $actual != $expected"; return 1; fi
  python3 -c "import sys; sys.exit(0 if open('$stock','rb').read(2)==b'PK' else 1)" || { echo "ERROR: stock file is not an APK/bundle"; return 1; }
  echo "Stock OK ($actual bytes)"

  java -Xmx6g -jar "$JAR_NAME" patch \
    -p "$bundle" \
    --striplibs "$ARCH" \
    --keystore="$(pwd)/morphe.keystore" \
    --keystore-password="morphe-builds" \
    --keystore-entry-password="morphe-builds" \
    --keystore-entry-alias="Morphe" \
    -o "$OUT_FILE" \
    "$stock" || { echo "ERROR: patching $display failed"; return 1; }

  python3 - "$OUT_FILE" <<'PY' || { echo "ERROR: patched APK ABI check failed"; return 1; }
import zipfile, sys
z = zipfile.ZipFile(sys.argv[1])
abis = sorted({n.split('/')[1] for n in z.namelist() if n.startswith('lib/')})
print('Patched APK lib ABIs:', abis)
sys.exit(0 if all(a == 'arm64-v8a' for a in abis) else 1)
PY

  echo "Patched: $OUT_FILE ($(du -h "$OUT_FILE" | cut -f1))"
  BUILT+=("$display $ver")
  eval "STATUS_${slug}=\"Rebuilt\""
  return 0
}

UPLOADS=()
STALE_PREFIXES=()

run_app() { # run_app <slug> <display> <prefix> <package> <bundle> <suffix>
  local slug="$1" display="$2" prefix="$3"
  build_one "$@"
  local rc=$?
  if [ $rc -eq 0 ]; then
    UPLOADS+=("$OUT_FILE")
    STALE_PREFIXES+=("$prefix")
  elif [ $rc -eq 1 ]; then
    FAILED+=("$display")
  fi
}

run_app "yt"     "YouTube"       "YouTube" "com.google.android.youtube"             "$MPP_NAME" "all.apk"       "jhc"     "morphe"    "$MORPHE_PATCHES_VER"
run_app "ytmusic" "YT Music"      "YTMusic" "com.google.android.apps.youtube.music" "$MPP_NAME" "arm64-v8a.apk" "jhc"     "morphe"    "$MORPHE_PATCHES_VER"
run_app "reddit" "Reddit"        "Reddit"  "com.reddit.frontpage"                  "$MPP_NAME" "all.apkm"      "jhc"     "morphe"    "$MORPHE_PATCHES_VER"
run_app "photos" "Google Photos" "Photos"  "com.google.android.apps.photos"        "$DV_NAME"  "all.apk"       "jhc"     "devanced"  "$DEVANCED_VER"
run_app "gboard" "Gboard"        "Gboard"  "com.google.android.inputmethod.latin"  "$PB_NAME"  "apkm"          "ghstock" "pixelboard" "$PB_VER"
run_app "lagguy" "Lagguy Wallpapers" "Lagguy" "com.lagguy.wallpapers"               "$HX_NAME"  "xapk"          "ghstock" "hxreborn"   "$HX_VER"
run_app "brave"  "Brave"             "Brave"  "com.brave.browser"                   "$HEVAL_NAME" "apk"         "brave"   "heval"      "$HEVAL_VER"

# MicroG goes into the combined release once. Same carry-over rule: if the
# previous release already holds this exact MicroG version, copy it across
# (digest-verified) instead of downloading it again.
MICROG_STALE="no"
if [ "$FORCE" != "true" ] && asset_present "$MICROG_NAME"; then
  echo "MicroG $MICROG_NAME already in release. Skipping."
else
  MICROG_DONE="no"
  if [ "$FORCE" != "true" ] && [ -n "$PREV_TAG" ]; then
    mg_version=""; mg_name=""; mg_size=""; mg_digest=""; mg_url=""
    read -r mg_version mg_name mg_size mg_digest mg_url < <(prev_microg)
    if [ "$mg_name" = "$MICROG_NAME" ] && curl -sfL -o "$MICROG_NAME" "$mg_url"; then
      mg_actual="$(stat -c%s "$MICROG_NAME")"
      if [ "$mg_actual" = "$mg_size" ] && { [ "$mg_digest" = "-" ] || verify_sha "$MICROG_NAME" "$mg_digest"; }; then
        echo "CARRY-OVER: MicroG $MICROG_NAME reused from $PREV_TAG."
        UPLOADS+=("$MICROG_NAME")
        MICROG_STALE="yes"
        MICROG_DONE="yes"
      else
        echo "MicroG carry-over verification failed — downloading fresh."
        rm -f "$MICROG_NAME"
      fi
    fi
  fi
  if [ "$MICROG_DONE" != "yes" ]; then
    curl -sfL -o "$MICROG_NAME" "$MICROG_URL" || { echo "ERROR: cannot download MicroG"; FAILED+=("MicroG"); }
    if [ -f "$MICROG_NAME" ]; then
      UPLOADS+=("$MICROG_NAME")
      MICROG_STALE="yes"
    fi
  fi
fi

if [ "${#UPLOADS[@]}" -eq 0 ] && [ "${#FAILED[@]}" -eq 0 ]; then
  echo ""
  echo "UP-TO-DATE: combined release $TAG already has every current app. Nothing to do."
  exit 0
fi

if [ "${#UPLOADS[@]}" -eq 0 ]; then
  echo ""
  echo "ERROR: every build failed; not touching the release."
  exit 1
fi

echo ""
echo "== Publishing combined release $TAG =="
if [ "$RELEASE_EXISTS" != "yes" ]; then
  gh release create "$TAG" --title "$TITLE" --notes "Building…" || { echo "ERROR: cannot create release"; exit 1; }
  RELEASE_EXISTS="yes"
fi

# Remove stale assets for rebuilt apps (older versions of the same app).
if [ "$RELEASE_EXISTS" = "yes" ] && [ -n "$EXISTING_ASSETS" ]; then
  while IFS= read -r old; do
    [ -z "$old" ] && continue
    for p in "${STALE_PREFIXES[@]}"; do
      case "$old" in
        "${p}-Morphe-"*)
          keep="no"
          for u in "${UPLOADS[@]}"; do [ "$u" = "$old" ] && keep="yes"; done
          if [ "$keep" = "no" ]; then
            echo "Deleting stale asset: $old"
            gh release delete-asset "$TAG" "$old" --yes 2>/dev/null || gh release delete-asset "$TAG" "$old" || true
          fi
          ;;
      esac
    done
    if [ "$MICROG_STALE" = "yes" ]; then
      case "$old" in
        microg-*.apk)
          if [ "$old" != "$MICROG_NAME" ]; then
            echo "Deleting stale MicroG asset: $old"
            gh release delete-asset "$TAG" "$old" --yes 2>/dev/null || gh release delete-asset "$TAG" "$old" || true
          fi
          ;;
      esac
    fi
  done <<< "$EXISTING_ASSETS"
fi

gh release upload "$TAG" "${UPLOADS[@]}" --clobber || { echo "ERROR: asset upload failed"; exit 1; }

echo "== Writing combined release notes =="
api "https://api.github.com/repos/${REPO}/releases/tags/${TAG}" > final-release.json || { echo "ERROR: cannot read back release"; exit 1; }
python3 - > notes.md <<PY
import json
d = json.load(open('final-release.json'))
assets = {a['name']: a for a in d.get('assets', [])}
apps = [
    ("YouTube", "Morphe Patches v$MORPHE_PATCHES_VER", "${VER_yt:-}", "${STATUS_yt:-Unchanged}"),
    ("YT Music", "Morphe Patches v$MORPHE_PATCHES_VER", "${VER_ytmusic:-}", "${STATUS_ytmusic:-Unchanged}"),
    ("Reddit", "Morphe Patches v$MORPHE_PATCHES_VER", "${VER_reddit:-}", "${STATUS_reddit:-Unchanged}"),
    ("Google Photos", "De-Vanced Patches v$DEVANCED_VER", "${VER_photos:-}", "${STATUS_photos:-Unchanged}"),
    ("Gboard", "PixelBoard Patches v$PB_VER", "${VER_gboard:-}", "${STATUS_gboard:-Unchanged}"),
    ("Lagguy Wallpapers", "hxreborn Patches v$HX_VER", "${VER_lagguy:-}", "${STATUS_lagguy:-Unchanged}"),
    ("Brave", "Heval Patches v$HEVAL_VER", "${VER_brave:-}", "${STATUS_brave:-Unchanged}"),
]
prefix = {"YouTube": "YouTube", "YT Music": "YTMusic", "Reddit": "Reddit", "Google Photos": "Photos", "Gboard": "Gboard", "Lagguy Wallpapers": "Lagguy", "Brave": "Brave"}
print("## Morphe Builds — all apps, one release")
print()
print("Patched APKs for **arm64-v8a, non-root**, built automatically by the Morphe builder (checks every two hours).")
print()
print("Only apps whose patch bundle or version changed are repatched. Apps marked **Carried over** are the identical, digest-verified APK from the previous release, reused as-is.")
print()
print(f"| Component | Version |")
print(f"|---|---|")
print(f"| Morphe Desktop (CLI) | v$DESKTOP_VER |")
print(f"| Morphe Patches | v$MORPHE_PATCHES_VER |")
print(f"| De-Vanced Patches (Photos) | v$DEVANCED_VER |")
print(f"| PixelBoard Patches (Gboard) | v$PB_VER |")
print(f"| hxreborn Patches (Lagguy) | v$HX_VER |")
print(f"| Heval Patches (Brave) | v$HEVAL_VER |")
print()
print("| App | Version | Build | File | Size | SHA-256 |")
print("|---|---|---|---|---|---|")
for display, src, ver, status in apps:
    name = f"{prefix[display]}-Morphe-{ver}-arm64-v8a.apk"
    a = assets.get(name)
    if a:
        size = f"{a['size']/1e6:.1f} MB"
        digest = (a.get('digest') or '').removeprefix('sha256:')
        print(f"| {display} | {ver} | {status} | \`{name}\` | {size} | \`{digest}\` |")
    else:
        print(f"| {display} | {ver} | build pending/failed — retried on the next run | | | |")
mg = assets.get("$MICROG_NAME")
if mg:
    print(f"| MicroG-RE | sign-in for non-root | — | \`$MICROG_NAME\` | {mg['size']/1e6:.1f} MB | \`{(mg.get('digest') or '').removeprefix('sha256:')}\` |")
print()
print("### Install")
print("- **YouTube / YT Music / Google Photos / Lagguy Wallpapers:** install MicroG-RE first, then the app's APK, then sign in via MicroG. (Lagguy's premium unlock needs a signed-in account.)")
print("- **Reddit:** install the APK and sign in as usual.")
print("- **Brave:** install the APK (Brave Origin unlocked). It keeps the official package name, so uninstall the Play Store Brave first if present — back up/sync your data before switching, as the signature differs.")
print("- **Gboard (PixelBoard):** install the APK, then enable PixelBoard under Settings > System > Languages & input > On-screen keyboard. It installs alongside the official Gboard as a separate keyboard (package com.akshaykadam.pixelboard); no MicroG needed.")
print()
print("All builds are signed with the same keystore (see \`keystore/\` in this repo), so new releases install over previous ones.")
PY
gh release edit "$TAG" --title "$TITLE" --notes-file notes.md || { echo "ERROR: cannot update release notes"; exit 1; }

echo ""
echo "================ SUMMARY ================"
echo "Release: $TAG"
echo "Built & uploaded: ${BUILT[*]:-none}"
echo "Carried over: ${COPIED[*]:-none}"
echo "Up-to-date: ${SKIPPED[*]:-none}"
echo "Failed: ${FAILED[*]:-none}"
if [ "${#FAILED[@]}" -gt 0 ]; then exit 1; fi
echo "All apps OK."
