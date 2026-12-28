# Point Redshift hosts at the local tunnel when it is open, or at the cluster when it is not.
# RED_HOST comes from ~/.zprofile (untracked). Without it, this file does nothing.

[[ -n "$RED_HOST" && "$RED_HOST" != localhost ]] && export RED_HOST_DIRECT="$RED_HOST"

# Looks for a listener instead of connecting, because every connection goes through to Redshift
_redshift_tunnel_open() {
    lsof -nP -iTCP:5439 -sTCP:LISTEN -t >/dev/null 2>&1
}

_redshift_route() {
    [[ -n "$RED_HOST_DIRECT" ]] || return 0
    # Leave a host that was set by hand alone
    [[ "$RED_HOST" == localhost || "$RED_HOST" == "$RED_HOST_DIRECT" ]] || return 0
    local host="$RED_HOST_DIRECT"
    _redshift_tunnel_open && host=localhost
    export RED_HOST="$host" DBT_KEY_REDSHIFT_HOST="$host"
}

red-status() {
    _redshift_tunnel_open && echo "Tunnel: open" || echo "Tunnel: closed (see ~/Library/Logs/redshift-tunnel.log)"
    echo "Redshift host: ${RED_HOST:-not set}"
}

if [[ -n "$RED_HOST_DIRECT" ]]; then
    autoload -Uz add-zsh-hook
    add-zsh-hook preexec _redshift_route
    _redshift_route
fi
