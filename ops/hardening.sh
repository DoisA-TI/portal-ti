#!/usr/bin/env bash
# Manutenção de segurança/operação da VM do Portal TI (10.0.0.8).
# Rode NA VM, uma vez:  sudo bash /home/ti/apps/portal-ti/ops/hardening.sh
#
# O que faz (idempotente onde possível):
#   0. Backup do banco e dos .env em /home/ti/backups/hardening-<data>/
#   1. Troca a senha do usuário do Postgres (itam_user) por uma aleatória forte
#      e atualiza backend/.env (DATABASE_URL) + .env da raiz (POSTGRES_PASSWORD)
#   2. Recria o container itam-postgres escutando só em 127.0.0.1:5432
#      (mesmo volume portal-ti_itam_pgdata — os dados são preservados)
#   3. Reinicia o backend e valida que ele fala com o banco
#   4. Aplica o nginx do repo (35m de upload, timeout de 180s p/ OCR)
#   5. Dá ao usuário ti leitura de logs (grupos adm/systemd-journal) e sudo
#      SEM senha apenas para reiniciar os serviços do portal e o nginx
#
# Indisponibilidade esperada: ~10-20 segundos (passos 2 e 3).
set -euo pipefail

[[ $EUID -eq 0 ]] || { echo "Rode com sudo."; exit 1; }

REPO=/home/ti/apps/portal-ti
APP_USER=ti
STAMP=$(date +%F_%H%M%S)
BKP=/home/$APP_USER/backups/hardening-$STAMP
DB_USER=itam_user
DB_NAME=itam_db

cd "$REPO"

echo "==> 0. backup em $BKP"
install -d -o "$APP_USER" -g "$APP_USER" -m 700 "$BKP"
docker exec itam-postgres pg_dump -U "$DB_USER" -d "$DB_NAME" | gzip > "$BKP/itam_db.sql.gz"
cp -a backend/.env "$BKP/backend.env"
[[ -f .env ]] && cp -a .env "$BKP/root.env"
cp -a /etc/nginx/sites-available/portal-ti "$BKP/nginx-portal-ti.conf" 2>/dev/null \
  || cp -aL /etc/nginx/sites-enabled/portal-ti "$BKP/nginx-portal-ti.conf"
chown -R "$APP_USER:$APP_USER" "$BKP"; chmod 600 "$BKP"/*
[[ -s "$BKP/itam_db.sql.gz" ]] || { echo "Dump vazio — abortando."; exit 1; }
echo "    dump: $(du -h "$BKP/itam_db.sql.gz" | cut -f1)"

echo "==> 1. nova senha do banco"
NEWPASS=$(openssl rand -hex 24)   # só [0-9a-f]: seguro em URL e em sed
docker exec -i itam-postgres psql -v ON_ERROR_STOP=1 -U "$DB_USER" -d "$DB_NAME" \
  -c "ALTER USER $DB_USER WITH PASSWORD '$NEWPASS';" >/dev/null
sed -i -E "s#^(DATABASE_URL=\"?postgresql://$DB_USER:)[^@]*@#\1$NEWPASS@#" backend/.env
grep -q "$NEWPASS" backend/.env || { echo "Falha ao atualizar backend/.env — restaure de $BKP"; exit 1; }
printf 'POSTGRES_PASSWORD=%s\n' "$NEWPASS" > .env
chown "$APP_USER:$APP_USER" .env backend/.env; chmod 600 .env backend/.env

echo "==> 2. recria Postgres só em localhost"
docker compose -p portal-ti up -d --force-recreate postgres
for i in $(seq 1 30); do
  docker exec itam-postgres pg_isready -U "$DB_USER" -d "$DB_NAME" >/dev/null 2>&1 && break; sleep 1
done
docker port itam-postgres

echo "==> 3. reinicia backend e valida"
systemctl restart portal-backend.service
sleep 5
CODE=$(curl -s -o /dev/null -w '%{http_code}' -X POST http://localhost:3333/api/auth/login \
  -H 'Content-Type: application/json' -d '{"email":"healthcheck@invalid.local","password":"xxxxxxxx"}')
echo "    login inválido -> HTTP $CODE (esperado 401)"
[[ "$CODE" == "401" ]] || { echo "Backend não está falando com o banco! Veja: journalctl -u portal-backend -n 50"; exit 1; }

echo "==> 4. nginx do repo"
install -m 644 "$REPO/ops/vm-snapshot/nginx/portal-ti.conf" /etc/nginx/sites-available/portal-ti
[[ -L /etc/nginx/sites-enabled/portal-ti ]] || ln -sfn /etc/nginx/sites-available/portal-ti /etc/nginx/sites-enabled/portal-ti
if nginx -t; then systemctl reload nginx; else
  echo "nginx -t falhou — restaurando"; install -m 644 "$BKP/nginx-portal-ti.conf" /etc/nginx/sites-available/portal-ti; nginx -t && systemctl reload nginx; exit 1
fi

echo "==> 5. acesso a logs e sudo restrito para $APP_USER"
usermod -aG adm,systemd-journal "$APP_USER"
SUDOERS=/etc/sudoers.d/portal-ti
cat > "$SUDOERS.tmp" <<EOF
# Gerado por ops/hardening.sh — operação do Portal TI sem senha (só estes comandos)
$APP_USER ALL=(root) NOPASSWD: /usr/bin/systemctl restart portal-backend.service, \\
  /usr/bin/systemctl restart portal-frontend.service, \\
  /usr/bin/systemctl reload nginx, /usr/sbin/nginx -t
EOF
chmod 440 "$SUDOERS.tmp"
visudo -cf "$SUDOERS.tmp" && mv "$SUDOERS.tmp" "$SUDOERS"

echo
echo "==> OK. Backup em $BKP (contém a senha antiga e o dump; guarde ou apague depois)."
echo "    Banco escutando em: $(docker port itam-postgres | tr '\n' ' ')"
