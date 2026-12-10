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
echo "Servidor: o nome que aparece na barra do navegador no cPanel (ex.: mail.doisa.com),"
echo "sem https://, sem :2083 e sem /cpanel."
echo
read -rp  "Servidor do cPanel [mail.doisa.com]: " HOST
HOST=${HOST:-mail.doisa.com}
HOST=${HOST#https://}; HOST=${HOST#http://}; HOST=${HOST%%/*}; HOST=${HOST%%:*}

for TENT in 1 2 3; do
  echo
  echo "--- tentativa $TENT de 3"
  read -rp  "Usuário do cPanel (o 'Usuário atual' em Informações gerais): " CPUSER
  read -rsp "Token da API (não aparece ao digitar; cole e tecle Enter): " TOKEN; echo
  CPUSER=$(tr -d '[:space:]' <<<"$CPUSER")
  TOKEN=$(tr -d '[:space:]' <<<"$TOKEN")
  [[ -n "$CPUSER" && -n "$TOKEN" ]] || { echo "Usuário ou token vazio."; continue; }
  # Mostra só tamanho e últimos 4 caracteres, para conferir com o que foi copiado.
  echo "    token recebido: ${#TOKEN} caracteres, termina em ...${TOKEN: -4}  (token de cPanel costuma ter 32)"

  echo "==> testando API do cPanel em https://$HOST:2083 ..."
  RESP=$(curl -s --max-time 20 -H "Authorization: cpanel $CPUSER:$TOKEN" \
    "https://$HOST:2083/execute/DNS/parse_zone?zone=$ZONE" || true)
  if grep -q '"status":1' <<<"$RESP"; then
    install -d -m 700 /root/.secrets
    umask 077
    cat > "$OUT" <<EOF
# Usado pelo acme.sh (dns_cpanel). Gerado por ops/set-cpanel-token.sh em $(date +%F).
export cPanel_Username='$CPUSER'
export cPanel_Apitoken='$TOKEN'
export cPanel_Hostname='https://$HOST:2083'
EOF
    chmod 600 "$OUT"
    echo "    OK: token válido e com acesso à zona $ZONE"
    echo "==> salvo em $OUT (somente root)."
    exit 0
  fi
  if grep -q '"status":0' <<<"$RESP"; then
    echo "    Autenticou, mas a API recusou a zona $ZONE:"; head -c 400 <<<"$RESP"; echo
  else
    echo "    cPanel recusou: ${RESP:0:200}"
    # Diagnóstico: o token pode ter sido criado no WHM (porta 2087), não no cPanel.
    W=$(curl -s --max-time 15 -o /dev/null -w '%{http_code}' -H "Authorization: whm $CPUSER:$TOKEN" \
      "https://$HOST:2087/json-api/version?api.version=1" || true)
    if [[ "$W" == "200" ]]; then
      echo "    >> Esse token é do WHM, não do cPanel. Crie o token dentro do cPanel"
      echo "       (Segurança > Manage API Tokens) e tente de novo."
    else
      echo "    >> Confira: usuário exatamente igual ao 'Usuário atual' do cPanel, e o token"
      echo "       copiado por inteiro (se perdeu o token, revogue e crie outro no cPanel)."
    fi
  fi
done
echo; echo "Não gravei nada."; exit 1
