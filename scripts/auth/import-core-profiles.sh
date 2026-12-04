#!/usr/bin/env bash
set -euo pipefail

: "${CORE_PROFILE_SOURCE:?Set the libpq service name for Core read access}"
: "${AUTH_PROFILE_DESTINATION:?Set the libpq service name for Auth write access}"
umask 077
export_file=$(mktemp /tmp/sonimbus-core-profiles.XXXXXXXX)
trap 'rm -f -- "$export_file"' EXIT

PGSERVICE="$CORE_PROFILE_SOURCE" psql -X -v ON_ERROR_STOP=1 -c \
    'COPY (SELECT user_id, display_name FROM core.user_profiles WHERE version = 0) TO STDOUT WITH (FORMAT CSV)' \
    > "$export_file"

PGSERVICE="$AUTH_PROFILE_DESTINATION" psql -X -v ON_ERROR_STOP=1 --single-transaction \
    -c 'CREATE TEMP TABLE previous_profiles (user_id UUID PRIMARY KEY, display_name TEXT NOT NULL)' \
    -c "\\copy previous_profiles FROM '$export_file' WITH (FORMAT CSV)" \
    -c 'INSERT INTO auth.profiles (account_id, display_name)
        SELECT p.user_id, p.display_name FROM previous_profiles p
        JOIN auth.accounts a ON a.id = p.user_id
        ON CONFLICT (account_id) DO NOTHING'
