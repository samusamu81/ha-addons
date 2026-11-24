#!/bin/sh
# FakeNUT: avvio.
# - fakenut.py: server NUT sulla porta 3493 (qualsiasi nome di UPS, risposta per IP
#   dai file /share/fakenut/<nome>.sol) e un interruttore MQTT per ogni dispositivo.
# - "ups-vero": l'UPS in USB, solo se real_ups e' attivo. upsd standard sulla
#   porta 3494 per HA: i client di FakeNUT non lo vedono. Lettura libera; con
#   real_ups_user un utente puo' mandare shutdown.return, shutdown.stop e i
#   comandi del cicalino (mai load.off ne' shutdown.stayoff).
set -e

OPTS=/data/options.json
REAL_UPS=$(jq -r '.real_ups' "$OPTS")

if [ "$REAL_UPS" = "true" ]; then
  mkdir -p /var/run/nut /run/nut
  chmod 0770 /var/run/nut /run/nut
  echo "MODE=netserver" > /etc/nut/nut.conf

  # offdelay: secondi tra shutdown.return e lo spegnimento dell'uscita (il tempo
  # che ha HA per spegnersi). Per usbhid-ups ondelay deve essere maggiore.
  OFFDELAY=$(jq -r '.real_ups_offdelay // 120' "$OPTS")
  ONDELAY=$((OFFDELAY + 30))
  cat > /etc/nut/ups.conf <<EOF
maxretry = 3

[ups-vero]
  driver = $(jq -r '.real_ups_driver' "$OPTS")
  port = $(jq -r '.real_ups_port' "$OPTS")
  offdelay = $OFFDELAY
  ondelay = $ONDELAY
  desc = "UPS vero in USB"
EOF
  echo "LISTEN 0.0.0.0 3494" > /etc/nut/upsd.conf

  # Utente per i comandi (facoltativo). Senza, la 3494 resta in sola lettura.
  : > /etc/nut/upsd.users
  UPS_USER=$(jq -r '.real_ups_user // ""' "$OPTS")
  UPS_PASS=$(jq -r '.real_ups_password // ""' "$OPTS")
  if [ -n "$UPS_USER" ]; then
    PASS_OK=yes
    [ -n "$UPS_PASS" ] || PASS_OK=no
    case "$UPS_PASS" in
      *'"'*|*'\'*) PASS_OK=no ;;
    esac
    [ "$(printf '%s' "$UPS_PASS" | wc -l)" -eq 0 ] || PASS_OK=no
    if [ "$PASS_OK" = "yes" ]; then
      {
        printf '[%s]\n' "$UPS_USER"
        printf '  password = "%s"\n' "$UPS_PASS"
        printf '  instcmds = shutdown.return shutdown.stop beeper.enable beeper.disable beeper.mute\n'
      } > /etc/nut/upsd.users
      echo "[fakenut] UPS vero: utente $UPS_USER per i comandi (shutdown.return, shutdown.stop, cicalino)"
    else
      echo "[fakenut] ATTENZIONE: password di real_ups_user vuota o con virgolette, barre rovesciate o a capo: nessun utente per i comandi"
    fi
  fi
  chmod 0640 /etc/nut/ups.conf /etc/nut/upsd.conf /etc/nut/upsd.users
  echo "[fakenut] UPS vero: offdelay $OFFDELAY s, ondelay $ONDELAY s"

  if upsdrvctl -u root start ups-vero; then
    upsd -u root
    echo "[fakenut] UPS vero su porta 3494"
  else
    echo "[fakenut] ATTENZIONE: UPS vero non avviato, controllare driver e cavo"
  fi
fi

exec python3 -u /fakenut.py
