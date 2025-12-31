  persist_device() {
  local MODE="add"
  local DRYRUN=0
  local OVERRIDE=0

  while [[ "$1" == -* ]]; do
    case "$1" in
      --list) MODE="list" ;;
      --remove) MODE="remove" ;;
      --override) OVERRIDE=1 ;;
      -n|--dry-run) DRYRUN=1 ;;
      *)
        echo "Unknown option: $1" >&2
        return 1
        ;;
    esac
    shift
  done

  if [[ $EUID -ne 0 ]]; then
    echo "Must be run as root" >&2
    return 1
  fi

  if [[ "$MODE" != "list" && "$MODE" != "remove" && $# -ne 2 ]]; then
    echo "Usage:"
    echo "  persist_device /dev/DEVICE name"
    echo "  persist_device --list /dev/DEVICE"
    echo "  persist_device --remove /dev/DEVICE name"
    echo "Options:"
    echo "  --override   Replace existing rule"
    echo "  -n|--dry-run Show actions only"
    return 1
  fi

  local DEVICE="$1"
  local NAME="${2:-}"
  local RULE="/etc/udev/rules.d/99-${NAME}.rules"

  [[ -e "$DEVICE" ]] || { echo "Device not found: $DEVICE"; return 1; }

  local INFO
  INFO="$(udevadm info --query=property --name="$DEVICE")"

  prop() { sed -n "s/^$1=//p" <<< "$INFO" | head -n 1; }

  local SUBSYSTEM ID_SERIAL ID_WWN ID_PATH DEVPATH MATCH

  SUBSYSTEM="$(udevadm info --query=all --name="$DEVICE" | sed -n 's/^E: SUBSYSTEM=//p')"
  ID_SERIAL="$(prop ID_SERIAL)"
  ID_WWN="$(prop ID_WWN)"
  ID_PATH="$(prop ID_PATH)"
  DEVPATH="$(prop DEVPATH)"

  local IDS=("$ID_SERIAL" "$ID_WWN" "$ID_PATH" "$DEVPATH")

  ### --list
  if [[ "$MODE" == "list" ]]; then
    echo "Searching for existing udev rules for $DEVICE:"
    for id in "${IDS[@]}"; do
      [[ -z "$id" ]] && continue
      grep -R "$id" /etc/udev/rules.d /lib/udev/rules.d 2>/dev/null
    done
    return 0
  fi

  ### --remove
  if [[ "$MODE" == "remove" ]]; then
    [[ -f "$RULE" ]] || { echo "No rule found: $RULE"; return 1; }
    if [[ $DRYRUN -eq 1 ]]; then
      echo "[dry-run] Would remove $RULE"
      return 0
    fi
    rm -f "$RULE"
    udevadm control --reload-rules
    udevadm trigger
    echo "Removed rule and reloaded udev"
    return 0
  fi

  ### Add rule
  if [[ -e "/dev/$NAME" && $OVERRIDE -ne 1 ]]; then
    echo "ERROR: /dev/$NAME already exists (use --override)" >&2
    return 1
  fi

  for id in "${IDS[@]}"; do
    [[ -z "$id" ]] && continue
    if grep -R --quiet "$id" /etc/udev/rules.d /lib/udev/rules.d; then
      echo "ERROR: Existing udev rule already matches this device" >&2
      echo "Use --list to inspect or --override to replace" >&2
      return 1
    fi
  done

  if [[ -n "$ID_SERIAL" ]]; then
    MATCH="ENV{ID_SERIAL}==\"$ID_SERIAL\""
  elif [[ -n "$ID_WWN" ]]; then
    MATCH="ENV{ID_WWN}==\"$ID_WWN\""
  elif [[ -n "$ID_PATH" ]]; then
    MATCH="ENV{ID_PATH}==\"$ID_PATH\""
  else
    MATCH="ENV{DEVPATH}==\"$DEVPATH\""
  fi

  local RULE_LINE="SUBSYSTEM==\"$SUBSYSTEM\", $MATCH, SYMLINK+=\"$NAME\""

  echo "Creating udev rule:"
  echo "$RULE_LINE"
  echo "→ $RULE"
  echo

  if [[ $DRYRUN -eq 1 ]]; then
    echo "[dry-run] Rule not written"
    return 0
  fi

  [[ $OVERRIDE -eq 1 ]] && rm -f "$RULE"

  echo "$RULE_LINE" > "$RULE"
  chmod 644 "$RULE"

  udevadm control --reload-rules
  udevadm trigger

  echo "Done. Persistent device: /dev/$NAME"
}

