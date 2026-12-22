#!/usr/bin/env bash
# The Opportunity Radar (owner, 12 DEC 2026): one place on Drive, My Drive/Radar/ (outside Creator), shared by every
# project's repo. Self-contained: the same file is in every repo; only DEFAULT_PROJECT differs.
#   radar.md         Gemini's Google Doc, updated every morning, in sections marked by lines
#                    "=== COMMON ===" (every repo reads it) and "=== PROJECT: <name> ===" (one per project)
#   where_we_are.md  Claude's file, same sections: each project's state, rivals and Claude's notes
#   scorecard.csv    every channel's subscribers, views and videos, one row per channel per day
#
#   scripts/radar.sh pull [project]   copy the three to radar/ (gitignored or committed, the repo decides) and print
#                                     COMMON + this project's sections + the scorecard
#   scripts/radar.sh push             upload radar/where_we_are.md and radar/scorecard.csv after adding notes under
#                                     this project's own section (pull first: another repo may have written since)
# Never upload a file named radar.md (it would sit beside Gemini's Doc under the same name). Never write personal
# details there. Needs GDRIVE_RCLONE_TOKEN (and optionally GDRIVE_CLIENT_ID / GDRIVE_CLIENT_SECRET).
set -euo pipefail
DEFAULT_PROJECT="PROJECT:"
ROOT=$(cd "$(dirname "$0")/.." && pwd)
cmd=${1:?usage: radar.sh pull [project] | push}; PROJECT=${2:-$DEFAULT_PROJECT}
D="${RADAR_DIR:-$ROOT/projects/radar}"; [[ -d $ROOT/projects ]] || D="${RADAR_DIR:-$ROOT/radar}"; mkdir -p "$D"
[[ -n ${GDRIVE_RCLONE_TOKEN:-} ]] || { echo "GDRIVE_RCLONE_TOKEN is not set" >&2; exit 3; }
V=v1.71.1; C="$ROOT/.cache/rclone"; RC="$C/rclone-$V-linux-amd64/rclone"
if [[ ! -x $RC ]]; then
  mkdir -p "$C"; curl -sSL -m 300 -o "$C/r.zip" "https://downloads.rclone.org/$V/rclone-$V-linux-amd64.zip"
  (cd "$C" && unzip -q -o r.zip && rm r.zip)
fi
TOKEN=$(python3 - <<'PY'
import json, os, re
t = os.environ["GDRIVE_RCLONE_TOKEN"].strip()
try:
    json.loads(t); print(t)
except ValueError:  # the app's environment field can strip parts of the JSON
    rt = re.search(r'refresh_token"?\s*:\s*"?([^",}\s]+)', t)
    if not rt and t.startswith("ya29."):  # bare access token (~1 h, no refresh), as in tools/drive/drive.sh
        import datetime as dt
        exp = (dt.datetime.now(dt.timezone.utc) + dt.timedelta(minutes=55)).strftime("%Y-%m-%dT%H:%M:%SZ")
        print(json.dumps({"access_token": t, "token_type": "Bearer", "expiry": exp})); raise SystemExit(0)
    if not rt: raise SystemExit("GDRIVE_RCLONE_TOKEN has no refresh_token")
    print(json.dumps({"access_token": "", "token_type": "Bearer", "refresh_token": rt.group(1),
                      "expiry": "2000-01-01T00:00:00Z"}))
PY
)
export RCLONE_CONFIG=/dev/null RCLONE_CONFIG_GD_TYPE=drive RCLONE_CONFIG_GD_SCOPE=drive RCLONE_CONFIG_GD_TOKEN="$TOKEN"
export RCLONE_CONFIG_GD_ROOT_FOLDER_ID=root
# A token refreshes only with the Google key that made it. When the token carries its own key, that one wins (2026-12-22: the environment's
# GDRIVE_CLIENT_* belonged to another token, so every pull came back empty without a word).
IFS=$'\t' read -r TC TS < <(python3 -c 'import json,os
try: j=json.loads(os.environ["GDRIVE_RCLONE_TOKEN"])
except ValueError: j={}
print(j.get("client_id",""),j.get("client_secret",""),sep="\t")') || true
[[ -n ${TC:-} && -n ${TS:-} ]] && GDRIVE_CLIENT_ID=$TC GDRIVE_CLIENT_SECRET=$TS
[[ -n ${GDRIVE_CLIENT_ID:-} ]] && export RCLONE_DRIVE_CLIENT_ID=$GDRIVE_CLIENT_ID RCLONE_DRIVE_CLIENT_SECRET=${GDRIVE_CLIENT_SECRET:-}
section() {
  awk -v p="$PROJECT" '/^=== COMMON ===/{on=1; print; next} /^=== PROJECT: /{on=(index($0,p)>0); if(on) print; next} on' "$1"
}
case $cmd in
  pull)
    T=$(mktemp -d); "$RC" copy --drive-export-formats txt gd:Radar "$T" --retries 1 2>"$T/err" || { echo "RADAR DID NOT LOAD: Drive refused. Fix this first; do not work without it." >&2; grep -m1 -oiE "invalid_[a-z]+|unauthorized[a-z_]*|quota[^\"]*" "$T/err" >&2 || tail -c 200 "$T/err" >&2; exit 4; }
    f=$(ls "$T"/radar.md.txt "$T"/radar.txt 2>/dev/null | head -1) || true
    [[ -n ${f:-} ]] && sed 's/^\xEF\xBB\xBF//' "$f" > "$D/radar.md"
    for x in where_we_are.md scorecard.csv; do [[ -f $T/$x ]] && cp "$T/$x" "$D/$x"; done
    echo "##### RADAR (Gemini) · COMMON + $PROJECT"
    if [[ -f $D/radar.md ]]; then
      if grep -q '^=== COMMON ===' "$D/radar.md"; then section "$D/radar.md" | sed -n 1,150p
      else sed -n 1,120p "$D/radar.md"; echo "(radar not yet in sections: top shown)"; fi
    fi
    echo; echo "##### WHERE WE ARE (Claude) · COMMON + $PROJECT"; [[ -f $D/where_we_are.md ]] && section "$D/where_we_are.md"
    echo; echo "##### SCORECARD"; [[ -f $D/scorecard.csv ]] && { head -1 "$D/scorecard.csv"; tail -12 "$D/scorecard.csv"; } ;;
  push)
    "$RC" copyto "$D/where_we_are.md" gd:Radar/where_we_are.md
    [[ -f $D/scorecard.csv ]] && "$RC" copyto "$D/scorecard.csv" gd:Radar/scorecard.csv
    "$RC" lsf gd:Radar ;;
  *) echo "usage: radar.sh pull [project] | push" >&2; exit 2 ;;
esac
