#!/bin/bash
# Pictures and textured 3D models from Tripo (its v3 API):
#   tools/tripo.sh draw "<what to draw>" <out.png>        a picture (5 credits)
#   tools/tripo.sh <picture.jpg|png> <out.glb>            a model of it (50 credits)
# The key is read from TRIPO_API_KEY (the environment, else launchctl), else
# from ~/.tripo_key (Bob saves it there himself), and only
# ever handed to curl on its stdin, so it is never printed or on a command line.
# Each run uses Tripo credits; what it used is in the .task.json beside the file.
set -euo pipefail
API=https://openapi.tripo3d.ai/v3
KEYFILE="$HOME/.tripo_key"
KEY="${TRIPO_API_KEY:-}"
[ -n "$KEY" ] || KEY="$(launchctl getenv TRIPO_API_KEY 2>/dev/null || true)"
[ -n "$KEY" ] || { [ -f "$KEYFILE" ] && KEY="$(tr -d '[:space:]' < "$KEYFILE")"; } || true
[ -n "$KEY" ] || { echo "No Tripo key: set TRIPO_API_KEY or save it in $KEYFILE" >&2; exit 1; }
auth() { printf 'Authorization: Bearer %s\n' "$KEY"; }
field() { python3 -I -c "import json,sys; print(json.load(sys.stdin)['data'][sys.argv[1]])" "$1" 2>/dev/null; }
send() { auth | curl -sS -m 60 -H @- -H 'Content-Type: application/json' -d "$2" "$API/$1"; }

if [ "${1:-}" = draw ]; then
	what="${2:?what to draw}"; out="${3:?out.png}"; want=generated_image_url
	body=$(python3 -I -c "import json,sys; print(json.dumps({'prompt':sys.argv[1],'model':'seedream_v5','size':'2560x1920','output_format':'png','watermark':False}))" "$what")
	task=$(send generation/text-to-image "$body")
else
	img="${1:?picture}"; out="${2:?out.glb}"; want=model
	echo "Uploading $(basename "$img")…"
	up=$(auth | curl -sS -m 120 -H @- -F "file=@$img" "$API/files")
	token=$(echo "$up" | field file_token) || { echo "$up" >&2; exit 1; }
	body=$(printf '{"input":"%s","model":"v3.5-20261108","texture":true,"pbr":true,"texture_quality":"detailed","face_limit":%s}' "$token" "${TRIPO_FACES:-30000}")
	task=$(send generation/image-to-model "$body")
fi
id=$(echo "$task" | field task_id) || { echo "$task" >&2; exit 1; }
echo "Task $id"
mkdir -p "$(dirname "$out")"
for _ in $(seq 1 180); do
	sleep 4
	st=$(auth | curl -sS -m 30 -H @- "$API/tasks/$id") || continue
	status=$(echo "$st" | field status || true)
	case "$status" in
		success)
			echo "$st" | python3 -I -c "import json,sys; d=json.load(sys.stdin)['data']; d.pop('output',None); d.pop('input',None); print(json.dumps(d,indent=1))" > "${out%.*}.task.json"
			url=$(echo "$st" | python3 -I -c "
import json,sys
o=json.load(sys.stdin)['data']['output']
print(o['generated_image_url'] if sys.argv[1]!='model' else (o.get('pbr_model_url') or o.get('model_url')))" "$want")
			curl -sS -m 120 -o "$out" "$url"
			echo "Saved $out ($(du -h "$out" | cut -f1)), $(echo "$st" | field credits_consumed) credits"
			exit 0 ;;
		queued|running|'') ;;
		*) echo "$st" >&2; exit 1 ;;
	esac
done
echo "Still not done: task $id" >&2; exit 1
