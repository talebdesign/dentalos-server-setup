# DentalOS Server Setup — client access sheet. SOURCED.
# access_sheet <app-id>: a printable document (Markdown + HTML) for the clinic: how to install Tailscale, how a
# device is enrolled (invitation by the clinic's tailnet administrator — never the server's auth key), the final
# HTTPS address, the LAN fallback address, per-OS instructions, local certificate, revocation. NO password, NO
# key, NO secret: it may be printed and handed over. Written to /var/log/dentalos-server/reports/ (600).

# shellcheck shell=bash
access_sheet_md() {
  local pub lanip lanport url_lan
  pub=$(dss_app_public_url); lanip=${R_BIND_ADDRESSES%%,*}; [ -n "$lanip" ] || lanip=$(dss_lan_ip)
  lanport=""; local e; for e in ${R_EXPOSE//,/ }; do [[ "$e" =~ ^([0-9]+)/tcp(:.*lan.*)?$ ]] && { lanport=$((R_PORT_BASE + BASH_REMATCH[1])); break; }; done
  [ -n "$lanport" ] && [ -n "$lanip" ] && url_lan="https://$lanip:$lanport"
  # Defaults computed OUTSIDE the here-document: bash 5.2 (Ubuntu 24.04) refuses an apostrophe inside ${v:-…} there.
  local name=${R_APP_DESCRIPTION:-$R_APP_ID} svc=${R_TAILSCALE_SERVICE:--}
  local pub_cell=$pub lan_cell=$url_lan pub_link=$pub lan_link=$url_lan
  [ -n "$pub_cell" ] || pub_cell="« https://<service>.<tailnet>.ts.net » — à compléter après approbation du service"
  [ -n "$lan_cell" ] || lan_cell="sans objet (application non exposée sur le réseau local)"
  [ -n "$pub_link" ] || pub_link="l'adresse principale"
  [ -n "$lan_link" ] || lan_link="(sans objet)"
  cat <<EOF
# Accès à $name — fiche de livraison

Cabinet : ______________________________  Date : $(date +%d/%m/%Y)  Technicien : ____________________

> Ce document ne contient **aucun mot de passe ni aucune clé**. L'application n'est **pas publique** : elle n'est
> joignable que depuis un appareil **autorisé** et connecté au réseau du cabinet (sur place ou via Tailscale).

## 1. Adresses

| Usage | Adresse |
|---|---|
| **Adresse principale** (HTTPS, partout, appareil autorisé + Tailscale connecté) | $pub_cell |
| **Adresse de secours au cabinet** (réseau local, sans Internet) | $lan_cell |

## 2. Installer Tailscale (une fois par appareil)

Lien officiel unique : **https://tailscale.com/download** (ne jamais installer depuis un autre site).

| Appareil | Procédure |
|---|---|
| Windows 10/11 | Télécharger « Tailscale for Windows », installer, cliquer l'icône Tailscale → *Log in*. |
| macOS | App Store : « Tailscale », ouvrir, *Log in*, autoriser la configuration VPN. |
| iPhone / iPad | App Store : « Tailscale », ouvrir, *Log in*, autoriser le VPN. |
| Android | Play Store : « Tailscale », ouvrir, *Log in*, autoriser le VPN. |

## 3. Autoriser l'appareil (enrôlement)

1. L'**administrateur du réseau du cabinet** envoie une **invitation** à l'adresse e-mail de la personne (console
   Tailscale du cabinet → *Users* → *Invite*), ou approuve l'appareil après sa première connexion.
2. La personne se connecte dans l'application Tailscale **avec le compte invité** ; l'appareil apparaît dans la
   console, l'administrateur l'**approuve**.
3. Seuls les utilisateurs et appareils du cabinet ont accès ; aucun autre cabinet n'est joignable.

> Une invitation n'est **pas** une clé d'enrôlement de serveur et n'est **pas** l'adresse de l'application.
> Aucune clé d'authentification permanente n'est jamais communiquée au client.

## 4. Se connecter à l'application

1. Vérifier que Tailscale est **connecté** (icône active).
2. Ouvrir **$pub_link** dans le navigateur (Chrome, Edge, Safari), l'ajouter aux favoris.
3. Au cabinet, si Internet est coupé : utiliser l'adresse de secours **$lan_link**.

## 5. Certificat local (adresse de secours seulement)

L'adresse principale utilise un certificat reconnu automatiquement. L'adresse de secours (réseau local) utilise
l'autorité du cabinet : sur chaque poste Windows du cabinet, le technicien installe **une fois** le certificat
**public** \`dentalos-local-root.crt\` (outil \`install-dentalos-ca.cmd\`, clic droit → *Exécuter en tant
qu'administrateur*). macOS : Trousseau → importer → *Toujours approuver*. iPhone/Android : profil/certificat
d'autorité installé par le technicien. Ne jamais accepter un avertissement de certificat sur une autre adresse.

## 6. Retirer un accès (départ d'un collaborateur, appareil perdu)

1. Console Tailscale du cabinet → *Machines* → l'appareil → **Remove** (immédiat), ou *Users* → **Suspend / Remove**.
2. Dans l'application : désactiver le compte de la personne.
3. Appareil perdu : prévenir le technicien ; aucune donnée n'est stockée sur l'appareil par l'application.

## 7. Assistance

Technicien : ______________________________  Téléphone : ____________________

Référence technique (pour le technicien) : application \`$R_APP_ID\`, service Tailscale \`$svc\`,
serveur \`$(hostname 2>/dev/null)\`, fiche générée par DentalOS Server Setup $DSS_VERSION le $(dss_now).
EOF
}

access_sheet() {
  dss_reg_load "$1" || usage_die "application inconnue : $1"
  local d stamp md html; d=$(dss_path "$DSS_LOGDIR/reports"); stamp=$(dss_stamp)
  (umask 077; mkdir -p "$d")
  md="$d/acces-$1-$stamp.md"; html="$d/acces-$1-$stamp.html"
  (umask 077; access_sheet_md > "$md")
  (umask 077; {
    printf '<!doctype html><html lang="fr"><head><meta charset="utf-8"><title>Accès %s</title>' "$1"
    printf '<style>body{font:14px/1.5 system-ui,sans-serif;max-width:46rem;margin:2rem auto;padding:0 1rem;color:#111;background:#fff}'
    printf 'table{border-collapse:collapse;width:100%%}td,th{border:1px solid #999;padding:.3rem .5rem;text-align:left}'
    printf 'blockquote{border-left:4px solid #888;margin:0;padding:.2rem .8rem;background:#f4f4f4}code{background:#eee;padding:0 .2rem}'
    printf '@media print{body{margin:0}}</style></head><body>\n'
    access_sheet_md | awk '
      function esc(s) { gsub(/&/, "\\&amp;", s); gsub(/</, "\\&lt;", s); gsub(/>/, "\\&gt;", s); return s }
      function inl(s) { s = esc(s); while (match(s, /\*\*[^*]+\*\*/)) s = substr(s, 1, RSTART - 1) "<b>" substr(s, RSTART + 2, RLENGTH - 4) "</b>" substr(s, RSTART + RLENGTH)
        while (match(s, /`[^`]+`/)) s = substr(s, 1, RSTART - 1) "<code>" substr(s, RSTART + 1, RLENGTH - 2) "</code>" substr(s, RSTART + RLENGTH)
        gsub(/\\/, "", s); return s }
      /^# / { print "<h1>" inl(substr($0, 3)) "</h1>"; next }
      /^## / { if (intable) { print "</table>"; intable = 0 } print "<h2>" inl(substr($0, 4)) "</h2>"; next }
      /^\|---/ { next }
      /^\|/ { if (!intable) { print "<table>"; intable = 1 } n = split($0, c, "|"); printf "<tr>"; for (i = 2; i < n; i++) printf "<td>%s</td>", inl(c[i]); print "</tr>"; next }
      /^> / { print "<blockquote>" inl(substr($0, 3)) "</blockquote>"; next }
      /^[0-9]+\. / { print "<p>" inl($0) "</p>"; next }
      /^$/ { if (intable) { print "</table>"; intable = 0 } next }
      { print "<p>" inl($0) "</p>" }
      END { if (intable) print "</table>" }'
    printf '</body></html>\n'; } > "$html")
  say "fiche d'accès : $DSS_LOGDIR/reports/$(basename "$md") et .html (imprimable ; aucun secret)"
  if [ -n "$R_TAILSCALE_SERVICE" ]; then echo; echo "Commandes pour l'administrateur (non exécutées) :"; dss_ts_serve_commands | sed 's/^/  /'; fi
}
