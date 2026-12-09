#!/usr/bin/env bash
# Static checks: Rojo build, Selene lint, Luau type analysis (compared to the saved baseline).
# Run from the project folder: bash scripts/check.sh
set -u
export PATH="$HOME/.rokit/bin:$PATH"
cd "$(dirname "$0")/.."
fail=0

out="${TMPDIR:-/tmp}/oc-check.rbxlx"
if rojo build -o "$out" >/dev/null; then echo "rojo build: ok"; else echo "rojo build: FAILED"; fail=1; fi

selene src >/tmp/oc-selene.txt 2>&1
if grep -q "^0 errors" /tmp/oc-selene.txt; then echo "selene: ok ($(grep -o '[0-9]* warnings' /tmp/oc-selene.txt))"; else echo "selene: ERRORS"; tail -30 /tmp/oc-selene.txt; fail=1; fi

if [ ! -f .tools/globalTypes.d.luau ]; then
	mkdir -p .tools
	curl -sSfL -o .tools/globalTypes.d.luau https://raw.githubusercontent.com/JohnnyMorganz/luau-lsp/main/scripts/globalTypes.None.d.luau
fi
rojo sourcemap -o sourcemap.json default.project.json >/dev/null
luau-lsp analyze --definitions=.tools/globalTypes.d.luau --sourcemap=sourcemap.json --ignore="vendor/**" src 2>&1 \
	| sed -E 's/.*ocean-county.//' | sort -u > .tools/analyze-now.txt
if [ -f .tools/analyze-baseline.txt ]; then
	new=$(comm -13 <(sed -E 's/\([0-9]+,[0-9]+\)//' .tools/analyze-baseline.txt | sort -u) <(sed -E 's/\([0-9]+,[0-9]+\)//' .tools/analyze-now.txt | sort -u))
	if [ -n "$new" ]; then echo "luau-lsp: NEW issues vs baseline:"; echo "$new"; fail=1; else echo "luau-lsp: no new issues ($(wc -l < .tools/analyze-now.txt) known)"; fi
else
	cp .tools/analyze-now.txt .tools/analyze-baseline.txt; echo "luau-lsp: baseline saved"
fi
exit $fail
