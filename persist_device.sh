persist_device() {
  local DRYRUN=0

  if [[ "$1" == "-n" ]]; then
    DRYRUN=1
    shift
  fi

  if [[ $# -ne 2 ]]; then
    echo "Usage: persist_device [-n] /dev/DEVICE persistent_name" >&2
    return 1
  fi

  local DEVICE="$1"
  local NAME="$2"
  local RULE="/etc/udev/rules.d/99-${NAME}.rules"

  if [[ $EUID -ne 0 ]]; then
    echo "Must be run as root" >&2
    return 1
  fi

  if [[ ! -e "$DEVICE" ]]; then
    echo "Device does not exist: $DEVICE" >&2
    return 1
  fi

  local INFO
  INFO="$(udevadm info --query=property --name="$DEVICE")"

  getprop() {
    sed -n "s/^$1=//p" <<< "$INFO" | head -n 1
  }

  local SUBSYSTEM
  SUBSYSTEM="$(udevadm info --query=all --name="$DEVICE" | sed -n 's/^E: SUBSYSTEM=//p')"

  local ID_SERIAL ID_WWN DEVPATH MATCH

  ID_SERIAL="$(getprop ID_SERIAL)"
  ID_WWN="$(getprop ID_WWN)"
  DEVPATH="$(getprop DEVPATH)"

  if [[ -n "$ID_SERIAL" ]]; then
    MATCH="ENV{ID_SERIAL}==\"$ID_SERIAL\""
  elif [[ -n "$ID_WWN" ]]; then
    MATCH="ENV{ID_WWN}==\"$ID_WWN\""
  elif [[ -n "$DEVPATH" ]]; then
    MATCH="ENV{DEVPATH}==\"$DEVPATH\""
  else
    echo "No stable identifier found for $DEVICE" >&2
    return 1
  fi

  local RULE_LINE
  RULE_LINE="SUBSYSTEM==\"$SUBSYSTEM\", $MATCH, SYMLINK+=\"$NAME\""

  echo "Device:     $DEVICE"
  echo "Subsystem:  $SUBSYSTEM"
  echo "Rule file:  $RULE"
  echo "Symlink:    /dev/$NAME"
  echo
  echo "$RULE_LINE"
  echo

  if [[ $DRYRUN -eq 1 ]]; then
    echo "[dry-run] Rule not written"
    return 0
  fi

  echo "$RULE_LINE" > "$RULE" || return 1
  chmod 644 "$RULE"

  echo "Reloading udev rules..."
  udevadm control --reload-rules
  udevadm trigger

  echo "Done."
  echo "Persistent device available at /dev/$NAME"
}
