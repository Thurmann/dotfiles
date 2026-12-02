#!/usr/bin/env bash

# Manage the PostgREST jwt-secret in the local postgrest config.
POSTGREST_CONFIG="${POSTGREST_CONFIG:-$HOME/workspace/postgrest/postgrest.config}"

create_secret() {
  LC_CTYPE=C tr -dc A-Za-z0-9 < /dev/urandom | head -c 32 | xargs
}

add_secret_to_config() {
    local secret="$1"
    local tmp_config

    # Drop the old jwt-secret line, then append the new one
    tmp_config="$(mktemp)"
    grep -v '^jwt-secret' "$POSTGREST_CONFIG" > "$tmp_config"
    mv "$tmp_config" "$POSTGREST_CONFIG"
    echo "jwt-secret = \"$secret\"" >> "$POSTGREST_CONFIG"
}

simple_request() {
    # A JWT signed with the jwt-secret; supply it per run rather than storing it in the repo
    TOKEN="${POSTGREST_TOKEN:?set POSTGREST_TOKEN to a JWT signed with the jwt-secret}"
    curl http://localhost:3000/todos -X POST \
         -H "Authorization: Bearer $TOKEN"   \
         -H "Content-Type: application/json" \
         -d '{"task": "learn how to auth"}'
}

if [ "$1" = "create" ]; then
    create_secret
elif [ "$1" = "request" ]; then
    simple_request
elif [ "$1" = "add_secret" ] && [ "$2" ]; then
    add_secret_to_config "$2"
elif [ "$1" = "all" ]; then
    my_secret=$(create_secret)
    echo "secret created: $my_secret"
    add_secret_to_config "$my_secret"
else
    echo "Usage: $0 {all|create|request|add_secret <secret>}"
fi
