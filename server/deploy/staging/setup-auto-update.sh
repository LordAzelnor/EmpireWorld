#!/usr/bin/env bash
# Installation sur le serveur systemd de staging. Argument facultatif : template Web Godot de même version.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
if [[ -f /etc/empire-world-web/Caddyfile ]]; then
    version=$(/opt/godot/godot --version)
    template_dir="/var/lib/empire/.local/share/godot/export_templates/${version%.official.*}"
    template="$template_dir/web_nothreads_release.zip"
    if [[ -n ${1:-} ]]; then
        unzip -tq "$1" >/dev/null
        runuser -u empire -- mkdir -p "$template_dir"
        temp=$(runuser -u empire -- mktemp "$template_dir/.template.XXXXXX")
        runuser -u empire -- tee "$temp" < "$1" >/dev/null
        runuser -u empire -- mv -f "$temp" "$template"
    fi
    runuser -u empire -- test -s "$template" || { echo "Template Web Godot requis : $template" >&2; exit 1; }
fi
install -d -m 755 /usr/local/libexec
install -m 755 "$here/auto-update.py" /usr/local/libexec/empire-staging-update
install -m 755 "$here/export-firefox.sh" /usr/local/libexec/empire-export-firefox
if [[ -f /usr/local/sbin/empire-deploy ]]; then
    install -m 755 "$here/empire-deploy" /usr/local/sbin/empire-deploy
fi
install -m 644 "$here/empire-staging-update."{service,timer} /etc/systemd/system/
systemctl daemon-reload
systemctl enable --now empire-staging-update.timer
systemctl start empire-staging-update.service
