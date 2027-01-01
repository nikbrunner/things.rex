#!/bin/sh
# Installs the latest release of things.rex or updates to it:
#
#   curl -fsSL https://raw.githubusercontent.com/nikbrunner/things.rex/main/install.sh | sh
#
# Removes it, and only what this script added:
#
#   curl -fsSL https://raw.githubusercontent.com/nikbrunner/things.rex/main/install.sh | sh -s -- --uninstall
#
# The checkout goes to ${XDG_DATA_HOME:-~/.local/share}/rex/things.rex, a link named things into
# the folder of Rex's init.lua, and two lines into init.lua itself, unless that is a symlink or
# has something about things in it.
set -eu

REPO=https://github.com/nikbrunner/things.rex
THINGS=/Applications/Things3.app/Contents/MacOS/thingscli
MARK='-- added by the things.rex installer'
SETUP='require("things").setup()'
BIND='rex.bind("alt+cmd+t", "things")'

config=${REX_CONFIG:-${XDG_CONFIG_HOME:-$HOME/.config}/rex/init.lua}
folder=$(dirname "$config")
link=$folder/things
checkout=${XDG_DATA_HOME:-$HOME/.local/share}/rex/things.rex
target=$checkout/lua/things

fail() {
	printf 'things.rex: %s\n' "$*" >&2
	exit 1
}

find_rex() {
	for rex in "$(command -v rex || true)" "${REX_BIN_DIR:-}/rex" \
		"$HOME/Library/Application Support/com.superlogical.rex/RexServer/Versions/Current/Rex Server.app/Contents/MacOS/rex"; do
		if [ -x "$rex" ]; then
			return
		fi
	done
	fail "Rex is not here. Get it from https://www.superlogical.com/rex and start it once."
}

is_our_link() {
	[ -L "$link" ] && [ "$(readlink "$link")" = "$target" ]
}

is_our_checkout() {
	[ -d "$checkout/.git" ] && [ "$(git -C "$checkout" config remote.origin.url)" = "$REPO" ]
}

is_symlinked() {
	path=$config
	while [ "$path" != "$HOME" ] && [ "$path" != / ] && [ "$path" != . ]; do
		if [ -L "$path" ]; then
			return
		fi
		path=$(dirname "$path")
	done
	return 1
}

check_machine() {
	[ "$(uname -s)" = Darwin ] || fail "Things runs on macOS only."
	[ -x "$THINGS" ] || fail "Things 3 is missing or too old. things.rex needs Things for Mac 3.26 or newer."
	git --version >/dev/null 2>&1 || fail "git is missing. xcode-select --install adds it."
	find_rex
}

check_rex() {
	# The installer on main can still pick a release that only needs block plugins.
	case "$version" in
	v0.6.[567])
		echo 'if not rex.plugin then error("no block plugins") end' >"$tmp/probe.lua"
		"$rex" config check "$tmp/probe.lua" >/dev/null 2>&1 ||
			fail "this Rex cannot run block plugins. Update Rex for Mac to 1.0.2 or newer."
		;;
	*)
		"$rex" version --json >"$tmp/version.json" &&
			revision=$(plutil -extract api_revision raw -expect integer "$tmp/version.json") &&
			[ "$revision" -ge 77 ] ||
			fail "Update the local Rex CLI to 1.1.0-preview.5 or newer. The Rex server needs that version too."
		echo "Before you reload, run 'rex server status' to check that the server runs 1.1.0-preview.5 or newer."
		;;
	esac
}

check_places() {
	if [ -e "$folder/things.lua" ]; then
		fail "$folder/things.lua is something else. Move it away and run this again."
	fi
	if { [ -e "$link" ] || [ -L "$link" ]; } && ! is_our_link; then
		fail "$link is something else. Move it away and run this again."
	fi
	if [ -e "$checkout" ] && ! is_our_checkout; then
		fail "$checkout is not a checkout of $REPO. Move it away and run this again."
	fi
}

# Leaves the file as it is when it cannot be read, and removes it when it held nothing else.
remove_lines() {
	grep -vxF -e "$SETUP $MARK" -e "$BIND $MARK" "$config" >"$tmp/init.lua" || [ $? -eq 1 ] || return 1
	if [ -s "$tmp/init.lua" ]; then
		cat "$tmp/init.lua" >"$config"
	else
		rm "$config"
	fi
}

by_hand() {
	cat <<-EOF
		$config $1, so it stays as it is. Add these lines, after your own key bindings:

		    $SETUP
		    $BIND

	EOF
}

add_lines() {
	added=
	if grep -Eq 'require.*things|nikbrunner/things' "$config" 2>/dev/null; then
		echo "$config loads things already and stays as it is."
	elif is_symlinked; then
		by_hand "is behind a symlink"
	elif grep -qw things "$config" 2>/dev/null; then
		by_hand "mentions things"
	elif grep -Eiq '"((alt|opt|option)\+(cmd|command|super)|(cmd|command|super)\+(alt|opt|option))\+t"' "$config" 2>/dev/null; then
		by_hand "has a binding for alt+cmd+t"
	else
		if [ -s "$config" ] && [ -n "$(tail -c 1 "$config")" ]; then
			echo >>"$config"
		fi
		printf '%s\n' "$SETUP $MARK" "$BIND $MARK" >>"$config"
		added=yes
		echo "Added setup() and the key alt+cmd+t to $config."
	fi
}

latest_release() {
	git ls-remote --tags --refs --sort=-version:refname "$REPO" 'v*' | sed -n '1s|.*refs/tags/||p'
}

install() {
	check_machine
	version=$(latest_release)
	check_rex
	check_places
	if [ -d "$checkout" ] && [ -n "$version" ]; then
		git -C "$checkout" fetch --quiet origin "refs/tags/$version:refs/tags/$version" || fail "$checkout could not be updated."
		if [ -n "$(git -C "$checkout" log HEAD --not --remotes --tags --oneline)" ]; then
			fail "$checkout has commits of yours, so it stays as it is."
		fi
		git -C "$checkout" checkout --quiet --detach "$version" || fail "$checkout could not be updated."
	elif [ -d "$checkout" ]; then
		git -C "$checkout" pull --quiet --ff-only origin main || fail "$checkout could not be updated."
	else
		mkdir -p "$(dirname "$checkout")"
		# The branch media holds the pictures of the README, which nobody needs here.
		git -c advice.detachedHead=false clone --quiet --single-branch --branch "${version:-main}" "$REPO" "$checkout" || fail "$REPO could not be cloned."
	fi
	mkdir -p "$folder"
	is_our_link || ln -s "$target" "$link"
	echo "things.rex ${version:-main}, $(git -C "$checkout" log -1 --format='%h from %cs') is in $checkout."
	add_lines

	if [ -e "$config" ] && ! "$rex" config check "$config" >"$tmp/check" 2>&1; then
		grep -i '^error' "$tmp/check" >&2 || true
		if [ "$added" ]; then
			remove_lines
			fail "rex config check fails with the new lines in $config, so they are out again."
		fi
		fail "rex config check finds errors in $config."
	fi
	echo "Now choose Reload Config in Rex's command palette, or run: rex config reload"
}

uninstall() {
	if is_our_link; then
		rm "$link"
		echo "Removed $link."
	fi
	if [ -f "$config" ] && ! is_symlinked && grep -qF -e "$MARK" "$config"; then
		remove_lines
		echo "Removed the installer's lines from $config."
	fi
	if is_our_checkout; then
		if [ -z "$(git -C "$checkout" status --porcelain)" ] && [ -z "$(git -C "$checkout" log HEAD --branches --not --remotes --tags --oneline)" ]; then
			rm -rf "$checkout"
			echo "Removed $checkout."
		else
			echo "$checkout has changes of yours, so it stays."
		fi
	fi
	if grep -nw things "$config" 2>/dev/null; then
		echo "$config still has these lines about things. Take out the ones for things.rex before you reload Rex."
	fi
}

main() {
	tmp=$(mktemp -d)
	trap 'rm -rf "$tmp"' EXIT
	case "${1:-}" in
	'') install ;;
	--uninstall) uninstall ;;
	*) fail "unknown option $1. The only one is --uninstall." ;;
	esac
}

main "$@"
