#!/bin/sh
set -eu
test_dir=$(mktemp -d)
source_file=$(cd "$(dirname "$0")/.." && pwd)/xmenu-v1.0.sh
sed '/^main "$@"$/d' "$source_file" |
    sed "s#/opt/sbin/.xkeen/01_info/01_info_variable.sh#$test_dir/xkeen-variable.sh#g; s#/opt/sbin/xkeen#$test_dir/opt/sbin/xkeen#g; s#/opt/bin/xkeen#$test_dir/opt/bin/xkeen#g" > "$test_dir/library.sh"
# shellcheck disable=SC1090
. "$test_dir/library.sh"
ROOT_DIR="$test_dir/xmenu"
mkdir -p "$ROOT_DIR" "$test_dir/bin"
trap 'rm -rf "$test_dir"' 0
fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }

# XKeen's installed build is authoritative even when Xmenu's old marker disagrees.
printf 'Stable\n' > "$ROOT_DIR/xkeen-channel"
printf 'xkeen_build="Beta"\n' > "$test_dir/xkeen-variable.sh"
test "$(xkeen_channel)" = Beta || fail 'installed Beta build was hidden by stale Xmenu Stable marker'
printf 'xkeen_build="Stable"\n' > "$test_dir/xkeen-variable.sh"
test "$(xkeen_channel)" = Stable || fail 'installed Stable build was not detected'

# Keep compatibility with systems where XKeen has no build metadata file.
rm -f "$test_dir/xkeen-variable.sh"
test "$(xkeen_channel)" = Stable || fail 'legacy Xmenu channel marker was not used as fallback'

# The management submenu must resolve an executable from PATH when the canonical
# /opt/sbin/xkeen path is absent (common for alternate Entware layouts).
printf '#!/bin/sh\nexit 0\n' > "$test_dir/bin/xkeen"
chmod +x "$test_dir/bin/xkeen"
PATH="$test_dir/bin:$PATH"
export PATH
test "$(xmenu_xkeen_command)" = "$test_dir/bin/xkeen" || fail 'XKeen executable was not resolved from PATH'
xmenu_xkeen_is_installed || fail 'XKeen installed through PATH was not detected'

# A group title should disappear when all its currently available items are hidden.
printf 'ru\n' > "$ROOT_DIR/language"
printf '12\n23\n' > "$ROOT_DIR/hidden-menu-items"
xmenu_load_hidden_items
_XMENU_RENDER_WIDTH=80
rendered="$test_dir/menu.txt"
xmenu_render_main_items > "$rendered"
if grep -Fq 'Управление XKeen и nfqws2' "$rendered"; then
    fail 'empty XKeen/nfqws2 group header remained after hiding both items'
fi

# The complete-removal action must use the same resolver as management/update.
cat > "$test_dir/bin/xkeen" <<'EOF'
#!/bin/sh
printf '%s\n' "$@" > "$XKEEN_CALL_LOG"
EOF
chmod +x "$test_dir/bin/xkeen"
XKEEN_CALL_LOG="$test_dir/xkeen-args"
export XKEEN_CALL_LOG
xmenu_xkeen_command() { printf '%s' "$test_dir/bin/xkeen"; }
confirm() { return 0; }
remove_xkeen_component || fail 'full XKeen removal rejected a PATH-resolved executable'
grep -Fxq -- '-remove' "$XKEEN_CALL_LOG" || fail 'full XKeen removal did not call xkeen -remove'

# Core removal and Discord helpers must use the shared resolver too, including
# alternate Entware layouts where xkeen lives in /opt/bin or on PATH.
is_installed() { return 1; }
remove_xkeen_core xray || fail 'Xray removal did not use a PATH-resolved XKeen executable'
grep -Fxq -- '-dx' "$XKEEN_CALL_LOG" || fail 'Xray removal did not call xkeen -dx'
remove_xkeen_core mihomo || fail 'Mihomo removal did not use a PATH-resolved XKeen executable'
grep -Fxq -- '-dm' "$XKEEN_CALL_LOG" || fail 'Mihomo removal did not call xkeen -dm'

XMENU_DISCORD_CONF="$test_dir/discord/fullsession.conf"
XMENU_XKEEN_EXCLUDE="$test_dir/discord/port_exclude.lst"
export XMENU_DISCORD_CONF XMENU_XKEEN_EXCLUDE
confirm() { return 0; }
LOCK_DIR="$test_dir/operation.lock"
BACKUP_DIR="$test_dir/backups"
pidof() { [ "$1" = mihomo ]; }
mkdir -p "$(dirname "$XMENU_XKEEN_EXCLUDE")"
printf %s "1234" > "$XMENU_XKEEN_EXCLUDE"
xmenu_discord_xkeen_exclude || fail 'Discord exclusion rejected a PATH-resolved XKeen executable'
grep -Fxq '19294:19344' "$XMENU_XKEEN_EXCLUDE" || fail 'Discord port range was not added for alternate XKeen layout'

grep -Fxq '1234' "$XMENU_XKEEN_EXCLUDE" || fail 'existing final line was joined to the new range'
grep -Fxq -- '-restart' "$XKEEN_CALL_LOG" || fail 'running Mihomo did not offer restart'


# Resolve numbers against the frame, even if XKeen disappears before input.
XMENU_HIDDEN_ITEMS=''
xmenu_xkeen_is_installed() { return 0; }
xmenu_render_main_items > "$rendered"
xmenu_xkeen_is_installed() { return 1; }
test "$(xmenu_main_resolve_choice 13)" = 23 || fail 'menu dispatch changed after render'

# A failed read must never replace the existing crontab.
crontab() {
    if [ "$1" = -l ]; then printf '%s\n' 'permission denied' >&2; return 1; fi
    touch "$test_dir/cron-written"
}
if ensure_geoipset_cron; then fail 'failed crontab read was treated as an empty crontab'; fi
test ! -e "$test_dir/cron-written" || fail 'unreadable crontab was overwritten'

# Legacy copies next to opkg.conf are selectable and remain available.
XMENU_OPKG_CONFIG_DIR="$test_dir/opkg"
XMENU_OPKG_BACKUP_DIR="$test_dir/opkg-backups"
mkdir -p "$XMENU_OPKG_CONFIG_DIR" "$XMENU_OPKG_BACKUP_DIR"
printf '%s\n' current > "$XMENU_OPKG_CONFIG_DIR/opkg.conf"
printf '%s\n' 'src/gz older https://example.test/entware' > "$XMENU_OPKG_CONFIG_DIR/opkg.conf.bak-old"
_read_or_eof() { _read_value=1; }
xmenu_opkg_restore_config_locked || fail 'legacy OPKG backup could not be restored'
grep -Fxq 'src/gz older https://example.test/entware' "$XMENU_OPKG_CONFIG_DIR/opkg.conf" || fail 'wrong OPKG backup restored'
grep -Fxq current "$XMENU_OPKG_BACKUP_DIR"/opkg.conf.*.bak || fail 'previous OPKG config not backed up'

printf 'PASS: XKeen channel detection and command resolution\n'
