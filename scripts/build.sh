#!/usr/bin/env bash
# Morphe multi-app builder — one release per patch bundle (runs every two hours).
# Checks Morphe Desktop + patch bundle releases, resolves the recommended
# version of each app, patches whatever is new (arm64-v8a, non-root, default
# patches) and publishes each patch bundle's apps in its OWN GitHub Release:
#   morphe-<morphePatchesVer>     YouTube, YT Music, Reddit
#   devanced-<devancedVer>        Google Photos
#   hxreborn-<hxrebornVer>        Lagguy Wallpapers
# Each release also carries a copy of Morphe MicroG-RE (sign-in on non-root).
#
# Incremental, per bundle: a group's release is created only when that
# group's patch bundle version changes — an hxreborn update never touches
# the Morphe release. Within a group, only apps whose recommended version
# changed are repatched; unchanged apps are carried over from the group's
# previous release, copied across and verified against the SHA-256 digest
# GitHub recorded for them, never repatched.
#
# Apps:
#   YouTube       com.google.android.youtube             Morphe patches
#   YT Music      com.google.android.apps.youtube.music  Morphe patches
#   Reddit        com.reddit.frontpage                   Morphe patches
#   Google Photos com.google.android.apps.photos         De-Vanced patches
#                 (Photos is not covered by official Morphe patches)
#   Lagguy        com.lagguy.wallpapers                 hxreborn patches
#                 (stock .xapk is self-hosted in this repo under a
#                  stock-lagguy-<version> release: APK mirrors block CI
#                  downloads behind Cloudflare)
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

echo "== Checking hxreborn Patches (for Lagguy Wallpapers) =="
read -r HX_VER HX_NAME HX_URL HX_DIGEST < <(fetch_bundle "hxreborn/morphe-patches" hxreborn.json) || { echo "ERROR: cannot fetch hxreborn patches"; exit 1; }
# Prefix the local file name: every bundle ships as patches-<ver>.mpp, so an
# unprefixed download could collide with another bundle's file in $WORK.
curl -sfL -o "hxreborn-$HX_NAME" "$HX_URL" || { echo "ERROR: cannot download $HX_NAME"; exit 1; }
HX_NAME="hxreborn-$HX_NAME"
verify_sha "$HX_NAME" "$HX_DIGEST" || { echo "ERROR: hxreborn checksum mismatch"; exit 1; }
echo "hxreborn Patches: v$HX_VER"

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

# ---- Per-group release state -------------------------------------------
# Each patch bundle publishes its own release. setup_group fills in the
# G_* globals for one group: its tag/title, the assets already in that
# release, and the previous release to carry unchanged apps over from
# (the group's previous release; on the first run after the split from
# the old combined releases, the latest build-* combined release).
G_GROUP=""; G_TAG=""; G_TITLE=""; G_EXISTING_ASSETS=""; G_RELEASE_EXISTS="no"
G_PREV_TAG=""; G_PREV_STATE="prev-state.json"
UPLOADS=(); STALE_PREFIXES=(); NOTES_ROWS=(); G_FAILED=0
APP_ROWS=()

asset_present() { # asset_present <filename> (in the current group's release)
  [ "$G_RELEASE_EXISTS" = "yes" ] && printf '%s\n' "$G_EXISTING_ASSETS" | grep -qxF "$1"
}

setup_group() { # setup_group <group> <tag> <title>
  G_GROUP="$1"; G_TAG="$2"; G_TITLE="$3"
  G_EXISTING_ASSETS=""; G_RELEASE_EXISTS="no"; G_PREV_TAG=""
  G_PREV_STATE="prev-state-${G_GROUP}.json"
  UPLOADS=(); STALE_PREFIXES=(); NOTES_ROWS=(); G_FAILED=0
  echo ""
  echo "================ Group: $G_GROUP ($G_TAG) ================"
  if api "https://api.github.com/repos/${REPO}/releases/tags/${G_TAG}" > "existing-${G_GROUP}.json" 2>/dev/null; then
    G_RELEASE_EXISTS="yes"
    G_EXISTING_ASSETS="$(python3 -c "
import json
d = json.load(open('existing-${G_GROUP}.json'))
print('\n'.join(a['name'] for a in d.get('assets', [])))
")"
    echo "Release $G_TAG exists with assets:"
    echo "$G_EXISTING_ASSETS"
  else
    echo "Release $G_TAG does not exist yet."
  fi

  # Previous release for carry-over: highest-version tag with this group's
  # prefix (git ls-remote sees every tag, however old), else the latest
  # old-style combined build-* release (one-time migration source).
  echo '{}' > "$G_PREV_STATE"
  local all_tags
  all_tags="$(git ls-remote --tags "https://github.com/${REPO}.git" 2>/dev/null | awk '{print $2}' | sed 's|refs/tags/||; s|\^{}$||' | sort -u)"
  G_PREV_TAG="$(printf '%s\n' "$all_tags" | grep -E "^${G_GROUP}-[0-9]" | grep -vxF "$G_TAG" | sort -V | tail -1)"
  if [ -z "$G_PREV_TAG" ]; then
    G_PREV_TAG="$(printf '%s\n' "$all_tags" | grep -E '^build-[0-9]' | sort -V | tail -1)"
  fi
  if [ -n "$G_PREV_TAG" ]; then
    if api "https://api.github.com/repos/${REPO}/releases/tags/${G_PREV_TAG}" > "prev-${G_GROUP}.json" 2>/dev/null; then
      python3 - "$G_GROUP" "prev-${G_GROUP}.json" "$G_PREV_STATE" <<'PYEOF'
import json, re, sys
group, src, out = sys.argv[1], sys.argv[2], sys.argv[3]
d = json.load(open(src))
tag = d['tag_name']
state = {'tag': tag, 'bundles': {}, 'apps': {}, 'microg': {}}
if tag.startswith('build-'):
    # Old combined tag: build-<desktop>-<morphe>-<devanced>[-<x>]-<hxreborn>
    parts = tag[len('build-'):].split('-')
    if len(parts) >= 3:
        state['bundles']['morphe'] = parts[1]
        state['bundles']['devanced'] = parts[2]
        if len(parts) >= 5:
            state['bundles']['hxreborn'] = parts[4]
        elif len(parts) >= 4:
            state['bundles']['hxreborn'] = parts[3]
else:
    state['bundles'][group] = tag[len(group) + 1:]
for a in d.get('assets', []):
    m = re.fullmatch(r'(YouTube|YTMusic|Reddit|Photos|Lagguy)-Morphe-(.+)-arm64-v8a\.apk', a['name'])
    if m:
        state['apps'][m.group(1)] = {'version': m.group(2), 'name': a['name'],
                                     'size': a['size'], 'digest': a.get('digest', ''),
                                     'url': a['browser_download_url']}
    m2 = re.fullmatch(r'microg-([0-9.]+)\.apk', a['name'])
    if m2:
        state['microg'] = {'version': m2.group(1), 'name': a['name'],
                            'size': a['size'], 'digest': a.get('digest', ''),
                            'url': a['browser_download_url']}
json.dump(state, open(out, 'w'))
print('Previous state:', json.dumps(state)[:400])
PYEOF
      echo "Previous release for $G_GROUP: $G_PREV_TAG (unchanged apps are carried over, not repatched)"
    else
      echo "Could not read previous release $G_PREV_TAG; group apps will be patched fresh."
      G_PREV_TAG=""
    fi
  else
    echo "No previous release for $G_GROUP; group apps will be patched fresh."
  fi
}

prev_bundle() { # prev_bundle <morphe|devanced|hxreborn> -> version or empty
  python3 -c "import json; s=json.load(open('$G_PREV_STATE')); print(s.get('bundles', {}).get('$1', ''))"
}

prev_app() { # prev_app <prefix> -> "<version> <name> <size> <digest|-> <url>" or empty
  python3 - "$1" "$G_PREV_STATE" <<'PYEOF'
import json, sys
s = json.load(open(sys.argv[2]))
a = s.get('apps', {}).get(sys.argv[1])
if a:
    print(a['version'], a['name'], a['size'], a.get('digest') or '-', a['url'])
PYEOF
}

prev_microg() { # -> "<version> <name> <size> <digest|-> <url>" or empty
  python3 - "$G_PREV_STATE" <<'PYEOF'
import json, sys
s = json.load(open(sys.argv[1]))
a = s.get('microg') or {}
if a:
    print(a['version'], a['name'], a['size'], a.get('digest') or '-', a['url'])
PYEOF
}

# build_one <slug> <display> <prefix> <package> <bundle-file> <stock-suffix> [stock-source] [bundle-key] [bundle-ver]
# stock-source: "jhc" (default, archive.org), "ghstock" (this repo's
# stock-<slug>-<ver> release, used for Lagguy).
# bundle-key/bundle-ver identify this app's patch bundle (morphe / devanced /
# hxreborn + its current version) for the carry-over check.
# On success: sets global OUT_FILE. On skip: returns 2. On failure: returns 1.
build_one() {
  local slug="$1" display="$2" prefix="$3" pkg="$4" bundle="$5" suffix="$6" source="${7:-jhc}" bkey="${8:-}" bver="${9:-}"
  echo ""
  echo "######## $display ########"

  local ver
  ver="$(recommended_version "$bundle" "$pkg")"
  if [ -z "$ver" ]; then echo "ERROR: no recommended version for $pkg"; return 1; fi
  echo "Recommended $display: $ver"
  eval "VER_${slug}=\"$ver\""

  OUT_FILE="${prefix}-Morphe-${ver}-${ARCH}.apk"
  if [ "$FORCE" != "true" ] && asset_present "$OUT_FILE"; then
    echo "UP-TO-DATE: $OUT_FILE already in release $G_TAG. Skipping."
    SKIPPED+=("$display $ver")
    eval "STATUS_${slug}=\"Unchanged\""
    return 2
  fi

  # Carry over the previous release's APK when neither this app's patch
  # bundle nor its recommended version changed — repatching would produce
  # the same APK, so just copy it across and verify its recorded digest.
  if [ "$FORCE" != "true" ] && [ -n "$bkey" ] && [ -n "$G_PREV_TAG" ]; then
    local pb_ver=""
    pb_ver="$(prev_bundle "$bkey")"
    if [ "$pb_ver" = "$bver" ]; then
      local p_version="" p_name="" p_size="" p_digest="" p_url=""
      read -r p_version p_name p_size p_digest p_url < <(prev_app "$prefix")
      if [ -n "$p_name" ] && [ "$p_version" = "$ver" ] && [ "$p_name" = "$OUT_FILE" ]; then
        echo "CARRY-OVER: $display unchanged (bundle v$bver, app $ver) — reusing the APK from $G_PREV_TAG instead of repatching."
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

run_app() { # run_app <slug> <display> <prefix> <package> <bundle> <suffix> <source> <bundle-key> <bundle-ver>
  local slug="$1" display="$2" prefix="$3" bkey="$8" bver="$9"
  build_one "$@"
  local rc=$?
  if [ $rc -eq 0 ]; then
    UPLOADS+=("$OUT_FILE")
    STALE_PREFIXES+=("$prefix")
  elif [ $rc -eq 1 ]; then
    FAILED+=("$display")
    G_FAILED=$((G_FAILED + 1))
  fi
  local ver="" status="Unchanged" src=""
  eval "ver=\"\${VER_${slug}:-}\""
  eval "status=\"\${STATUS_${slug}:-Unchanged}\""
  case "$bkey" in
    morphe)   src="Morphe Patches v$bver" ;;
    devanced) src="De-Vanced Patches v$bver" ;;
    hxreborn) src="hxreborn Patches v$bver" ;;
  esac
  NOTES_ROWS+=("${display}|${src}|${ver}|${status}|${prefix}")
  APP_ROWS+=("${display}|${ver}|${status}|${prefix}|${G_TAG}")
}

# MicroG goes into every group release. Same carry-over rule: if the
# previous release already holds this exact MicroG version, copy it across
# (digest-verified) instead of downloading it again.
MICROG_STALE="no"
add_microg() {
  MICROG_STALE="no"
  if [ "$FORCE" != "true" ] && asset_present "$MICROG_NAME"; then
    echo "MicroG $MICROG_NAME already in $G_TAG. Skipping."
    return 0
  fi
  local done="no"
  if [ "$FORCE" != "true" ] && [ -n "$G_PREV_TAG" ]; then
    local mg_version="" mg_name="" mg_size="" mg_digest="" mg_url=""
    read -r mg_version mg_name mg_size mg_digest mg_url < <(prev_microg)
    if [ "$mg_name" = "$MICROG_NAME" ] && curl -sfL -o "$MICROG_NAME" "$mg_url"; then
      local mg_actual=""
      mg_actual="$(stat -c%s "$MICROG_NAME")"
      if [ "$mg_actual" = "$mg_size" ] && { [ "$mg_digest" = "-" ] || verify_sha "$MICROG_NAME" "$mg_digest"; }; then
        echo "CARRY-OVER: MicroG $MICROG_NAME reused from $G_PREV_TAG."
        UPLOADS+=("$MICROG_NAME")
        MICROG_STALE="yes"
        done="yes"
      else
        echo "MicroG carry-over verification failed — downloading fresh."
        rm -f "$MICROG_NAME"
      fi
    fi
  fi
  if [ "$done" != "yes" ]; then
    if curl -sfL -o "$MICROG_NAME" "$MICROG_URL"; then
      UPLOADS+=("$MICROG_NAME")
      MICROG_STALE="yes"
    else
      echo "ERROR: cannot download MicroG"
      FAILED+=("MicroG ($G_GROUP)")
      G_FAILED=$((G_FAILED + 1))
    fi
  fi
}

publish_group() { # publish_group <bundle-label> <install-notes>
  local bundle_label="$1" install_notes="$2"
  if [ "${#UPLOADS[@]}" -eq 0 ]; then
    if [ "$G_FAILED" -eq 0 ]; then
      echo "UP-TO-DATE: $G_TAG already has every current app. Nothing to do."
    else
      echo "ERROR: every $G_GROUP build failed; not touching $G_TAG."
    fi
    return 0
  fi

  echo ""
  echo "== Publishing $G_TAG =="
  if [ "$G_RELEASE_EXISTS" != "yes" ]; then
    gh release create "$G_TAG" --title "$G_TITLE" --notes "Building…" || { echo "ERROR: cannot create release $G_TAG"; FAILED+=("publish $G_TAG"); return 1; }
    G_RELEASE_EXISTS="yes"
  fi

  # Remove stale assets for rebuilt apps (older versions of the same app).
  if [ -n "$G_EXISTING_ASSETS" ]; then
    local old p u keep
    while IFS= read -r old; do
      [ -z "$old" ] && continue
      for p in "${STALE_PREFIXES[@]}"; do
        case "$old" in
          "${p}-Morphe-"*)
            keep="no"
            for u in "${UPLOADS[@]}"; do [ "$u" = "$old" ] && keep="yes"; done
            if [ "$keep" = "no" ]; then
              echo "Deleting stale asset: $old"
              gh release delete-asset "$G_TAG" "$old" --yes 2>/dev/null || gh release delete-asset "$G_TAG" "$old" || true
            fi
            ;;
        esac
      done
      if [ "$MICROG_STALE" = "yes" ]; then
        case "$old" in
          microg-*.apk)
            if [ "$old" != "$MICROG_NAME" ]; then
              echo "Deleting stale MicroG asset: $old"
              gh release delete-asset "$G_TAG" "$old" --yes 2>/dev/null || gh release delete-asset "$G_TAG" "$old" || true
            fi
            ;;
        esac
      fi
    done <<< "$G_EXISTING_ASSETS"
  fi

  gh release upload "$G_TAG" "${UPLOADS[@]}" --clobber || { echo "ERROR: asset upload to $G_TAG failed"; FAILED+=("upload $G_TAG"); return 1; }

  echo "== Writing $G_TAG release notes =="
  api "https://api.github.com/repos/${REPO}/releases/tags/${G_TAG}" > "final-${G_GROUP}.json" || { echo "ERROR: cannot read back $G_TAG"; FAILED+=("notes $G_TAG"); return 1; }
  printf '%s\n' "${NOTES_ROWS[@]}" > "notes-rows-${G_GROUP}.txt"
  python3 - "final-${G_GROUP}.json" "notes-rows-${G_GROUP}.txt" "$bundle_label" "$install_notes" > "notes-${G_GROUP}.md" <<PYEOF
import json, sys
d = json.load(open(sys.argv[1]))
assets = {a['name']: a for a in d.get('assets', [])}
rows = [l.rstrip('\n').split('|') for l in open(sys.argv[2]) if l.strip()]
bundle_label, install_notes = sys.argv[3], sys.argv[4]
print(f"## {bundle_label}")
print()
print("Patched APKs for **arm64-v8a, non-root**, built automatically by the Morphe builder (checks every two hours). This release holds only this patch bundle's apps; it is updated only when this bundle updates.")
print()
print("Only apps whose version changed are repatched. Apps marked **Carried over** are the identical, digest-verified APK from the previous release, reused as-is.")
print()
print("| Component | Version |")
print("|---|---|")
print(f"| Morphe Desktop (CLI) | v$DESKTOP_VER |")
print(f"| {bundle_label} | |")
print()
print("| App | Version | Build | File | Size | SHA-256 |")
print("|---|---|---|---|---|---|")
for display, src, ver, status, prefix in rows:
    name = f"{prefix}-Morphe-{ver}-arm64-v8a.apk"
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
print(install_notes)
print()
print("All builds are signed with the same keystore (see \`keystore/\` in this repo), so new releases install over previous ones.")
PYEOF
  gh release edit "$G_TAG" --title "$G_TITLE" --notes-file "notes-${G_GROUP}.md" || { echo "ERROR: cannot update $G_TAG notes"; FAILED+=("notes $G_TAG"); return 1; }
}

# Keep the README apps table current: version, last-updated time (IST,
# "hh:mm am/pm on dd/mm") and a direct download link per app. An app's
# time changes only when it was actually rebuilt this run; carried-over
# or unchanged apps keep the time already in the README. Commits back to
# main only when the table actually changed (README pushes don't trigger
# this workflow — its push paths are scripts/**, keystore/**, workflow).
update_readme() {
  [ "${#APP_ROWS[@]}" -eq 0 ] && return 0
  printf '%s\n' "${APP_ROWS[@]}" > app-rows.txt
  python3 - app-rows.txt "${GITHUB_WORKSPACE:-..}/README.md" "$REPO" "$MICROG_NAME" "morphe-${MORPHE_PATCHES_VER}" <<'PYEOF' || { echo "WARNING: README table update failed"; return 0; }
import datetime, pathlib, re, sys
rows_file, readme_path, repo, microg_name, microg_tag = sys.argv[1:6]
readme = pathlib.Path(readme_path)
text = readme.read_text()
source = {
    'YouTube': 'Morphe Patches (144 patches)',
    'YT Music': 'Morphe Patches (73 patches)',
    'Reddit': 'Morphe Patches (101 patches)',
    'Google Photos': "De-Vanced Patches (3 patches — Photos isn't covered by official Morphe patches)",
    'Lagguy Wallpapers': 'hxreborn Patches (2 patches)',
    'MicroG-RE': 'Morphe MicroG-RE (not patched — companion app)',
}
description = {
    'YouTube': 'Ad-free with SponsorBlock, background playback, downloads, picture-in-picture, Return YouTube Dislike, DeArrow, Shorts controls, swipe controls, playback speed/quality and theme/layout tweaks',
    'YT Music': 'Ad-free with background playback, downloads and smart downloads, crossfade, SponsorBlock, third-party lyrics, scrobbling and Android Auto support',
    'Reddit': 'Ad-free with downloads, guest and private browsing, NSFW fixes, tracker blocking, and feed/comment/layout customization',
    'Google Photos': 'Unlimited storage and Pixel-exclusive features (device spoof), with MicroG sign-in',
    'Lagguy Wallpapers': 'Premium unlocked — Pro collections, wide walls, original-size downloads and unlimited saves (needs a signed-in account), with MicroG sign-in',
    'MicroG-RE': 'Google sign-in for the patched apps on non-root phones — install this first, then the app, and sign in through it',
}
old_times = {}
old_versions = {}
for line in text.splitlines():
    m = re.match(r'^\| ([^|]+?) \| ([^|]+?) \|', line)
    t = re.search(r'(\d{1,2}:\d{2} [ap]m on \d{2}/\d{2})', line)
    if m and t:
        old_times[m.group(1).strip()] = t.group(1)
        old_versions[m.group(1).strip()] = m.group(2).strip()
now = datetime.datetime.now(datetime.timezone(datetime.timedelta(hours=5, minutes=30)))
now_str = now.strftime('%I:%M %p on %d/%m').lower().lstrip('0')
lines = ['<!-- apps-table-start -->',
         '| App | Version | Patches source | Description | Last updated (IST) | Download |',
         '|---|---|---|---|---|---|']
for line in pathlib.Path(rows_file).read_text().splitlines():
    if not line.strip():
        continue
    display, ver, status, prefix, tag = line.split('|')
    updated = now_str if status == 'Rebuilt' else old_times.get(display, now_str)
    url = f'https://github.com/{repo}/releases/download/{tag}/{prefix}-Morphe-{ver}-arm64-v8a.apk'
    lines.append(f'| {display} | {ver} | {source.get(display, "")} | {description.get(display, "")} | {updated} | [Download]({url}) |')
microg_ver = microg_name.removeprefix('microg-').removesuffix('.apk')
microg_updated = old_times.get('MicroG-RE', now_str) if old_versions.get('MicroG-RE') == microg_ver else now_str
microg_url = f'https://github.com/{repo}/releases/download/{microg_tag}/{microg_name}'
lines.append(f"| MicroG-RE | {microg_ver} | {source['MicroG-RE']} | {description['MicroG-RE']} | {microg_updated} | [Download]({microg_url}) |")
lines.append('<!-- apps-table-end -->')
block = '\n'.join(lines)
new_text, n = re.subn(r'<!-- apps-table-start -->.*?<!-- apps-table-end -->', block, text, flags=re.S)
if n == 0:
    print('README has no apps-table markers; leaving it alone')
    sys.exit(0)
if new_text != text:
    readme.write_text(new_text)
    print('README apps table updated')
else:
    print('README apps table already current')
PYEOF
  if [ "${GITHUB_ACTIONS:-}" = "true" ]; then
    (
      cd "${GITHUB_WORKSPACE:-..}" || exit 0
      if ! git diff --quiet -- README.md; then
        git config user.name "github-actions[bot]"
        git config user.email "41898282+github-actions[bot]@users.noreply.github.com"
        git add README.md
        git commit -m "Update README apps table (versions, times, download links)" >/dev/null \
          && git push origin HEAD:main \
          && echo "README table committed back to main." \
          || echo "WARNING: could not commit README table update (will retry next run)."
      fi
    )
  fi
}

setup_group "morphe" "morphe-${MORPHE_PATCHES_VER}" "Morphe Patches v${MORPHE_PATCHES_VER} — YouTube · YT Music · Reddit"
run_app "yt"     "YouTube"  "YouTube" "com.google.android.youtube"             "$MPP_NAME" "all.apk"       "jhc" "morphe" "$MORPHE_PATCHES_VER"
run_app "ytmusic" "YT Music" "YTMusic" "com.google.android.apps.youtube.music" "$MPP_NAME" "arm64-v8a.apk" "jhc" "morphe" "$MORPHE_PATCHES_VER"
run_app "reddit" "Reddit"   "Reddit"  "com.reddit.frontpage"                  "$MPP_NAME" "all.apkm"      "jhc" "morphe" "$MORPHE_PATCHES_VER"
add_microg
publish_group "Morphe Patches v${MORPHE_PATCHES_VER}" "- **YouTube / YT Music:** install MicroG-RE first, then the app's APK, then sign in via MicroG.
- **Reddit:** install the APK and sign in as usual."

setup_group "devanced" "devanced-${DEVANCED_VER}" "De-Vanced Patches v${DEVANCED_VER} — Google Photos"
run_app "photos" "Google Photos" "Photos" "com.google.android.apps.photos" "$DV_NAME" "all.apk" "jhc" "devanced" "$DEVANCED_VER"
add_microg
publish_group "De-Vanced Patches v${DEVANCED_VER}" "- **Google Photos:** install MicroG-RE first, then the Photos APK, then sign in via MicroG."

setup_group "hxreborn" "hxreborn-${HX_VER}" "hxreborn Patches v${HX_VER} — Lagguy Wallpapers"
run_app "lagguy" "Lagguy Wallpapers" "Lagguy" "com.lagguy.wallpapers" "$HX_NAME" "xapk" "ghstock" "hxreborn" "$HX_VER"
add_microg
publish_group "hxreborn Patches v${HX_VER}" "- **Lagguy Wallpapers:** install MicroG-RE first, then the Lagguy APK, then sign in via MicroG. (The premium unlock needs a signed-in account.)"

update_readme

echo ""
echo "================ SUMMARY ================"
echo "Releases: morphe-${MORPHE_PATCHES_VER} · devanced-${DEVANCED_VER} · hxreborn-${HX_VER}"
echo "Built & uploaded: ${BUILT[*]:-none}"
echo "Carried over: ${COPIED[*]:-none}"
echo "Up-to-date: ${SKIPPED[*]:-none}"
echo "Failed: ${FAILED[*]:-none}"
if [ "${#FAILED[@]}" -gt 0 ]; then exit 1; fi
echo "All apps OK."
