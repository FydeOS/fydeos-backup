#!/usr/bin/env bash

# shellcheck source=./lib/base.sh
source "$SCRIPT_LIB_DIR/base.sh"

AUTH_SESSION_ID=""

start_auth_session() {
  local email="$1"
  local output=""
  output=$(cryptohome --action=start_auth_session --user="$email" 2>&1 || true)
  AUTH_SESSION_ID=$(echo "$output" | grep -oE 'auth_session_id: .*' \
    | awk '{print $2}' || true)
  if [[ -z "$AUTH_SESSION_ID" ]]; then
    error "Failed to start auth session for $email"
    error "$output"
    exit 1
  fi
}

create_persistent_user() {
  cryptohome --action=create_persistent_user \
    --auth_session_id="$AUTH_SESSION_ID"
}

prepare_persistent_vault() {
  cryptohome --action=prepare_persistent_vault \
    --auth_session_id="$AUTH_SESSION_ID"
}

add_auth_factor() {
  local password="$1"
  cryptohome --action=add_auth_factor \
    --auth_session_id="$AUTH_SESSION_ID" \
    --key_label="gaia" \
    --password="$password"
}

invalidate_auth_session() {
  cryptohome --action=invalidate_auth_session \
    --auth_session_id="$AUTH_SESSION_ID"
}

cryptohome_unmount() {
  cryptohome --action=unmount
}


remove_user_description() {
  local email="$1"
  echo "If you want to remove the user created by this script, please run the commands below:"
  echo "$ cryptohome --action=unmount"
  echo "$ cryptohome --action=remove --force --user=${email}"
}

post_cryptohome_action() {
  debug "AUTH_SESSION_ID: $AUTH_SESSION_ID"
  if [[ -n "$AUTH_SESSION_ID" ]]; then
    invalidate_auth_session > /dev/null 2>&1 || true
    cryptohome_unmount > /dev/null 2>&1 || true
  fi
}

create_user() {
  AUTH_SESSION_ID=""
  local email="$1"
  local password="$2"
  info "Creating user ${email}"

  start_auth_session "$email"
  if ! create_persistent_user || ! prepare_persistent_vault \
      || ! add_auth_factor "$password"; then
    error "Failed to create user ${email}, removing the incomplete user"
    remove_incomplete_user "$email"
    exit 1
  fi
}

# A vault without any auth factor can never be unlocked; it is what an
# interrupted create_user leaves behind.
is_user_without_auth_factor() {
  local email="$1"
  local output=""
  output=$(cryptohome --action=list_auth_factors --user="$email" 2>&1 || true)
  [[ "$output" == *"CRYPTOHOME_ERROR_NOT_SET"* ]] \
    && [[ "$output" == *"configured_auth_factors: {}"* ]]
}

remove_incomplete_user() {
  local email="$1"
  if [[ -n "$AUTH_SESSION_ID" ]]; then
    invalidate_auth_session > /dev/null 2>&1 || true
    AUTH_SESSION_ID=""
  fi
  cryptohome_unmount > /dev/null 2>&1 || true
  if ! cryptohome --action=remove --force --user="$email" < /dev/null \
      > /dev/null 2>&1; then
    warn "Failed to remove the incomplete user ${email}"
    remove_user_description "$email"
  fi
}

authenticate_auth_factor() {
  local password="$1"
  local keylabel="$2"

  cryptohome --action=authenticate_auth_factor \
    --auth_session_id="$AUTH_SESSION_ID" \
    --key_label="$keylabel" \
    --password="$password"
}

try_to_login_as_user() {
  AUTH_SESSION_ID=""
  local email="$1"
  local password="$2"
  info "Trying to login user $email"
  start_auth_session "$email"
  authenticate_auth_factor "$password" "gaia" || authenticate_auth_factor "$password" "local-password"
  prepare_persistent_vault
}

get_system_salt() {
  cryptohome --action=get_system_salt
}
