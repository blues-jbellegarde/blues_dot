# RED_HOST is always set: localhost when the tunnel is open, or the cluster URL when it is not.
# Everything else should just read RED_HOST (dbt reads DBT_KEY_REDSHIFT_HOST, kept the same).
#
# ~/.zprofile (untracked) sets RED_HOST to the cluster URL. _RED_CLUSTER_HOST remembers that URL
# so it can be put back when the tunnel closes. Only this file should use it.

[[ -n "$RED_HOST" && "$RED_HOST" != localhost ]] && export _RED_CLUSTER_HOST="$RED_HOST"

# Looks for a listener instead of connecting, because every connection goes through to Redshift
_redshift_listener() {
    lsof -nP -iTCP:5439 -sTCP:LISTEN -t 2>/dev/null
}

_redshift_tunnel_open() {
    [[ -n "$(_redshift_listener)" ]]
}

_redshift_route() {
    [[ -n "$_RED_CLUSTER_HOST" ]] || return 0
    # Leave a host that was set by hand alone
    [[ "$RED_HOST" == localhost || "$RED_HOST" == "$_RED_CLUSTER_HOST" ]] || return 0
    local host="$_RED_CLUSTER_HOST"
    _redshift_tunnel_open && host=localhost
    export RED_HOST="$host" DBT_KEY_REDSHIFT_HOST="$host"
}

# Why the tunnel is closed, and what to do about it
_redshift_tunnel_help() {
    local state
    state=$(~/.local/bin/redshift-tunnel login-state 2>/dev/null)
    case "$state" in
        login) echo "Your AWS login has expired. Run red-up to log in and reconnect the tunnel." ;;
        offline) echo "AWS is unreachable too, so check your network. The tunnel reconnects by itself." ;;
        *) echo "Run red-up to reconnect the tunnel. Log: ~/Library/Logs/redshift-tunnel.log" ;;
    esac
}

# Is Redshift reachable, and which way are we going?
red-check() {
    [[ -n "$RED_HOST" ]] || { echo "RED_HOST is not set"; return 1; }
    local route="VPN"
    [[ "$RED_HOST" == localhost ]] && route="tunnel"
    if nc -z -G 3 "$RED_HOST" 5439 2>/dev/null; then
        echo "Redshift reachable through the $route"
    elif [[ "$route" == tunnel ]]; then
        echo "Redshift unreachable: the tunnel closed"
        _redshift_tunnel_help
        return 1
    else
        echo "Redshift unreachable: the tunnel is closed and the VPN is not connected"
        _redshift_tunnel_help
        return 1
    fi
}

# Get the tunnel working again: log in if needed, restart it, wait for it, then check.
# Restarting cuts off any query that is running through the tunnel.
red-up() {
    local service="gui/$UID/com.blues.redshift-tunnel" old new
    if ! launchctl print "$service" >/dev/null 2>&1; then
        echo "The tunnel service is not installed. Run: just tunnel-install (from ~/.dotfiles)"
        return 1
    fi
    aws sts get-caller-identity --profile blues-prod >/dev/null 2>&1 \
        || aws sso login --profile blues-prod || return 1
    old=$(_redshift_listener)
    launchctl kickstart -k "$service" >/dev/null || return 1
    echo "Waiting for the tunnel..."
    for _ in {1..30}; do
        new=$(_redshift_listener)
        # The old session can hold the port for a moment, so wait for a new one
        [[ -n "$new" && "$new" != "$old" ]] && break
        sleep 1
    done
    _redshift_route
    red-check
}

if [[ -n "$_RED_CLUSTER_HOST" ]]; then
    autoload -Uz add-zsh-hook
    add-zsh-hook preexec _redshift_route
    _redshift_route
fi
