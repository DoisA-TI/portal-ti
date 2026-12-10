#!/usr/bin/env bash
# Liga HTTPS no Portal TI (https://portalti.doisa.com) na VM 10.0.0.8.
# Pré-requisito: ops/set-cpanel-token.sh já rodado (/root/.secrets/cpanel.env).
# Rode NA VM:  sudo bash /home/ti/apps/portal-ti/ops/enable-https.sh
#
# Passos:
#   0. Backup de nginx e .env em /home/ti/backups/https-<data>/
#   1. Instala acme.sh (pacote do Debian)
#   2. Emite certificado Let's Encrypt via DNS-01 (TXT temporário no cPanel)
#   3. Agenda renovação automática (acme-renew.timer, diário)
#   4. Aplica nginx com HTTPS e redirecionamento HTTP -> HTTPS
#   5. Troca as URLs para https em backend/.env e frontend/.env.local
#   6. Recompila o frontend e reinicia backend + frontend
#   7. Valida
#
# Indisponibilidade: ~1-3 min no passo 6 (build do frontend).
# Usuários precisam fazer login de novo uma vez (o token fica por endereço).
set -euo pipefail
[[ $EUID -eq 0 ]] || { echo "Rode com sudo."; exit 1; }

DOMAIN=portalti.doisa.com
REPO=/home/ti/apps/portal-ti
APP_USER=ti
CRED=/root/.secrets/cpanel.env
SSL_DIR=/etc/nginx/ssl/$DOMAIN
ACME_HOME=/root/.acme.sh
# O acme.sh recusa rodar quando detecta sudo (wiki "sudo"); aqui já somos root
# de verdade, então chamamos sem as variáveis SUDO_* do ambiente.
ACME() { env -u SUDO_COMMAND -u SUDO_USER -u SUDO_UID -u SUDO_GID \
  /usr/bin/acme.sh --home "$ACME_HOME" --config-home "$ACME_HOME" "$@"; }
BKP=/home/$APP_USER/backups/https-$(date +%F_%H%M%S)
NGINX_SITE=/etc/nginx/sites-available/portal-ti

[[ -f "$CRED" ]] || { echo "Falta $CRED — rode antes ops/set-cpanel-token.sh"; exit 1; }
cd "$REPO"

echo "==> 0. backup em $BKP"
install -d -o "$APP_USER" -g "$APP_USER" -m 700 "$BKP"
cp -aL /etc/nginx/sites-enabled/portal-ti "$BKP/nginx-portal-ti.conf"
cp -a backend/.env "$BKP/backend.env"
cp -a frontend/.env.local "$BKP/frontend.env.local"
chown -R "$APP_USER:$APP_USER" "$BKP"; chmod 600 "$BKP"/*

echo "==> 1. acme.sh"
command -v acme.sh >/dev/null || { apt-get update -qq && apt-get install -y -qq acme.sh; }

echo "==> 2. certificado Let's Encrypt via DNS (pode levar 1-3 min)"
# shellcheck disable=SC1090
source "$CRED"
install -d -m 700 "$ACME_HOME"
ACME --set-default-ca --server letsencrypt >/dev/null
set +e
ACME --issue --dns dns_cpanel -d "$DOMAIN" --keylength ec-256
RC=$?
set -e
# 0 = emitido; 2 = já existe e ainda não precisa renovar
[[ $RC -eq 0 || $RC -eq 2 ]] || { echo "Falha ao emitir o certificado (código $RC). Nada foi alterado no nginx."; exit 1; }
install -d -m 750 "$SSL_DIR"
ACME --install-cert -d "$DOMAIN" --ecc \
  --key-file "$SSL_DIR/key.pem" --fullchain-file "$SSL_DIR/fullchain.pem" \
  --reloadcmd "systemctl reload nginx"
chmod 600 "$SSL_DIR/key.pem"

echo "==> 3. renovação automática (systemd timer)"
cat > /etc/systemd/system/acme-renew.service <<EOF
[Unit]
Description=Renovação de certificados (acme.sh) do Portal TI
After=network-online.target
Wants=network-online.target

[Service]
Type=oneshot
ExecStart=/usr/bin/acme.sh --cron --home $ACME_HOME --config-home $ACME_HOME
EOF
cat > /etc/systemd/system/acme-renew.timer <<'EOF'
[Unit]
Description=Verifica diariamente a renovação do certificado do Portal TI

[Timer]
OnCalendar=*-*-* 03:30
RandomizedDelaySec=30min
Persistent=true

[Install]
WantedBy=timers.target
EOF
systemctl daemon-reload
systemctl enable --now acme-renew.timer

echo "==> 4. nginx com HTTPS"
install -m 644 "$REPO/ops/vm-snapshot/nginx/portal-ti.conf" "$NGINX_SITE"
ln -sfn "$NGINX_SITE" /etc/nginx/sites-enabled/portal-ti
if nginx -t; then systemctl reload nginx; else
  echo "nginx -t falhou — restaurando a config anterior"
  install -m 644 "$BKP/nginx-portal-ti.conf" "$NGINX_SITE"; nginx -t && systemctl reload nginx; exit 1
fi

echo "==> 5. URLs para https"
sed -i -E "s#^CORS_ORIGIN=.*#CORS_ORIGIN=\"https://$DOMAIN\"#" backend/.env
sed -i -E "s#^NEXT_PUBLIC_API_URL=.*#NEXT_PUBLIC_API_URL=\"https://$DOMAIN\"#" frontend/.env.local
grep -E '^CORS_ORIGIN' backend/.env; grep -E '^NEXT_PUBLIC_API_URL' frontend/.env.local

echo "==> 6. build do frontend (o NEXT_PUBLIC_* entra no build) e restart"
systemctl stop portal-frontend.service
if ! sudo -u "$APP_USER" bash -lc "cd '$REPO/frontend' && rm -rf .next && npm run build"; then
  echo "Build falhou — voltando o .env.local anterior e recompilando"
  install -o "$APP_USER" -g "$APP_USER" -m 600 "$BKP/frontend.env.local" frontend/.env.local
  sudo -u "$APP_USER" bash -lc "cd '$REPO/frontend' && rm -rf .next && npm run build"
  systemctl start portal-frontend.service; exit 1
fi
systemctl restart portal-backend.service
systemctl start portal-frontend.service
sleep 6

echo "==> 7. validação"
R="--resolve $DOMAIN:443:127.0.0.1 --resolve $DOMAIN:80:127.0.0.1"
curl -s -o /dev/null $R -w 'http  /login          -> %{http_code} %{redirect_url}\n' "http://$DOMAIN/login"
curl -s -o /dev/null $R -w 'https /login          -> %{http_code}\n' "https://$DOMAIN/login"
curl -s -o /dev/null $R -w 'https /api/auth/login -> %{http_code} (esperado 401)\n' -X POST \
  -H 'Content-Type: application/json' -d '{"email":"healthcheck@invalid.local","password":"xxxxxxxx"}' \
  "https://$DOMAIN/api/auth/login"
echo | openssl s_client -connect 127.0.0.1:443 -servername "$DOMAIN" 2>/dev/null | openssl x509 -noout -issuer -enddate
systemctl list-timers acme-renew.timer --no-pager | head -2
echo "==> OK. Acesse https://$DOMAIN (faça login de novo). Backup em $BKP"
