#!/usr/bin/env bash

# shellcheck source=./lib/base.sh
source "$SCRIPT_LIB_DIR/base.sh"

# A DLC install right after powerwash (android-container is ~600MB) competes
# with cryptohome formatting the new vault for disk I/O. On slow storage
# (SD cards) that stalls jbd2 for minutes, so keep DLC installs out of the way
# while restoring.

DLC_UPDATER_JOB="fydeos-dlc-updater"
readonly DLC_UPDATER_JOB
DLC_IDLE_WAIT_TIMEOUT_SECS=600
readonly DLC_IDLE_WAIT_TIMEOUT_SECS
DLC_STATE_INSTALLING=1
readonly DLC_STATE_INSTALLING

DLC_UPDATER_PAUSED="false"

pause_dlc_updater() {
  if initctl status "$DLC_UPDATER_JOB" 2> /dev/null | grep -q "start/running"; then
    info "Pausing $DLC_UPDATER_JOB during restore"
    stop "$DLC_UPDATER_JOB" > /dev/null 2>&1 || true
    DLC_UPDATER_PAUSED="true"
  fi
}

resume_dlc_updater() {
  if [[ "$DLC_UPDATER_PAUSED" = "true" ]]; then
    start "$DLC_UPDATER_JOB" > /dev/null 2>&1 || true
    DLC_UPDATER_PAUSED="false"
  fi
}

get_installing_dlcs() {
  command -v dlcservice_util > /dev/null 2>&1 || return 0
  local ids=""
  ids=$(dlcservice_util --timeout=15 --get_existing 2> /dev/null \
    | jq -r '.[].id' 2> /dev/null || true)
  local id=""
  local state=""
  for id in $ids; do
    state=$(dlcservice_util --timeout=15 --dlc_state --id="$id" 2> /dev/null \
      | jq -r '.state' 2> /dev/null || true)
    if [[ "$state" = "$DLC_STATE_INSTALLING" ]]; then
      echo "$id"
    fi
  done
}

wait_for_dlc_idle() {
  local start_time=""
  start_time=$(date +%s)
  local installing=""
  local logged="false"
  while true; do
    installing=$(get_installing_dlcs)
    if [[ -z "$installing" ]]; then
      return 0
    fi
    if [[ "$logged" = "false" ]]; then
      info "Waiting for DLC installation to finish: $(echo "$installing" | tr '\n' ' ')"
      logged="true"
    fi
    if (( $(date +%s) - start_time >= DLC_IDLE_WAIT_TIMEOUT_SECS )); then
      warn "DLC still installing after ${DLC_IDLE_WAIT_TIMEOUT_SECS}s, continue anyway"
      return 0
    fi
    sleep 5
  done
}
