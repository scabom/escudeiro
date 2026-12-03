#!/bin/bash
# Confere o backup — a "segunda ronda".
#
# O backup.sh já confere a si mesmo (contagem no destino + aviso de falha). Isto é OUTRO
# par de olhos, que roda separado (uns 40 minutos depois) e não confia no que o backup disse de si:
#   1. O backup rodou hoje, e INTEIRO? (a referência local tem a data de hoje; ela só é gravada
#      depois de todas as cópias darem certo)
#   2. O que ele disse que subiu, subiu mesmo? (a marca lida DE VOLTA do destino é igual à local)
# Se algo não bate, avisa no Telegram. Se está tudo certo, só anota no log (silêncio = ok).
#
# A marca é um arquivinho sem dado nenhum (data e hora do backup), gerada pelo backup.sh FORA da
# pasta do agente ($LOGS/backup-referencia.txt) e enviada para <destino>/marca/<pasta>.txt.
#
# Uso:  bash ferramentas/confere-backup.sh
# Teste do aviso (não mexe em nada): CONFERE_TESTE_DESTINO="remote-que-nao-existe:x" bash ferramentas/confere-backup.sh
#
# Código de saída: "a conferência rodou", "o backup está saudável" e "o aviso
# chegou" são perguntas diferentes, e o rotina-vigiada.sh só vê o código:
#   0  conferência feita e backup saudável (ou backup desligado)
#   3  achei problema no backup e o aviso CHEGOU ao dono
#   4  achei problema no backup e o aviso NÃO chegou

. "$(dirname "$0")/comum.sh"
# Na rotina INSTALADA (ESCUDEIRO_CONF), só vale o rclone validado pelo instalador: nada de procurar
# no PATH (que tem pastas que o instalador não conferiu arquivo por arquivo).
if [ -n "${ESCUDEIRO_CONF:-}" ]; then RCLONE="${RCLONE:-/rclone-nao-configurado}"
else RCLONE="${RCLONE:-$(command -v rclone || echo "$HOME/.local/bin/rclone")}"; fi
TESTE=""
if [ -n "$CONFERE_TESTE_DESTINO" ]; then BACKUP_DESTINO="$CONFERE_TESTE_DESTINO"; TESTE="[TESTE] "; fi
[ -n "$BACKUP_DESTINO" ] || { echo "backup desligado: nada a conferir"; exit 0; }
REFERENCIA="$LOGS/backup-referencia.txt"   # gravada pelo backup.sh, fora da pasta do agente quando instalado
REMOTO_MARCA="$BACKUP_DESTINO/marca/$(basename "$PASTA").txt"   # gravada pelo backup.sh, fora do sync da pasta do agente
ULTIMA_EXECUCAO="$LOGS/backup-ultima-execucao.txt"   # "<data hora> OK|FALHA", gravado pelo backup.sh
REMOTO_ESPELHO="$BACKUP_DESTINO/atual/$(basename "$PASTA")"   # a cópia da pasta do agente no destino
BACKUP_LOG="$LOGS/backup.log"
LOG="$LOGS/confere-backup.log"
HOJE=$(date +%Y-%m-%d)
registrar() { registrar_em "$LOG" "${TESTE}$*"; }
# Nos avisos do Telegram, nenhum caminho nem nome de pasta: só nomes fixos.
BACKUP_LOG_CURTO="o registro local do backup"; LOGS_CURTO="a pasta de registros das rotinas"
CACERT_ARGS=()
[ -n "$RCLONE_CACERT" ] && [ -f "$RCLONE_CACERT" ] && CACERT_ARGS=(--ca-cert "$RCLONE_CACERT")

# Se o Mac estava desligado na hora, o launchd dispara o backup e esta conferência juntos quando
# ele liga. Então espera (até 45 min) enquanto o resultado da última execução real não for de hoje
# ou disser "EM ANDAMENTO". A decisão usa SÓ esse arquivo (gravado pelo backup.sh no começo e no
# fim de cada execução real; o modo de teste não mexe nele), nunca contagem de linhas do log.
ULTIMA=""
ler_ultima() {
  ULTIMA=""
  [ -f "$ULTIMA_EXECUCAO" ] && [ ! -L "$ULTIMA_EXECUCAO" ] && ULTIMA=$(head -c 40 "$ULTIMA_EXECUCAO" 2>/dev/null | head -n 1)
}
ESPERAS=45; [ -n "$TESTE" ] && ESPERAS=0
while [ "$ESPERAS" -gt 0 ]; do
  ESPERAS=$((ESPERAS - 1))
  ler_ultima
  case "$ULTIMA" in
    "$HOJE "*" EM ANDAMENTO") ;;
    "$HOJE "*) break ;;
  esac
  sleep 60
done

PROBLEMAS=()
# Só aceita (e só mostra) uma marca no formato exato "AAAA-MM-DD HH:MM:SS"; sem seguir atalho.
LOCAL=""
[ -f "$REFERENCIA" ] && [ ! -L "$REFERENCIA" ] && LOCAL=$(head -c 40 "$REFERENCIA" 2>/dev/null | head -n 1)
[[ "$LOCAL" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}\ [0-9]{2}:[0-9]{2}:[0-9]{2}$ ]] || LOCAL=""
# A referência tem de ter EXATAMENTE 20 bytes (19 da marca + quebra de linha).
[ -n "$LOCAL" ] && [ "$(wc -c < "$REFERENCIA" | tr -d ' ')" = "20" ] || LOCAL=""
[ -n "$LOCAL" ] || registrar "referência local ausente ou inválida"
case "$LOCAL" in
  "$HOJE "*) ;;
  *) PROBLEMAS+=("o backup de hoje não rodou inteiro") ;;
esac

# A ÚLTIMA execução real tem de ser a que gravou essa marca, e ter terminado bem: um backup
# inteiro de manhã não encobre uma falha à noite.
# Compara o arquivo INTEIRO (sem seguir atalho) com os bytes esperados: "<referência> OK\n".
if [ ${#PROBLEMAS[@]} -eq 0 ]; then
  if ! { [ -f "$ULTIMA_EXECUCAO" ] && [ ! -L "$ULTIMA_EXECUCAO" ] \
         && cmp -s "$ULTIMA_EXECUCAO" <(printf '%s OK\n' "$LOCAL"); }; then
    PROBLEMAS+=("a execução mais recente do backup não terminou bem, ou ainda está em andamento (veja $BACKUP_LOG_CURTO)")
  fi
fi

if [ ${#PROBLEMAS[@]} -eq 0 ]; then
  # A marca do destino vai para um arquivo temporário PRIVADO (fora da pasta do agente), com no
  # máximo 41 bytes, e o rclone tem de terminar bem. Comparamos BYTE A BYTE com a referência
  # local (20 bytes já validados): nada de converter em variável antes (o shell come as quebras
  # de linha do fim e os bytes nulos).
  REMOTO=""
  TMP_REMOTO=$(mktemp "${TMPDIR:-/tmp}/escudeiro-marca.XXXXXX") || TMP_REMOTO=""
  if [ -n "$TMP_REMOTO" ] && "$RCLONE" cat --count 41 "$REMOTO_MARCA" "${CACERT_ARGS[@]}" > "$TMP_REMOTO" 2>/dev/null; then
    if cmp -s "$TMP_REMOTO" "$REFERENCIA"; then
      REMOTO="$LOCAL"
    elif [ "$(wc -c < "$TMP_REMOTO" | tr -d ' ')" = "20" ] && [ "$(tail -c 1 "$TMP_REMOTO" | od -An -c | tr -d ' ')" = '\n' ] \
         && LC_ALL=C grep -qE '^[0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2}:[0-9]{2}$' "$TMP_REMOTO"; then
      REMOTO="outra"   # marca válida, mas de outro backup (o conteúdo não é usado em lugar nenhum)
    fi
  fi
  [ -n "$TMP_REMOTO" ] && rm -f "$TMP_REMOTO"
  if [ -z "$REMOTO" ]; then
    PROBLEMAS+=("não consegui ler a marca do backup de volta no destino (ausente, ilegível ou fora do formato)")
  elif [ "$REMOTO" != "$LOCAL" ]; then
    # O conteúdo lido do destino NÃO vai para o aviso (pode ser qualquer coisa).
    PROBLEMAS+=("o destino está com a marca de outro backup, e não com a de hoje")
  fi
fi

# A marca sozinha não prova que a cópia está lá: confere também que o espelho da pasta do agente
# existe no destino e tem arquivos.
if [ ${#PROBLEMAS[@]} -eq 0 ]; then
  ESPELHO=""
  if TAMANHO=$("$RCLONE" size "$REMOTO_ESPELHO" "${CACERT_ARGS[@]}" --json 2>/dev/null); then
    ESPELHO=$(printf '%s' "$TAMANHO" | sed -n 's/.*"count":\([0-9]*\).*/\1/p')
  fi
  [ -n "$ESPELHO" ] && [ "$ESPELHO" -gt 0 ] || PROBLEMAS+=("não consegui ver a cópia da pasta do agente no destino (ausente, vazia ou inacessível)")
fi

# Antes de dar OK: (1) a pasta de logs tem de aceitar escrita, senão uma execução nova pode ter
# falhado sem conseguir registrar nada e o OK antigo seria aceito; (2) o resultado tem de continuar
# o MESMO que foi comparado lá em cima (um backup novo que começou durante a conferência torna o
# resultado inconclusivo).
if [ ${#PROBLEMAS[@]} -eq 0 ]; then
  SONDA=""
  if SONDA=$(mktemp "$LOGS/.sonda.XXXXXX" 2>/dev/null) && rm -f "$SONDA"; then :; else
    [ -n "$SONDA" ] && rm -f "$SONDA" 2>/dev/null
    PROBLEMAS+=("não consegui gravar na pasta de logs das rotinas; o estado do backup não pôde ser confirmado")
  fi
fi
if [ ${#PROBLEMAS[@]} -eq 0 ]; then
  if ! { [ -f "$ULTIMA_EXECUCAO" ] && [ ! -L "$ULTIMA_EXECUCAO" ] \
         && cmp -s "$ULTIMA_EXECUCAO" <(printf '%s OK\n' "$LOCAL"); }; then
    PROBLEMAS+=("um backup novo começou durante a conferência; o resultado ficou inconclusivo (confira de novo mais tarde)")
  fi
fi

# Só sai com sucesso se o registro do OK foi gravado de fato.
if [ ${#PROBLEMAS[@]} -eq 0 ]; then
  registrar "OK: backup de hoje conferido no destino ($LOCAL)" && exit 0
  PROBLEMAS+=("o backup bateu, mas não consegui gravar o registro da conferência")
fi

registrar "PROBLEMA: ${PROBLEMAS[*]}"
MSG="${TESTE}🔎 Conferência do backup ($HOJE): algo não bateu.

$(printf '• %s\n' "${PROBLEMAS[@]}")

O que já estava no backup continua lá. Me chama que eu olho (os detalhes estão na pasta de logs das rotinas)."
if ERRO=$(avisar_telegram "$MSG" 2>&1); then
  registrar "aviso entregue no telegram"
  exit 3
fi
registrar "AVISO NAO ENTREGUE: $ERRO"
exit 4
