#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")"
if [[ ! -x target/release/dayos-linux ]]; then
  printf '%s\n' 'Build first: cargo build --release' >&2
  exit 1
fi
bin_dir="$HOME/.local/bin"
data_dir="${XDG_DATA_HOME:-$HOME/.local/share}"
install -Dm755 target/release/dayos-linux "$bin_dir/dayos-linux"
install -Dm644 assets/sun.svg "$data_dir/icons/hicolor/scalable/apps/io.github.dayos.Linux.svg"
mkdir -p "$data_dir/applications"
# Desktop Entry spec requires escaping path characters in quoted Exec arguments.
exec_path="$bin_dir/dayos-linux"
exec_path="${exec_path//\\/\\\\}"
exec_path="${exec_path//\"/\\\"}"
exec_path="${exec_path//\$/\\\$}"
exec_path="${exec_path//\`/\\\`}"
exec_path="${exec_path//%/%%}"
cat > "$data_dir/applications/io.github.dayos.Linux.desktop" <<DESKTOP
[Desktop Entry]
Type=Application
Name=DayOS
Comment=Native personal planning workspace
Exec="$exec_path"
Icon=io.github.dayos.Linux
Terminal=false
Categories=Office;Calendar;GTK;
StartupNotify=true
DESKTOP
printf 'Installed DayOS for this user.\n'
