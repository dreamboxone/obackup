#!/bin/sh
set -eu

src="$(CDPATH='' cd -- "$(dirname "$0")/.." && pwd)/root/usr/bin/obackup"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

# Check both scripts embedded in the main shell file, not just its outer syntax.
sh -n "$src"
awk '/^RESTORE_SCRIPT_EOF$/ { exit } seen { print } /^    cat << .RESTORE_SCRIPT_EOF. >/ { seen=1 }' \
    "$src" > "$tmp/restore.sh"
awk '/^INIT_SCRIPT_EOF$/ { exit } seen { print } /^    cat << .INIT_SCRIPT_EOF. >/ { seen=1 }' \
    "$src" > "$tmp/init.sh"
[ -s "$tmp/restore.sh" ] && [ -s "$tmp/init.sh" ]
sh -n "$tmp/restore.sh"
sh -n "$tmp/init.sh"

# Run the installed-package parser with apk-tools 3 style output. Both a
# universal application and its architecture-specific native helper matter.
sed -n '/^build_apk_installed_cache() {/,/^}/p' "$src" > "$tmp/functions.sh"
sed -n '/^get_apk_installed_version() {/,/^}/p' "$src" >> "$tmp/functions.sh"
mkdir "$tmp/bin"
cat > "$tmp/bin/apk" <<'EOF'
#!/bin/sh
printf '%s\n' \
    'zirgozar-5.10.5-r4 noarch [installed]' \
    'zirgozar-native-5.10.5-r4 x86_64 [installed]' \
    'sstp-client-1.0.22-r3 x86_64 [installed]'
EOF
chmod +x "$tmp/bin/apk"
(
    PATH="$tmp/bin:$PATH"
    export APK_INSTALLED_CACHE="$tmp/installed"
    . "$tmp/functions.sh"
    [ "$(get_apk_installed_version zirgozar)" = '5.10.5-r4' ]
    [ "$(get_apk_installed_version zirgozar-native)" = '5.10.5-r4' ]
    [ "$(get_apk_installed_version sstp-client)" = '1.0.22-r3' ]
)

# The repository and trusted public key must be covered by the backup digest.
sed -n '/^seal_backup_tree() {/,/^}/p' "$src" >> "$tmp/functions.sh"
mkdir -p "$tmp/backup/manifest" "$tmp/backup/configs" "$tmp/backup/packages" \
    "$tmp/backup/repositories" "$tmp/backup/recovery"
printf 'key\n' > "$tmp/backup/manifest/key.pub"
printf 'feed\n' > "$tmp/backup/repositories/custom.list"
(
    . "$tmp/functions.sh"
    seal_backup_tree "$tmp/backup"
)
(cd "$tmp/backup" && sha256sum -c manifest/root.sha256 >/dev/null)
printf 'changed\n' > "$tmp/backup/repositories/custom.list"
if (cd "$tmp/backup" && sha256sum -c manifest/root.sha256 >/dev/null 2>&1); then
    echo 'Repository tampering passed checksum verification' >&2
    exit 1
fi

echo 'smoke tests passed'
