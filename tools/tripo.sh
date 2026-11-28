#!/bin/bash
# Turn a picture into a textured 3D model with Tripo (image to model).
#   tools/tripo.sh <picture.jpg|png> <out.glb>
# The key is read from TRIPO_API_KEY (the environment, else launchctl), else
# from ~/.tripo_key (Bob saves it there himself), and only
# ever handed to curl on its stdin, so it is never printed or on a command line.
# Each run uses Tripo credits.
set -euo pipefail
img="${1:?picture}"; out="${2:?out.glb}"
API=https://api.tripo3d.ai/v2/openapi
KEYFILE="$HOME/.tripo_key"
KEY="${TRIPO_API_KEY:-}"
[ -n "$KEY" ] || KEY="$(launchctl getenv TRIPO_API_KEY 2>/dev/null || true)"
[ -n "$KEY" ] || { [ -f "$KEYFILE" ] && KEY="$(tr -d '[:space:]' < "$KEYFILE")"; } || true
[ -n "$KEY" ] || { echo "No Tripo key: set TRIPO_API_KEY or save it in $KEYFILE" >&2; exit 1; }
auth() { printf 'Authorization: Bearer %s\n' "$KEY"; }
field() { python3 -c "import json,sys; d=json.load(sys.stdin); print(eval('d'+sys.argv[1]))" "$1"; }

ext="${img##*.}"; ext="$(echo "$ext" | tr A-Z a-z)"; [ "$ext" = jpeg ] && ext=jpg
echo "Uploading $(basename "$img")…"
up=$(auth | curl -sS -H @- -F "file=@$img" "$API/upload")
token=$(echo "$up" | field "['data']['image_token']") || { echo "$up" >&2; exit 1; }

body=$(printf '{"type":"image_to_model","file":{"type":"%s","file_token":"%s"},"texture":true,"pbr":true,"texture_quality":"detailed","face_limit":%s}' \
	"$ext" "$token" "${TRIPO_FACES:-30000}")
task=$(auth | curl -sS -H @- -H 'Content-Type: application/json' -d "$body" "$API/task")
id=$(echo "$task" | field "['data']['task_id']") || { echo "$task" >&2; exit 1; }
echo "Task $id"

while :; do
	sleep 5
	st=$(auth | curl -sS -H @- "$API/task/$id")
	status=$(echo "$st" | field "['data']['status']")
	prog=$(echo "$st" | field "['data'].get('progress','')")
	echo "  $status $prog"
	case "$status" in
		success) break ;;
		queued|running) ;;
		*) echo "$st" >&2; exit 1 ;;
	esac
done
url=$(echo "$st" | python3 -c "import json,sys; o=json.load(sys.stdin)['data']['output']; print(o.get('pbr_model') or o.get('model'))")
mkdir -p "$(dirname "$out")"
curl -sS -o "$out" "$url"
echo "$st" | python3 -c "import json,sys; d=json.load(sys.stdin)['data']; d.pop('output',None); print(json.dumps(d,indent=1))" > "${out%.glb}.task.json"
echo "Saved $out ($(du -h "$out" | cut -f1))"
