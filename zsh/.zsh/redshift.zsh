# RED_HOST is always set: localhost when the tunnel is open, or the cluster URL when it is not.
# Everything else should just read RED_HOST (dbt reads DBT_KEY_REDSHIFT_HOST, kept the same).
#
# ~/.zprofile (untracked) sets RED_HOST to the cluster URL. _RED_CLUSTER_HOST remembers that URL
# so it can be put back when the tunnel closes. Only this file should use it.

[[ -n "$RED_HOST" && "$RED_HOST" != localhost ]] && export _RED_CLUSTER_HOST="$RED_HOST"

# Looks for a listener instead of connecting, because every connection goes through to Redshift
_redshift_tunnel_open() {
    lsof -nP -iTCP:5439 -sTCP:LISTEN -t >/dev/null 2>&1
}

_redshift_route() {
    [[ -n "$_RED_CLUSTER_HOST" ]] || return 0
    # Leave a host that was set by hand alone
    [[ "$RED_HOST" == localhost || "$RED_HOST" == "$_RED_CLUSTER_HOST" ]] || return 0
    local host="$_RED_CLUSTER_HOST"
    _redshift_tunnel_open && host=localhost
    export RED_HOST="$host" DBT_KEY_REDSHIFT_HOST="$host"
}

# Is Redshift reachable, and which way are we going?
red-check() {
    [[ -n "$RED_HOST" ]] || { echo "RED_HOST is not set"; return 1; }
    local route="VPN"
    [[ "$RED_HOST" == localhost ]] && route="tunnel"
    if nc -z -G 3 "$RED_HOST" 5439 2>/dev/null; then
        echo "Redshift reachable through the $route"
    elif [[ "$route" == tunnel ]]; then
        echo "Redshift unreachable: the tunnel closed (see ~/Library/Logs/redshift-tunnel.log)"
        return 1
    else
        echo "Redshift unreachable: the tunnel is closed and the VPN is not connected"
        echo "Tunnel log: ~/Library/Logs/redshift-tunnel.log"
        return 1
    fi
}

if [[ -n "$_RED_CLUSTER_HOST" ]]; then
    autoload -Uz add-zsh-hook
    add-zsh-hook preexec _redshift_route
    _redshift_route
fi
