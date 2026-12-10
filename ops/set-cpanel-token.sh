#!/usr/bin/env bash
# Grava, NA VM, as credenciais da API do cPanel (Hospeda Interativa) usadas pelo
# acme.sh para emitir/renovar o certificado HTTPS de portalti.doisa.com via DNS-01.
# Rode:  ssh -t portalti-vm "sudo bash /home/ti/apps/portal-ti/ops/set-cpanel-token.sh"
#
# O token é digitado escondido, testado contra a API e salvo em
# /root/.secrets/cpanel.env (só root lê). Nunca vai para o repositório.
set -euo pipefail
[[ $EUID -eq 0 ]] || { echo "Rode com sudo."; exit 1; }

ZONE=doisa.com
OUT=/root/.secrets/cpanel.env

echo "Credenciais da API do cPanel para a zona $ZONE"
echo "(o endereço do cPanel é o que aparece na barra do navegador quando você está logado,"
echo " ex.: https://servidor.hospedainterativa.com.br:2083 — informe só o nome do servidor)"
echo
read -rp  "Servidor do cPanel (sem https:// e sem :2083): " HOST
read -rp  "Usuário do cPanel: " CPUSER
read -rsp "Token da API (não aparece ao digitar): " TOKEN; echo
HOST=${HOST#https://}; HOST=${HOST%%/*}; HOST=${HOST%%:*}
[[ -n "$HOST" && -n "$CPUSER" && -n "$TOKEN" ]] || { echo "Faltou preencher algum campo."; exit 1; }

echo "==> testando a API em https://$HOST:2083 ..."
RESP=$(curl -s --max-time 20 -H "Authorization: cpanel $CPUSER:$TOKEN" \
  "https://$HOST:2083/execute/DNS/parse_zone?zone=$ZONE" || true)
if [[ -z "$RESP" ]]; then
  echo "Sem resposta de $HOST:2083 — a VM tem saída para a internet nessa porta?"; exit 1
elif grep -q '"status":1' <<<"$RESP"; then
  echo "    OK: token válido e com acesso à zona $ZONE"
else
  echo "    Falhou. Resposta da API (resumo):"; head -c 400 <<<"$RESP"; echo; exit 1
fi

install -d -m 700 /root/.secrets
umask 077
cat > "$OUT" <<EOF
# Usado pelo acme.sh (dns_cpanel). Gerado por ops/set-cpanel-token.sh em $(date +%F).
export cPanel_Username='$CPUSER'
export cPanel_Apitoken='$TOKEN'
export cPanel_Hostname='https://$HOST:2083'
EOF
chmod 600 "$OUT"
echo "==> salvo em $OUT (somente root)."
