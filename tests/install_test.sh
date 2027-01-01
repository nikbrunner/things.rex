#!/bin/bash
# Runs install.sh in throwaway homes, against a local clone of the working tree. Needs a Mac with
# Things and Rex, and never talks to a Rex server.
set -euo pipefail
cd "$(dirname "$0")/.."

ROOT=$(mktemp -d)
trap 'rm -rf "$ROOT"' EXIT
REX_DIR=$(dirname "$(command -v rex)")
SCRIPT=$PWD/install.sh

git init --quiet --initial-branch=main "$ROOT/origin"
cp -R lua "$ROOT/origin/"
commit() {
	git -C "$ROOT/origin" add lua
	git -C "$ROOT/origin" -c user.name=test -c user.email=test@example.com commit --quiet -m "$1"
}
commit one
git -C "$ROOT/origin" branch media

new_home() {
	HOME_DIR=$ROOT/$1
	CONFIG=$HOME_DIR/.config/rex/init.lua
	CHECKOUT=$HOME_DIR/.local/share/rex/things.rex
	mkdir -p "$(dirname "$CONFIG")"
	git config --file "$HOME_DIR/.gitconfig" "url.file://$ROOT/origin.insteadOf" https://github.com/nikbrunner/things.rex
}

# run WANTED_EXIT [VARIABLE=VALUE...] [--uninstall]
run() {
	local wanted=$1 code=0 vars=()
	shift
	while [[ ${1:-} == *=* ]]; do
		vars+=("$1")
		shift
	done
	env -i HOME="$HOME_DIR" PATH="$REX_DIR:/usr/bin:/bin" REX_SERVER="unix://$ROOT/none.sock" ${vars[@]+"${vars[@]}"} \
		sh "$SCRIPT" "$@" >"$ROOT/out" 2>&1 || code=$?
	[ "$code" = "$wanted" ] || stop "exit $code, want $wanted"
}
stop() {
	echo "$CASE: $1" >&2
	cat "$ROOT/out" >&2
	exit 1
}
says() { grep -qF -e "$1" "$ROOT/out" || stop "does not say: $1"; }
linked() { [ "$(readlink "$(dirname "$CONFIG")/things")" = "$CHECKOUT/lua/things" ] || stop "no link"; }
only_main() { [ -z "$(git -C "$CHECKOUT" branch -r --list origin/media)" ] || stop "fetched the pictures"; }
same() { cmp -s "$1" "$2" || stop "$1 has changed"; }
untouched() { [ ! -e "$CHECKOUT" ] || stop "cloned although it stopped"; }
checks() { rex config check "$CONFIG" | grep -q 'nikbrunner.things: Lua module things.block' || stop "Rex does not see the plugin"; }

CASE=fresh
new_home fresh
run 0
linked
checks
says "Reload Config"
[ "$(wc -l <"$CONFIG")" -eq 2 ] || stop "init.lua should have two lines"
only_main

CASE="second run"
cp "$CONFIG" "$ROOT/before"
echo "-- newer" >>"$ROOT/origin/lua/things/init.lua"
commit two
run 0
same "$CONFIG" "$ROOT/before"
grep -q newer "$CHECKOUT/lua/things/init.lua" || stop "not updated"
says "loads things already"

CASE="the latest release"
git -C "$ROOT/origin" tag v0.9.0
echo "-- released" >>"$ROOT/origin/lua/things/init.lua"
commit three
git -C "$ROOT/origin" tag v0.10.0
echo "-- unreleased" >>"$ROOT/origin/lua/things/init.lua"
commit four
released() {
	says "things.rex v0.10.0"
	grep -q -- "-- released" "$CHECKOUT/lua/things/init.lua" || stop "not the latest release"
	! grep -q -- "-- unreleased" "$CHECKOUT/lua/things/init.lua" || stop "took main"
	only_main
}
run 0
released
run 0
released
git -C "$CHECKOUT" -c user.name=test -c user.email=test@example.com commit --quiet --allow-empty -m mine
run 1
says "has commits of yours"
run 0 --uninstall
says "has changes of yours"
git -C "$CHECKOUT" checkout --quiet v0.10.0
run 0
released

CASE=uninstall
run 0 --uninstall
[ ! -e "$CONFIG" ] && [ ! -e "$CHECKOUT" ] && [ ! -L "$HOME_DIR/.config/rex/things" ] || stop "something is left"
run 0 --uninstall

CASE="a config without a newline at its end"
new_home existing
printf 'rex.bind("cmd+e", "pane.zoom")' >"$CONFIG"
run 0
checks
run 0 --uninstall
[ "$(cat "$CONFIG")" = 'rex.bind("cmd+e", "pane.zoom")' ] || stop "init.lua is not what it was"

CASE="uninstall with changes in the checkout"
run 0
echo "-- mine" >>"$CHECKOUT/lua/things/init.lua"
run 0 --uninstall
says "has changes of yours"
[ -e "$CHECKOUT" ] || stop "threw the changes away"

CASE="symlinked init.lua"
new_home symlink
mkdir "$HOME_DIR/dots"
echo 'rex.bind("cmd+e", "pane.zoom")' >"$HOME_DIR/dots/init.lua"
cp "$HOME_DIR/dots/init.lua" "$ROOT/before"
ln -s "$HOME_DIR/dots/init.lua" "$CONFIG"
run 0
linked
same "$HOME_DIR/dots/init.lua" "$ROOT/before"
says 'require("things").setup()'
echo 'require("things").setup()' >>"$HOME_DIR/dots/init.lua"
checks
run 0
says "loads things already"
run 0 --uninstall
says "still has these lines"
grep -q things "$CONFIG" || stop "edited the file behind the symlink"

for name in .config/rex .config; do
	CASE="symlinked $name"
	new_home "folder-${name//\//-}"
	rm -r "${HOME_DIR:?}/$name"
	mkdir "$HOME_DIR/dots"
	ln -s "$HOME_DIR/dots" "$HOME_DIR/$name"
	run 0
	linked
	says "behind a symlink"
	[ ! -e "$CONFIG" ] || stop "made an init.lua behind the symlink"
done

CASE="foreign things"
for kind in folder file link; do
	new_home "foreign-$kind"
	case $kind in
	folder) mkdir "$HOME_DIR/.config/rex/things" ;;
	file) echo 'return {}' >"$HOME_DIR/.config/rex/things.lua" ;;
	link) ln -s /nowhere "$HOME_DIR/.config/rex/things" ;;
	esac
	run 1
	says "is something else"
	untouched
	[ ! -e "$CONFIG" ] || stop "wrote init.lua"
done

CASE="foreign checkout"
new_home checkout
mkdir -p "$CHECKOUT"
run 1
says "is not a checkout of"

CASE="things and alt+cmd+t in the config"
new_home mentioned
echo '-- all my things' >"$CONFIG"
run 0
says "mentions things"
echo 'rex.bind("Opt+Cmd+T", "pane.zoom")' >"$CONFIG"
run 0
says "has a binding for alt+cmd+t"

CASE="a config with an error"
new_home broken
printf 'rex.bind("cmd+e", "pane.zoom")\nreturn {}\n' >"$CONFIG"
cp "$CONFIG" "$ROOT/before"
run 1
says "are out again"
same "$CONFIG" "$ROOT/before"

CASE="REX_CONFIG and the XDG folders"
new_home variables
run 0 "REX_CONFIG=$HOME_DIR/my rex/main.lua" "XDG_DATA_HOME=$HOME_DIR/data"
[ "$(readlink "$HOME_DIR/my rex/things")" = "$HOME_DIR/data/rex/things.rex/lua/things" ] || stop "no link"
grep -q things "$HOME_DIR/my rex/main.lua" || stop "no lines"
run 0 "XDG_CONFIG_HOME=$HOME_DIR/xdg"
[ -L "$HOME_DIR/xdg/rex/things" ] || stop "no link in XDG_CONFIG_HOME"

CASE="missing Things"
new_home missing
sed 's|^THINGS=.*|THINGS=/nowhere/thingscli|' install.sh >"$ROOT/without-things.sh"
SCRIPT=$ROOT/without-things.sh run 1
says "Things 3 is missing"
untouched

CASE="Rex preview.4 has block plugins but is too old"
mkdir "$ROOT/old"
cat >"$ROOT/old/rex" <<'EOF'
#!/bin/sh
case "$*" in
'version --json') echo '{"rex_version":"1.1.0-preview.4","api_revision":69}' ;;
'config check '*) exit 0 ;;
*) exit 1 ;;
esac
EOF
chmod +x "$ROOT/old/rex"
REX_DIR=$ROOT/old run 1
says "1.1.0-preview.5 or newer"
untouched
[ ! -e "$CONFIG" ] || stop "wrote init.lua"

CASE="Rex preview.4 can still install v0.6.7"
git -C "$ROOT/origin" tag -d v0.9.0 v0.10.0 >/dev/null
git -C "$ROOT/origin" tag v0.6.7
REX_DIR=$ROOT/old run 0
says "things.rex v0.6.7"
REX_DIR=$ROOT/none run 0 --uninstall

CASE="a Rex without block plugins, and none"
printf '#!/bin/sh\nexit 1\n' >"$ROOT/old/rex"
REX_DIR=$ROOT/old run 1
says "Update Rex for Mac to 1.0.2"
REX_DIR=$ROOT/none run 1
says "Rex is not here"
untouched

CASE="an unknown option"
run 1 --remove
says "unknown option"

echo "install ok"
