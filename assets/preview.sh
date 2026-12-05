#!/bin/bash
# Fill a homedir page template with a JSON file, the same way the engine does.
# usage: preview.sh TEMPLATE.html DATA.json OUT.html
# The line that is exactly __HOMEDIR_DATA__ becomes the JSON on one line, with
# < > & written as < > & so the data cannot end the script tag.
set -e
if [ $# -ne 3 ]; then
  echo "usage: $0 TEMPLATE.html DATA.json OUT.html" >&2
  exit 2
fi
tpl=$1; json=$2; out=$3
[ -f "$tpl" ] || { echo "no such template: $tpl" >&2; exit 1; }
[ -f "$json" ] || { echo "no such data file: $json" >&2; exit 1; }
grep -qx '__HOMEDIR_DATA__' "$tpl" || { echo "template has no __HOMEDIR_DATA__ line: $tpl" >&2; exit 1; }
data=$(awk '{ sub(/^[ \t]+/, ""); printf "%s ", $0 }' "$json" |
  sed -e 's/&/\\u0026/g' -e 's/</\\u003c/g' -e 's/>/\\u003e/g' -e 's/ *$//')
DATA="$data" awk '$0 == "__HOMEDIR_DATA__" { print ENVIRON["DATA"]; next } { print }' "$tpl" > "$out"
echo "wrote $out"
