#!/usr/bin/env bash
# verify_page.sh: check that a deployed page shows the changed behaviour to a real visitor, at several widths.
#
#   verify_page.sh --url URL --expect "TEXT" --out DIR [--selector CSS] [--session NAME]
#                  [--widths 1280x800,390x844] [--smoke URL,URL,...] [--absent "OLD TEXT"]
#
#   --expect   text a visitor must SEE after the change (checked against rendered, visible text,
#              so text hidden by CSS at a breakpoint does not count).
#   --absent   text that must NOT be visible any more (the old copy). Optional.
#   --selector the changed element. Its visibility, text and any ::before/::after content are reported,
#              because CSS can hide the element or replace its text at one width only.
#   --smoke    neighbouring pages to load once at the first width (status, JS errors, screenshot).
#   --session  agent-browser session name (default: pdv-<pid>); use a unique one per verification.
#
# Writes DIR/<width>.png, DIR/<width>.json, DIR/smoke-N.png and DIR/verify.md (a table you can paste).
# Exit 0 when every width passes and smoke pages load without errors, 1 otherwise, 2 usage error.
# Needs the agent-browser CLI (npm i -g agent-browser && agent-browser install).
set -u
url="" expect="" absent="" selector="" out="" session="pdv-$$" widths="1280x800,390x844" smoke=""
while [ $# -gt 0 ]; do
  case "$1" in
    --url) url="$2"; shift 2 ;;
    --expect) expect="$2"; shift 2 ;;
    --absent) absent="$2"; shift 2 ;;
    --selector) selector="$2"; shift 2 ;;
    --out) out="$2"; shift 2 ;;
    --session) session="$2"; shift 2 ;;
    --widths) widths="$2"; shift 2 ;;
    --smoke) smoke="$2"; shift 2 ;;
    -h|--help) sed -n '2,19p' "$0"; exit 0 ;;
    *) echo "unknown argument: $1" >&2; exit 2 ;;
  esac
done
[ -n "$url" ] && [ -n "$expect" ] && [ -n "$out" ] || { echo "usage: $0 --url URL --expect TEXT --out DIR" >&2; exit 2; }
command -v agent-browser >/dev/null || { echo "agent-browser CLI not found" >&2; exit 2; }
mkdir -p "$out"
ab() { agent-browser --session "$session" "$@"; }

js_str() { python3 -c 'import json,sys; print(json.dumps(sys.argv[1]))' "$1"; }
EXP=$(js_str "$expect"); ABS=$(js_str "$absent"); SEL=$(js_str "$selector")
read -r -d '' PROBE <<JS || true
(() => {
  const expect = $EXP, absent = $ABS, sel = $SEL;
  const vis = el => { if (!el || !el.getClientRects().length) return false;
    for (let e = el; e; e = e.parentElement) { const s = getComputedStyle(e);
      if (s.visibility === 'hidden' || s.opacity === '0') return false; }
    const r = el.getBoundingClientRect(); return r.width > 0 && r.height > 0; };
  const pseudo = (el, p) => { const c = getComputedStyle(el, p).content;
    return (c && c !== 'none' && c !== 'normal' && c !== '""') ? c.replace(/^"|"$/g, '') : ''; };
  const find = text => { if (!text) return [];
    const w = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT); const hits = [];
    while (w.nextNode()) { if (w.currentNode.nodeValue.includes(text)) { const el = w.currentNode.parentElement;
      hits.push({ tag: el.tagName.toLowerCase() + (el.className ? '.' + String(el.className).split(' ').join('.') : ''), visible: vis(el) }); } }
    document.querySelectorAll('*').forEach(el => { for (const p of ['::before', '::after'])
      if (pseudo(el, p).includes(text)) hits.push({ tag: el.tagName.toLowerCase() + p, visible: vis(el) }); });
    return hits; };
  const e = find(expect), a = find(absent);
  let s = null;
  if (sel) { const el = document.querySelector(sel);
    s = el ? { exists: true, visible: vis(el), before: pseudo(el, '::before'), text: el.innerText.trim(), after: pseudo(el, '::after') } : { exists: false }; }
  return { viewport: innerWidth + 'x' + innerHeight, expectVisible: e.some(h => h.visible), expectMatches: e,
           absentVisible: a.some(h => h.visible), absentMatches: a, selector: s,
           pageText: document.body.innerText.slice(0, 600) };
})()
JS

fail=0; rows=""
IFS=',' read -r -a W <<< "$widths"
first=1
for wh in "${W[@]}"; do
  w=${wh%x*}; h=${wh#*x}
  ab set viewport "$w" "$h" >/dev/null
  if [ $first = 1 ]; then ab open "$url" >/dev/null; first=0; else ab reload >/dev/null; fi
  ab wait --load networkidle >/dev/null 2>&1 || true
  ab errors --clear >/dev/null 2>&1 || true
  ab reload >/dev/null; ab wait --load networkidle >/dev/null 2>&1 || true
  ab screenshot "$out/$w.png" >/dev/null || true
  for try in 1 2 3; do   # the browser daemon can drop a reply under load; retry the probe
    ab eval "$PROBE" > "$out/$w.json" 2>&1 && python3 -c 'import json,sys; json.load(open(sys.argv[1]))' "$out/$w.json" 2>/dev/null && break
    sleep 2
  done
  [ -s "$out/$w.png" ] || { sleep 2; ab screenshot "$out/$w.png" >/dev/null; }
  errs=$(ab errors 2>/dev/null | grep -v '^\s*$' | grep -v 'Done' || true)
  [ -n "$errs" ] && printf '%s\n' "$errs" > "$out/$w-errors.txt"
  verdict=$(python3 - "$out/$w.json" "$w" "${errs:+yes}" "$absent" <<'PY'
import json, sys
path, w, errs, absent = sys.argv[1], sys.argv[2], sys.argv[3], sys.argv[4]
try:
    d = json.load(open(path))
except Exception as e:
    print(f"FAIL|{w}px|probe failed: {open(path).read()[:200]!r}"); sys.exit()
notes = []
ok = d["expectVisible"]
notes.append("expected text visible" if ok else "expected text NOT visible (" + (", ".join(f"{m['tag']} hidden" for m in d["expectMatches"]) or "not in page") + ")")
if absent and d["absentVisible"]:
    ok = False; notes.append("old text still visible in " + ", ".join(m["tag"] for m in d["absentMatches"] if m["visible"]))
s = d.get("selector")
if s:
    if not s.get("exists"): notes.append("selector not found")
    else:
        shown = " ".join(x for x in [s["before"], s["text"], s["after"]] if x) if s["visible"] else ""
        notes.append(f"selector visible={str(s['visible']).lower()}, shows: {shown!r}")
        if s["before"] or s["after"]: notes.append("CSS ::before/::after adds text")
if errs: ok = False; notes.append("JS errors (see errors file)")
print(("PASS" if ok else "FAIL") + f"|{w}px|" + "; ".join(notes))
PY
)
  st=${verdict%%|*}; [ "$st" = PASS ] || fail=1
  rows+="| ${wh} | ${st} | ${verdict#*|*|} | $w.png |"$'\n'
  echo "$verdict"
done

smoke_rows=""
if [ -n "$smoke" ]; then
  w=${W[0]%x*}; h=${W[0]#*x}; ab set viewport "$w" "$h" >/dev/null
  IFS=',' read -r -a P <<< "$smoke"; i=0
  for p in "${P[@]}"; do
    i=$((i+1))
    code=$(curl -s -o /dev/null -w '%{http_code}' --max-time 20 "$p")
    ab errors --clear >/dev/null 2>&1 || true
    ab open "$p" >/dev/null; ab wait --load networkidle >/dev/null 2>&1 || true
    ab screenshot "$out/smoke-$i.png" >/dev/null
    title=$(ab get title 2>/dev/null | tail -1)
    errs=$(ab errors 2>/dev/null | grep -v '^\s*$' | grep -v 'Done' || true)
    [ -n "$errs" ] && printf '%s\n' "$errs" > "$out/smoke-$i-errors.txt"
    st=PASS; { [[ "$code" =~ ^2 ]] && [ -z "$errs" ]; } || { st=FAIL; fail=1; }
    smoke_rows+="| $p | $st | HTTP $code, title: $title${errs:+, JS errors} | smoke-$i.png |"$'\n'
    echo "$st|smoke|$p HTTP $code ${errs:+JS errors}"
  done
fi
ab close >/dev/null 2>&1 || true

{
  echo "# Verification of $url"
  echo
  echo "Expected visible text: \"$expect\"${absent:+; must be gone: \"$absent\"}${selector:+; element: \`$selector\`}"
  echo "Checked: $(date -u +%Y-%m-%dT%H:%M:%SZ)"
  echo
  echo "| Width | Result | Observed | Screenshot |"
  echo "|---|---|---|---|"
  printf '%s' "$rows"
  if [ -n "$smoke_rows" ]; then
    echo
    echo "| Smoke page | Result | Observed | Screenshot |"
    echo "|---|---|---|---|"
    printf '%s' "$smoke_rows"
  fi
} > "$out/verify.md"
echo "$([ $fail = 0 ] && echo VERIFIED || echo 'NOT VERIFIED'): see $out/verify.md"
exit $fail
