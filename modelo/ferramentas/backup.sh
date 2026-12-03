#!/bin/bash
# Backup diário do essencial do agente (e de outras pastas que o dono escolher), com o rclone.
#
# Estratégia: espelho do estado ATUAL + histórico de versões.
#   <destino>/atual/<nome>/                 -> como as coisas estão agora
#   <destino>/versoes/DATA_HORA/<nome>/     -> o que foi alterado ou apagado naquela execução
# (uma pasta de versões por EXECUÇÃO: rodar duas vezes no mesmo dia não mistura nada)
# Assim, apagar um arquivo aqui NÃO o apaga do backup: ele vai para o histórico.
#
# Configuração (escudeiro.conf, na pasta do agente):
#   BACKUP_DESTINO="<remote>:<pasta>"   ex.: "meu-drive:Backup-Agente" (crie o remote com "rclone config")
#   BACKUP_ORIGENS="$HOME/Documentos/projeto:$HOME/outra-pasta"   (opcional; a pasta do agente entra sempre)
#     Cada origem vai para <destino>/atual/<nome>, e o <nome> é o nome final da pasta. Duas
#     origens com o mesmo nome final (/a/projeto e /b/projeto) se apagariam uma à outra, então
#     o backup RECUSA rodar até você dar um apelido a uma delas com "=apelido":
#       BACKUP_ORIGENS="$HOME/a/projeto=projeto-a:$HOME/b/projeto=projeto-b"
#     Apelido: só letras, números, ponto, hífen e sublinhado.
#   RCLONE, RCLONE_CACERT                (opcionais)
#
# Dica de segurança para o remote do Google Drive: crie um client_id próprio e use o escopo
# "drive.file" (o rclone só enxerga o que ele mesmo criou), em vez do escopo "drive", que abre o
# Drive INTEIRO para quem tiver a chave.
#
# Uso:  pela rotina instalada (launchd); para testar na mão, a função `rotina` do INSTALAR.md
#       (Parte D), que define ESCUDEIRO_LOGS. Chamado direto, sem ela, o backup se recusa a rodar.
# Teste do aviso de falha (não mexe no backup de verdade):
#   BACKUP_TESTE_DESTINO=1 bash ferramentas/backup.sh   (só simula a falha; não chama o rclone)

. "$(dirname "$0")/comum.sh"
# Na rotina INSTALADA (ESCUDEIRO_CONF), só vale o rclone validado pelo instalador: nada de procurar
# no PATH (que tem pastas que o instalador não conferiu arquivo por arquivo).
if [ -n "${ESCUDEIRO_CONF:-}" ]; then RCLONE="${RCLONE:-/rclone-nao-configurado}"
else RCLONE="${RCLONE:-$(command -v rclone || echo "$HOME/.local/bin/rclone")}"; fi
TESTE=""
if [ -n "$BACKUP_TESTE_DESTINO" ]; then BACKUP_DESTINO="$BACKUP_TESTE_DESTINO"; TESTE="[TESTE] "; fi
HOJE=$(date +%Y-%m-%d)
EXECUCAO=$(date +%Y-%m-%d_%H%M%S)
LOG="$LOGS/backup.log"
# A marca do backup NÃO mora na pasta do agente: é gerada em $LOGS (fora dela quando instalado) e
# enviada para um caminho próprio no destino, que o sync da pasta do agente não toca.
REFERENCIA="$LOGS/backup-referencia.txt"
# Resultado da ÚLTIMA execução real ("<data hora> OK" ou "<data hora> FALHA"). A conferência só
# aceita a marca se a última execução terminou bem: um backup inteiro de manhã não encobre uma
# falha à noite.
ULTIMA_EXECUCAO="$LOGS/backup-ultima-execucao.txt"
REMOTO_MARCA="$BACKUP_DESTINO/marca/$(basename "$PASTA").txt"
registrar() { registrar_em "$LOG" "${TESTE}$*"; }
# Chave para comparar nomes no destino: a MESMA do instalador (Python da Apple): forma NFC ("é"
# pronto = "e" + acento) e casefold (comparação Unicode sem caixa), para concordar em qualquer letra.
minusculo() { /usr/bin/python3 -I -c 'import sys, unicodedata; print(unicodedata.normalize("NFC", sys.argv[1]).casefold())' "$1"; }
# Nos avisos do Telegram, nenhum caminho nem nome de pasta: só nomes fixos (o detalhe fica no log local).
LOG_CURTO="registro local do backup"; LOGS_CURTO="a pasta de registros das rotinas"

# O backup de verdade só roda pela ROTINA INSTALADA: ESCUDEIRO_LOGS definida e FORA da pasta do
# agente, tanto pelo caminho escrito quanto pelo físico. Numa chamada direta, $LOGS cairia dentro da
# pasta do agente, que ele pode trocar por um atalho e desviar a gravação da marca e do resultado.
# (O modo de teste, BACKUP_TESTE_DESTINO, não grava marca nem resultado e pode rodar direto.)
if [ -z "$TESTE" ] && [ -n "$BACKUP_DESTINO" ]; then
  LOGS_OK=""
  if [ -n "${ESCUDEIRO_LOGS:-}" ] && LOGS_REAL=$(cd "$LOGS" 2>/dev/null && pwd -P) \
     && PASTA_REAL=$(cd "$PASTA" 2>/dev/null && pwd -P); then
    LOGS_OK=1
    case "${LOGS%/}/" in "${PASTA%/}/"*) LOGS_OK="" ;; esac
    case "$LOGS_REAL/" in "$PASTA_REAL/"*) LOGS_OK="" ;; esac
  fi
  if [ -z "$LOGS_OK" ]; then
    echo "backup NÃO rodou: o backup de verdade só roda pela rotina instalada (ESCUDEIRO_LOGS fora da pasta do agente). Veja a Parte D do INSTALAR.md." >&2
    exit 1
  fi
fi

# Grava o resultado da execução (fora do modo de teste), trocando o arquivo de uma vez só:
# "<data hora> EM ANDAMENTO" no começo, "<marca> OK" ou "<data hora> FALHA" no fim.
# Devolve erro se não conseguir gravar (quem chama decide o que fazer).
gravar_execucao() {
  [ -n "$TESTE" ] && return 0
  local tmp=""
  if tmp=$(mktemp "$LOGS/.execucao.XXXXXX") && printf '%s %s\n' "$1" "$2" > "$tmp" \
     && mv -f "$tmp" "$ULTIMA_EXECUCAO"; then
    return 0
  fi
  [ -n "$tmp" ] && rm -f "$tmp"
  registrar "FALHOU: não gravei o resultado da execução ($2)"
  return 1
}

# ⚠️ AVISO DE FALHA. Backup que falha calado é o pior tipo: a gente só descobre no
# dia em que precisa dele. Qualquer falha vira mensagem no Telegram.
avisar() {
  if ERRO=$(avisar_telegram "$1" 2>&1); then registrar "aviso de falha entregue no telegram"
  else registrar "AVISO NAO ENTREGUE: $ERRO"; fi
}

if [ -z "$BACKUP_DESTINO" ]; then
  echo "backup desligado: configure BACKUP_DESTINO no escudeiro.conf"
  exit 0
fi
# Modo de teste: SIMULA uma falha e manda o aviso, sem chamar o rclone nem tocar no destino (seja
# qual for o BACKUP_TESTE_DESTINO), sem marca e sem resultado.
if [ -n "$TESTE" ]; then
  registrar "=== backup iniciado ==="
  registrar "falha simulada (modo de teste): nada foi copiado"
  avisar "${TESTE}⚠️ Aviso do backup ($HOJE): falha SIMULADA, só para testar este aviso. Nada foi copiado e o backup de verdade não foi tocado."
  registrar "=== backup terminado ==="
  exit 1
fi
if [ ! -x "$RCLONE" ]; then
  registrar "=== backup iniciado ==="
  registrar "FALHOU: rclone nao encontrado ($RCLONE)"
  avisar "${TESTE}⚠️ Aviso do backup ($HOJE): não achei o rclone nesta máquina, então nada foi copiado. Me chama que eu olho."
  gravar_execucao "$(date '+%Y-%m-%d %H:%M:%S')" FALHA
  registrar "=== backup terminado ==="
  exit 1
fi

CACERT_ARGS=()
# Se a verificação de certificado do macOS falhar para o rclone (erro "tls: failed to verify
# certificate"), um pacote de certificados próprio contorna:
#   curl -sSL -o ~/.config/rclone/cacert.pem https://curl.se/ca/cacert.pem
[ -n "$RCLONE_CACERT" ] && [ -f "$RCLONE_CACERT" ] && CACERT_ARGS=(--ca-cert "$RCLONE_CACERT")

# Segredos NUNCA sobem: chaves e .env são regeneráveis, não vale o risco de
# deixá-los na nuvem. Pesados e reinstaláveis também ficam de fora.
#
# ⚠️ ARMADILHA DO PADRÃO: `**/node_modules/**` NÃO exclui `node_modules/` quando
# ela está na RAIZ da origem, porque o `**/` exige pelo menos uma pasta antes.
# A forma certa é sem o `**/` na frente: `node_modules/**` casa na raiz E
# aninhado. E confira medindo o que subiu, não confiando no que foi escrito.
#
# ⚠️ OS BRUTOS NUNCA SOBEM: quando o agente converte um documento com dado
# pessoal, ele guarda o bruto como `NAO-LER-*` (só para conferir o filtro) e o
# `*.limpo.*`. O bruto não protege nada (é cópia do original) e só expõe.
EXCLUSOES=(
  --exclude "audio.json"
  --exclude "*.env"
  --exclude ".env*"
  --exclude "ponte.env*"
  --exclude "escudeiro.conf"
  --exclude ".DS_Store"
  --exclude "node_modules/**"
  --exclude "__pycache__/**"
  --exclude ".git/**"
  --exclude "NAO-LER-*"
)

registrar "=== backup iniciado ==="
# Invalida o resultado anterior ANTES de copiar: se esta execução travar ou for interrompida, a
# conferência vê "EM ANDAMENTO" e acusa, em vez de aceitar o OK de uma execução anterior.
if ! gravar_execucao "$(date '+%Y-%m-%d %H:%M:%S')" "EM ANDAMENTO"; then
  # Sem registrar o início, um OK anterior não pode sobreviver: apaga o resultado antigo (a
  # conferência trata "sem resultado" como problema). O aviso sai de qualquer jeito.
  rm -f "$ULTIMA_EXECUCAO" 2>/dev/null
  [ -e "$ULTIMA_EXECUCAO" ] && registrar "FALHOU: não consegui nem apagar o resultado anterior ($ULTIMA_EXECUCAO)"
  avisar "${TESTE}⚠️ Aviso do backup ($HOJE): não consegui registrar o início do backup ($LOGS_CURTO não aceitou escrita), então não copiei nada. Me chama que eu olho."
  registrar "=== backup terminado (FALHA NO INÍCIO) ==="
  exit 1
fi

FALHAS=()
PRIMEIRO_ERRO=""

# Primeiro monta a lista (origem → nome no destino) e confere colisão ANTES de
# sincronizar qualquer coisa: duas origens no mesmo destino = uma apaga a outra.
ORIGENS=(); NOMES=()
IFS=':' read -r -a EXTRAS <<< "${BACKUP_ORIGENS:-}"
COLISAO=""
PRIMEIRA=1
for ITEM in "$PASTA" "${EXTRAS[@]}"; do
  [ -n "$ITEM" ] || continue
  ORIGEM="$ITEM"; NOME=""
  # A pasta do agente (a primeira) nunca leva apelido: sobe sempre com o nome dela.
  if [ "$PRIMEIRA" = "0" ]; then
    case "$ITEM" in *=*)
      ORIGEM="${ITEM%=*}"; NOME="${ITEM##*=}"
      case "$NOME" in ''|.*|*[!A-Za-z0-9._-]*)
        COLISAO="${COLISAO}o apelido \"$NOME\" (de $ORIGEM) não vale; "; continue ;;
      esac ;;
    esac
  fi
  PRIMEIRA=0
  ORIGEM="${ORIGEM/#\~/$HOME}"
  ORIGEM="${ORIGEM%/}"
  # Origem relativa seria lida a partir da pasta de trabalho da rotina, não de onde foi conferida.
  case "$ORIGEM" in /*) ;; *) COLISAO="${COLISAO}origem que não é caminho absoluto ($ITEM); "; continue ;; esac
  [ -n "$NOME" ] || NOME=$(basename "$ORIGEM")
  case "$NOME" in ''|.|..) COLISAO="${COLISAO}origem sem nome ($ITEM); "; continue ;; esac
  for i in "${!NOMES[@]}"; do
    # Sem diferenciar maiúsculas: destinos como o Google Drive tratam "Projeto" e "projeto" juntos.
    # (minusculo = mesma conversão do instalador.)
    if [ "$(minusculo "${NOMES[$i]}")" = "$(minusculo "$NOME")" ]; then
      COLISAO="${COLISAO}${ORIGENS[$i]} e $ORIGEM iriam para o mesmo lugar (atual/$NOME); "
    fi
  done
  ORIGENS+=("$ORIGEM"); NOMES+=("$NOME")
done
# Segredos (token do bot, lista de acesso, token do Claude) e a pasta de pareamento do plugin do
# Telegram (access.json e approved/, cujos nomes são IDs de chat) nunca podem estar dentro de uma
# origem: o rclone mandaria tudo para a nuvem. Cada caminho é resolvido a partir do valor ORIGINAL
# com os.path.realpath (segue cada link antes de aplicar o ".." seguinte, como o sistema ao abrir);
# relativo vale a partir da pasta do agente (onde o iniciar.sh roda), juntado SEM normalizar.
# Compara também o lugar escrito e ignora maiúsculas. Na dúvida, recusa.
SEGREDOS=("$HOME/.claude/channels/telegram")
# E o arquivo de configuração do próprio rclone (tem as credenciais do destino): o que ele usa de
# fato, perguntado a ele. Sem resposta, vale o caminho padrão.
# Sem resposta clara, NÃO presume: recusa (falha fechada). O caminho achado é passado com
# --config a todas as chamadas seguintes, para o rclone usar exatamente o arquivo conferido.
RCLONE_CONF=""
if RC_SAIDA=$("$RCLONE" config file 2>/dev/null); then
  RCLONE_CONF=$(printf '%s\n' "$RC_SAIDA" | tail -n 1)
fi
case "$RCLONE_CONF" in
  /*) SEGREDOS+=("$RCLONE_CONF"); CACERT_ARGS+=(--config "$RCLONE_CONF") ;;
  *) COLISAO="${COLISAO}não consegui confirmar onde está a configuração do rclone; " ;;
esac
for _k in TELEGRAM_ENV TELEGRAM_ACESSO CLAUDE_TOKEN_ARQUIVO; do
  [ -n "${!_k:-}" ] && SEGREDOS+=("${!_k}")
done
DENTRO=$(/usr/bin/python3 -I -c '
import os, sys
args = sys.argv[1:]; i = args.index("--"); base = args[0]; seg, ori = args[1:i], args[i+1:]
def ancestral(filho, pai):
    if not os.path.exists(pai):
        return False
    q = os.path.realpath(filho)
    while True:
        if os.path.exists(q) and os.path.samefile(q, pai):
            return True
        cima = os.path.dirname(q)
        if cima == q:
            return False
        q = cima
def sob(a, b):
    a, b = a.lower(), b.lower().rstrip(os.sep)
    return a == b or a.startswith(b + os.sep)
for s in seg:
    p = s if os.path.isabs(s) else base + os.sep + s
    lugares = {os.path.normpath(p), os.path.realpath(p)}
    for o in ori:
        bases = {os.path.normpath(o), os.path.realpath(o)}
        # Nos dois sentidos: segredo dentro da origem OU origem dentro do segredo (ex.: approved/).
        # E pela IDENTIDADE no disco (mesmo arquivo/pasta), que não depende de grafia: alguma pasta
        # acima de um é a própria pasta do outro?
        if any(sob(l, b) or sob(b, l) for l in lugares for b in bases) or ancestral(p, o) or ancestral(o, p):
            print(s); break
' "$PASTA" "${SEGREDOS[@]}" -- "${ORIGENS[@]}") || DENTRO="(não consegui conferir)"
if [ -n "$DENTRO" ]; then
  COLISAO="${COLISAO}segredo ou pareamento do Telegram dentro de uma pasta do backup, ou não conferido: $(printf '%s' "$DENTRO" | tr '\n' ' '); "
fi
if [ -n "$COLISAO" ]; then
  registrar "FALHOU: origens em conflito, nada foi copiado — $COLISAO"
  # O aviso do Telegram leva só o TIPO da falha; os caminhos ficam no log local.
  avisar "${TESTE}⚠️ Aviso do backup ($HOJE): não copiei NADA, porque a configuração das origens tem um problema (duas pastas indo para o mesmo lugar no destino, um apelido inválido, uma pasta sem caminho completo, ou um segredo, como o token do bot, do Claude ou o pareamento do Telegram, dentro de uma pasta do backup). Os caminhos estão no $LOG_CURTO. Me chama que eu ajudo a acertar a configuração local."
  gravar_execucao "$(date '+%Y-%m-%d %H:%M:%S')" FALHA
  registrar "=== backup terminado ==="
  exit 1
fi

for i in "${!ORIGENS[@]}"; do
  ORIGEM="${ORIGENS[$i]}"; NOME="${NOMES[$i]}"
  # Origem sumida é FALHA (antes era pulada calada, e a conferência dava OK com cópia parcial).
  [ -d "$ORIGEM" ] || { registrar "FALHOU: $NOME (a pasta nao existe)"; FALHAS+=("$NOME"); continue; }

  SAIDA=$("$RCLONE" sync "$ORIGEM" "$BACKUP_DESTINO/atual/$NOME" \
      --backup-dir "$BACKUP_DESTINO/versoes/$EXECUCAO/$NOME" \
      "${EXCLUSOES[@]}" "${CACERT_ARGS[@]}" \
      --stats-one-line --stats 0 --log-level NOTICE 2>&1)
  CODIGO=$?
  if [ $CODIGO -eq 0 ]; then
    registrar "OK: $NOME"
  else
    registrar "FALHOU: $NOME (codigo $CODIGO) — $(echo "$SAIDA" | tail -3 | tr '\n' ' ' | cut -c1-300)"
    FALHAS+=("$NOME")
    [ -z "$PRIMEIRO_ERRO" ] && PRIMEIRO_ERRO=$(echo "$SAIDA" | grep -m1 -i -E 'error|failed|couldn' | cut -c1-300)
  fi
done

# Confere que o backup realmente tem conteúdo do outro lado. Sem contagem é falha
# também: não dá para afirmar que o backup existe se não conseguimos olhar para ele.
ARQUIVOS=""
if TAMANHO=$("$RCLONE" size "$BACKUP_DESTINO/atual" "${CACERT_ARGS[@]}" --json 2>/dev/null); then
  ARQUIVOS=$(printf '%s' "$TAMANHO" | sed -n 's/.*"count":\([0-9]*\).*/\1/p')
fi
registrar "total no backup: ${ARQUIVOS:-?} arquivos"

# A cópia da PASTA DO AGENTE tem de estar visível no destino e com arquivos (a contagem geral de
# atual/ pode passar só com as origens extras).
ESPELHO=""
if TAMANHO=$("$RCLONE" size "$BACKUP_DESTINO/atual/$(basename "$PASTA")" "${CACERT_ARGS[@]}" --json 2>/dev/null); then
  ESPELHO=$(printf '%s' "$TAMANHO" | sed -n 's/.*"count":\([0-9]*\).*/\1/p')
fi
if [ -z "$TESTE" ] && ! { [ -n "$ESPELHO" ] && [ "$ESPELHO" -gt 0 ]; }; then
  registrar "FALHOU: a cópia da pasta do agente não aparece no destino (contagem: ${ESPELHO:-?})"
  FALHAS+=("$(basename "$PASTA") (cópia não visível no destino)")
fi

# Marca do backup: SÓ depois de todas as cópias darem certo E da cópia da pasta do agente estar
# visível no destino. Gerada fora da pasta do agente (temporário em $LOGS, que a checagem do
# começo garante estar fora dela), enviada ao destino e, só com o envio confirmado, vira a
# referência local que o confere-backup.sh compara com a do destino.
MARCA=""
if [ -z "$TESTE" ] && [ ${#FALHAS[@]} -eq 0 ] && [ -n "$ARQUIVOS" ]; then
  MARCA="$(date '+%Y-%m-%d %H:%M:%S')"
  TMP_MARCA=""
  if TMP_MARCA=$(mktemp "$LOGS/.marca.XXXXXX") && printf '%s\n' "$MARCA" > "$TMP_MARCA" \
     && "$RCLONE" copyto "$TMP_MARCA" "$REMOTO_MARCA" "${CACERT_ARGS[@]}" >/dev/null 2>&1 \
     && mv -f "$TMP_MARCA" "$REFERENCIA"; then
    registrar "marca do backup enviada ($MARCA)"
  else
    [ -n "$TMP_MARCA" ] && rm -f "$TMP_MARCA"
    registrar "FALHOU: não consegui gravar/enviar a marca do backup"; FALHAS+=("marca do backup")
    MARCA=""
  fi
fi

if [ ${#FALHAS[@]} -gt 0 ] || [ -z "$ARQUIVOS" ]; then
  MSG="${TESTE}⚠️ Aviso do backup ($HOJE): deu FALHA."
  [ ${#FALHAS[@]} -gt 0 ] && MSG="$MSG

Itens com falha: ${#FALHAS[@]} (os nomes estão no log)."
  [ -z "$ARQUIVOS" ] && MSG="$MSG

Não consegui contar os arquivos no destino do backup."
  # A mensagem de erro do rclone pode ter nomes de pasta e de arquivo: fica só no log local.
  [ -n "$PRIMEIRO_ERRO" ] && registrar "primeiro erro do rclone: $PRIMEIRO_ERRO"
  MSG="$MSG

O que já estava no backup continua lá. Detalhes no $LOG_CURTO. Me chama que eu olho."
  avisar "$MSG"
fi

RESULTADO_GRAVADO=1
if [ ${#FALHAS[@]} -eq 0 ] && [ -n "$ARQUIVOS" ] && { [ -n "$MARCA" ] || [ -n "$TESTE" ]; }; then
  if ! gravar_execucao "$MARCA" OK; then
    RESULTADO_GRAVADO=""
    avisar "${TESTE}⚠️ Aviso do backup ($HOJE): as cópias deram certo, mas não consegui registrar o resultado ($LOGS_CURTO não aceitou escrita). A conferência vai acusar. Me chama que eu olho."
  fi
else
  gravar_execucao "$(date '+%Y-%m-%d %H:%M:%S')" FALHA || RESULTADO_GRAVADO=""
fi
registrar "=== backup terminado ==="
[ ${#FALHAS[@]} -eq 0 ] && [ -n "$ARQUIVOS" ] && [ -n "$RESULTADO_GRAVADO" ]
