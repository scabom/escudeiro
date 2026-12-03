#!/bin/bash
# =============================================================================
#  Instala um agente do Escudeiro num Mac, com DUAS contas escondidas (v1.1):
#    ponte-<nome>   roda a ponte; é a única que lê o ponte.env (token, Groq)
#    agente-<nome>  roda o motor (Codex ou Claude); não lê nada da ponte, não tem sudo
#  A ponte chama o motor como agente-<nome> (regra do sudo só para isso). As duas
#  contas não aparecem na tela de login e ninguém entra nelas.
#
#  Irmão do linux/instalar-agente.sh: mesmos passos, mesmas travas.
#
#  Uso (na sua conta de administrador, dentro da pasta extraída do pacote):
#    sudo bash mac/instalar-agente.sh preparar <nome> --motor codex|claude \
#         --agente Aurora --dono Ana [--personalidade "Aurora é calma..."]
#                                                cria contas, pastas e batiza
#    sudo bash mac/instalar-agente.sh token-bot <nome>   guarda o token do bot no ponte.env
#    (faz o login do motor, teste e pareamento)
#    sudo bash mac/instalar-agente.sh token-claude <nome>
#                                                motor Claude: guarda o login (token
#                                                do "claude setup-token") na conta do agente
#    sudo bash mac/instalar-agente.sh ligar <nome>      tranca e liga sozinho
#    sudo bash mac/instalar-agente.sh remover <nome> [--apagar-memoria]
#                                                desliga e apaga as contas
#
#  Pode rodar de novo: o que já existe é conferido, não apagado. O ponte.env e
#  a pasta do agente (a memória) nunca são sobrescritos. Na pasta do agente o
#  root só mexe na PRIMEIRA vez (quando ela ainda não existe): depois quem
#  manda nela é o agente, e o root não segue caminhos que o agente controla.
#
#  Feito para o /bin/bash do macOS (3.2): nada de recursos do bash 4 ou 5.
# =============================================================================
set -euo pipefail

erro() { echo "❌ $*" >&2; exit 1; }
ok() { echo "✅ $*"; }
# Saída com erro depois de o preparar ter desligado a ponte: diz isso e como religar.
DESLIGOU=0
aviso_desligada() {
  if [ "${1:-0}" != 0 ] && [ "$DESLIGOU" = 1 ]; then
    echo "⚠️  a ponte que estava rodando pode ter ficado DESLIGADA. Resolva o problema acima, rode o preparar de novo e depois o ligar." >&2
  fi
}

[ "$(uname -s)" = Darwin ] || erro "este instalador é para o Mac; no Linux use linux/instalar-agente.sh"
[ "$(id -u)" = 0 ] || erro "rode com sudo: sudo bash mac/instalar-agente.sh <ação> <nome> [opções] (veja o guia)"
ACAO="${1:-}"; NOME="${2:-}"
[[ "$ACAO" =~ ^(preparar|token-bot|chave-groq|token-claude|ligar|remover)$ ]] || erro "uso: sudo bash mac/instalar-agente.sh preparar <nome> --motor codex|claude --agente <Nome> --dono <Nome> | token-bot <nome> | chave-groq <nome> | token-claude <nome> | ligar <nome> | remover <nome>"
[[ "$NOME" =~ ^[a-z][a-z0-9]{1,15}$ ]] || erro "nome inválido: de 2 a 16 letras minúsculas e números, começando por letra, sem acento e sem espaço"

# Um instalador de cada vez NO MAC INTEIRO (Revisor r9: com trava por nome, dois
# agentes diferentes podiam escolher o mesmo número de conta ao mesmo tempo). O Mac
# não tem flock: o próprio script se roda de novo debaixo do lockf (trava do
# sistema, solta sozinha se ele morrer). A trava mora numa pasta só do root.
TRAVAS=/private/var/run/escudeiro
if [ "${ESCUDEIRO_TRAVA:-}" != instalador ]; then
  if [ -e "$TRAVAS" ] || [ -L "$TRAVAS" ]; then
    [ -d "$TRAVAS" ] && [ ! -L "$TRAVAS" ] && [ "$(stat -f '%u:%Lp' "$TRAVAS")" = "0:700" ] \
      || erro "$TRAVAS existe mas não é uma pasta só do root; confira à mão"
  else
    mkdir -m 700 "$TRAVAS" 2>/dev/null || true
    [ -d "$TRAVAS" ] && [ ! -L "$TRAVAS" ] && [ "$(stat -f '%u:%Lp' "$TRAVAS")" = "0:700" ] \
      || erro "não consegui criar $TRAVAS como pasta só do root"
  fi
  if [ -e "$TRAVAS/instalador.lock" ] || [ -L "$TRAVAS/instalador.lock" ]; then
    [ -f "$TRAVAS/instalador.lock" ] && [ ! -L "$TRAVAS/instalador.lock" ] && [ "$(stat -f '%u' "$TRAVAS/instalador.lock")" = 0 ] \
      || erro "a trava $TRAVAS/instalador.lock não é um arquivo comum do root; apague à mão"
  fi
  # Trava ocupada: o lockf sai na hora dizendo que não conseguiu (outra instalação
  # está rodando; espere ela terminar).
  ESCUDEIRO_TRAVA=instalador exec /usr/bin/lockf -k -t 0 "$TRAVAS/instalador.lock" /bin/bash "$0" "$@"
fi

# Opções.
AG_NOME=""; DONO=""; MOTOR=""; APAGAR_MEMORIA=0
PERS="Calmo, direto e gentil. Explica sem complicar e pergunta antes de mexer no que é importante."
shift 2 || true
while [ $# -gt 0 ]; do
  case "$1" in
    --agente) AG_NOME="${2:-}"; shift 2 ;;
    --dono) DONO="${2:-}"; shift 2 ;;
    --personalidade) PERS="${2:-}"; shift 2 ;;
    --motor) MOTOR="${2:-}"; shift 2 ;;
    --apagar-memoria) APAGAR_MEMORIA=1; shift ;;
    *) erro "há uma opção que eu não conheço (confira o comando no guia; nome com espaço vai entre aspas)" ;;
  esac
done
PACOTE="$(cd "$(dirname "$0")/.." && pwd)"
# Daqui em diante, tudo com caminho completo, a partir do /: as contas escondidas
# não entram na pasta de quem está instalando (que o próprio instalador fecha).
cd /
PONTE="ponte-$NOME"; AGENTE="agente-$NOME"
BASE="/Library/Escudeiro"
DIR="$BASE/ponte-$NOME"; CASA_PONTE="$BASE/casa-ponte-$NOME"
CASA="/Users/$AGENTE"; PASTA="$CASA/agente"
ENTRADA="$BASE/entrada-$NOME"
ROTULO="com.escudeiro.ponte-$NOME"
PLIST="/Library/LaunchDaemons/$ROTULO.plist"
# O registro de erros do serviço mora numa pasta SÓ da conta da ponte (ela gira o
# arquivo ao ligar, e para girar precisa poder renomear dentro da pasta). Fica em
# $BASE, e não em /Library/Logs: uma atualização do macOS (num teste real) apagou
# /Library/Logs inteira, e o serviço não subia mais (a pasta do registro tinha
# sumido). LOGS_ANTIGO é o lugar das versões de teste, só para a limpeza.
LOG_PASTA="$BASE/registro-ponte-$NOME"; LOG_SERVICO="$LOG_PASTA/erros.log"
LOGS_ANTIGO="/Library/Logs/Escudeiro"
# O registro de verdade é o da própria ponte (estado/ponte.log, que ela mesma gira
# ao passar de 1 MB). O do serviço guarda só os ERROS (saída de erro): fica pequeno.
LOG_PONTE="$DIR/estado/ponte.log"
SUD="/etc/sudoers.d/ponte-$NOME"
NODE="$(command -v node || true)"

# Existe? Pela LISTA de contas/grupos: consulta que falha é erro (não vira "não existe").
existe_conta() { local l; l="$(dscl . -list /Users)" || erro "não consegui consultar as contas do Mac (dscl)"; grep -qx "$1" <<<"$l"; }
existe_grupo() { local l; l="$(dscl . -list /Groups)" || erro "não consegui consultar os grupos do Mac (dscl)"; grep -qx "$1" <<<"$l"; }
# A marca do Escudeiro: o nome completo EXATO que o preparar grava em cada conta e
# grupo. Conta ou grupo com o mesmo nome curto e outra marca não é nosso: não mexemos.
MARCA_PONTE="Escudeiro: ponte de $NOME"; MARCA_AGENTE="Escudeiro: agente $NOME"
nome_completo() { dscl -plist . -read "/$1/$2" RealName 2>/dev/null | plutil -extract 'dsAttrTypeStandard:RealName.0' raw -o - - 2>/dev/null; }
# Uma atualização do macOS (num teste real) TROCOU o nome completo das contas pelo
# nome curto: as contas perderam a marca, os grupos não. Por isso o preparar guarda
# também o identificador único (GeneratedUID) da conta e do grupo, que o macOS não
# mexe, num arquivo do root em $BASE (.marca-<conta>). Com esse arquivo, VALE SÓ o
# identificador (uma conta recriada com o mesmo nome e a mesma marca não passa); sem
# ele (instalação anterior), vale a marca no nome completo, e o preparar grava o arquivo.
# Leitura que falha não devolve nada (nem um valor impresso antes da falha).
# Atributo de UM valor, lido em plist (chave conferida, exatamente um valor); senão, nada.
atributo_um() {   # atributo_um Users|Groups <nome> <Atributo>
  local o
  o="$(dscl -plist . -read "/$1/$2" "$3" 2>/dev/null)" || return 0
  /usr/bin/python3 -I -c '
import plistlib, sys
v = plistlib.loads(sys.stdin.buffer.read()).get("dsAttrTypeStandard:" + sys.argv[1], [])
if len(v) == 1 and str(v[0]).strip() and not any(c.isspace() for c in str(v[0])):
    print(v[0])' "$3" <<<"$o" 2>/dev/null || true
}
guid_de() { atributo_um "$1" "$2" GeneratedUID; }
sem_acl() { [ "$(ls -lde "$1" 2>/dev/null | wc -l | tr -d ' ')" = 1 ]; }   # ls -le lista as ACL em linhas a mais
base_segura() {   # $BASE: pasta de verdade do root, 755, sem ACL (ninguém mais escreve nela)
  [ -d "$BASE" ] && [ ! -L "$BASE" ] && [ "$(stat -f '%u:%Lp' "$BASE")" = "0:755" ] && sem_acl "$BASE"
}
# ler_marca <conta>: TEM_MARCA=1 e MARCA_Users/MARCA_Groups com o guardado; TEM_MARCA=0 se
# não há arquivo. Arquivo ou pasta fora do esperado: PARA (fora de subshell, de propósito:
# o erro não pode virar "não há arquivo").
ler_marca() {
  local f="$BASE/.marca-$1"
  TEM_MARCA=0; MARCA_Users=""; MARCA_Groups=""
  [ -e "$BASE" ] || [ -L "$BASE" ] || return 0
  base_segura || erro "$BASE não é uma pasta do root (755, sem ACL); confira à mão (nada foi mudado)"
  [ -e "$f" ] || [ -L "$f" ] || return 0
  [ -f "$f" ] && [ ! -L "$f" ] && [ "$(stat -f '%u:%g:%Lp:%l' "$f")" = "0:0:600:1" ] && sem_acl "$f" \
    || erro "$f não é o arquivo de marca do Escudeiro (root:wheel, 600, sem ACL); confira à mão (nada foi mudado)"
  TEM_MARCA=1
  MARCA_Users="$(awk 'NF==2 && $1=="Users" {print $2; exit}' "$f")"
  MARCA_Groups="$(awk 'NF==2 && $1=="Groups" {print $2; exit}' "$f")"
}
e_nossa() {   # e_nossa Users|Groups <nome> <marca>
  local g r
  ler_marca "$2"
  if [ "$TEM_MARCA" = 1 ]; then
    r="MARCA_$1"; r="${!r}"; g="$(guid_de "$1" "$2")"
    [ -n "$g" ] && [ -n "$r" ] && [ "$g" = "$r" ]
  else
    [ "$(nome_completo "$1" "$2")" = "$3" ]
  fi
}
guardar_marca() {   # guardar_marca <conta> <marca>: a conta e o grupo dela já conferidos como nossos
  local f="$BASE/.marca-$1" gu gg t
  gu="$(guid_de Users "$1")"; [ -n "$gu" ] || erro "não consegui ler o identificador da CONTA $1 (dscl . -read /Users/$1 GeneratedUID)"
  gg="$(guid_de Groups "$1")"; [ -n "$gg" ] || erro "não consegui ler o identificador do GRUPO $1 (dscl . -read /Groups/$1 GeneratedUID)"
  base_segura || erro "$BASE não é uma pasta do root (755, sem ACL); confira à mão"
  [ ! -L "$f" ] || erro "$f é um atalho; confira à mão"
  t="$(mktemp "$BASE/.marca-$1.XXXXXX")" || erro "não consegui criar o arquivo provisório da marca em $BASE"
  { printf 'Users %s\nGroups %s\n' "$gu" "$gg" > "$t" && chown root:wheel "$t" && chmod 600 "$t" && mv -f "$t" "$f"; } \
    || { rm -f "$t"; erro "não consegui guardar a marca da conta $1 em $f"; }
  [ "$(nome_completo Users "$1")" = "$2" ] || dscl . -create "/Users/$1" RealName "$2" || erro "não consegui devolver a marca à conta $1"
  [ "$(nome_completo Groups "$1")" = "$2" ] || dscl . -create "/Groups/$1" RealName "$2" || erro "não consegui devolver a marca ao grupo $1"
}
uid_de() { atributo_um Users "$1" UniqueID; }
# O número da conta tem de ser dela SÓ: da faixa do instalador (450-499), igual ao que
# o sistema resolve (id -u) e sem outra conta com o mesmo número. Antes de desmontar a
# sessão ou derrubar processos por esse número.
uid_confere() {   # uid_confere <conta>: deixa o número em UID_OK, ou PARA com o motivo (chamar fora de subshell)
  local u n s
  UID_OK=""
  u="$(uid_de "$1")"
  [[ "$u" =~ ^4[5-9][0-9]$ ]] || erro "o número da conta $1 ($u) está fora da faixa do Escudeiro (450-499); confira à mão (parei aqui)"
  s="$(id -u "$1" 2>/dev/null)" && [ "$s" = "$u" ] || erro "o número da conta $1 não confere com o do sistema (id -u); confira à mão (parei aqui)"
  # Só contas locais (so_contas_locais, no começo): a lista local é a lista inteira.
  n="$(dscl . -list /Users UniqueID)" || erro "não consegui listar os números das contas (dscl); parei aqui"
  [ "$(awk -v u="$u" '$2==u {print $1}' <<<"$n")" = "$1" ] || erro "o número $u não é só da conta $1; confira à mão (parei aqui)"
  UID_OK="$u"
}
# Pasta base: se existe, tem de ser a do root (755, sem ACL, sem atalho). Conferida no
# começo de TODA ação, antes de qualquer caminho dentro dela.
base_conferida() {
  if [ -e "$BASE" ] || [ -L "$BASE" ]; then
    base_segura || erro "$BASE não é uma pasta do root (755, sem ACL, sem atalho); confira à mão (nada foi mudado)"
  fi
}
# As duas contas e os dois grupos existem e são os do Escudeiro (marca/identificador).
contas_conferidas() {
  local par c m
  for par in "$PONTE|$MARCA_PONTE" "$AGENTE|$MARCA_AGENTE"; do
    c="${par%%|*}"; m="${par#*|}"
    existe_conta "$c" && e_nossa Users "$c" "$m" || erro "a conta $c não existe ou não é a do Escudeiro (SOCORRO, item 11); nada foi mudado"
    existe_grupo "$c" && e_nossa Groups "$c" "$m" || erro "o grupo $c não existe ou não é o do Escudeiro (SOCORRO, item 11); nada foi mudado"
  done
}
# Grupos fechados (Revisor r25-r29): o da PONTE (lê o ponte.env) só com ela; o do AGENTE
# (lê a memória e a entrada) só com o agente e a ponte. Registro inteiro em plist: membros
# (GroupMembership/GroupMembers) só o permitido, sem NestedGroups; número do grupo só dele;
# só a conta dona com ele como grupo principal. Leitura que falha = para.
grupo_fechado() {   # grupo_fechado <grupo> <único membro permitido, ou "">
  local gid membros gm=""
  if [ -n "$2" ]; then gm="$(guid_de Users "$2")"; [ -n "$gm" ] || erro "não consegui ler o identificador da conta $2; parei aqui"; fi
  gid="$(dscl -plist . -read "/Groups/$1" 2>/dev/null | /usr/bin/python3 -I -c '
import plistlib, sys
d = plistlib.loads(sys.stdin.buffer.read())
m, gm = sys.argv[1], sys.argv[2]
def val(k): return [str(v).strip() for v in d.get("dsAttrTypeStandard:" + k, []) if str(v).strip()]
if val("NestedGroups"): sys.exit(3)
if val("GroupMembership") not in ([], [m] if m else []): sys.exit(3)
if val("GroupMembers") not in ([], [gm] if gm else []): sys.exit(3)
g = val("PrimaryGroupID")
if len(g) != 1 or not g[0].isdigit(): sys.exit(4)
print(g[0])' "$2" "$gm")" || erro "o grupo $1 tem membros a mais (ou não deu para ler o registro dele). Confira à mão: dscl . -read /Groups/$1 (parei aqui)"
  membros="$(dscl . -list /Users PrimaryGroupID)" || erro "não consegui listar os grupos principais das contas (dscl); parei aqui"
  [ "$(awk -v g="$gid" '$2==g {print $1}' <<<"$membros")" = "$1" ] || erro "outra conta tem o grupo $1 como principal; confira à mão (parei aqui)"
  membros="$(dscl . -list /Groups PrimaryGroupID)" || erro "não consegui listar os números dos grupos (dscl); parei aqui"
  [ "$(awk -v g="$gid" '$2==g {print $1}' <<<"$membros")" = "$1" ] || erro "outro grupo usa o mesmo número do grupo $1 ($gid); confira à mão (parei aqui)"
}
grupos_fechados() { grupo_fechado "$PONTE" ""; grupo_fechado "$AGENTE" "$PONTE"; }
# Pastas pessoais: TODAS as casas cadastradas em /Users ficam fechadas para "outros"
# (a do agente fica 750, só dele e do grupo dele).
casas_de_users() {   # as MESMAS que a ponte prova: número ≥ 500 ou agente-*, onde estiverem (caminho EXATO, do plist)
  dscl -plist . -readall /Users RecordName UniqueID NFSHomeDirectory | /usr/bin/python3 -I -c '
import plistlib, sys
for d in plistlib.loads(sys.stdin.buffer.read()):
    n = d.get("dsAttrTypeStandard:RecordName") or [""]
    u = d.get("dsAttrTypeStandard:UniqueID") or []
    c = d.get("dsAttrTypeStandard:NFSHomeDirectory") or []
    nums = [int(x) for x in u if x.lstrip("-").isdigit()]
    if not (any(x >= 500 for x in nums) or any(str(x).startswith("agente-") for x in n)): continue
    # Conta elegível com cadastro ambíguo ou casa que não é caminho absoluto: para (Revisor r39).
    if len(u) != 1 or len(nums) != 1 or len(c) != 1 or not c[0].startswith("/") or "\n" in c[0]:
        sys.exit("uma conta do Mac tem cadastro de casa ambíguo ou inválido; confira à mão (parei)")
    if c[0] not in ("/", "/Users/Shared"): print(c[0])'
}
fechar_casas() {
  local lista
  # A lista primeiro (consulta que falha ou volta vazia = para; não vira "nada a fechar").
  lista="$(set -o pipefail; casas_de_users)" && [ -n "$lista" ] || erro "não consegui listar as pastas pessoais das contas; parei aqui"
  # Cada casa: caminho canônico (nenhum atalho em NENHUMA parte dele), aberta sem seguir
  # atalho, e o chmod é feito no descritor JÁ aberto (Revisor r34). Pasta que não existe: pula.
  /usr/bin/python3 -I -c '
import os, stat, sys
pular = sys.argv[1]
try: texto = sys.stdin.buffer.read().decode("utf-8")
except UnicodeDecodeError: sys.exit("caminho de casa com bytes que não são UTF-8; confira à mão")
for h in texto.split("\n"):
    if not h or h == pular: continue
    if not h.startswith("/"): sys.exit("caminho de casa inválido na lista; parei")
    if not os.path.lexists(h): continue
    if os.path.realpath(h) != h: sys.exit("uma das pastas pessoais cadastradas tem atalho no caminho; confira à mão (as casas: dscl . -list /Users NFSHomeDirectory)")
    # Componente por componente, cada um aberto a partir do anterior, sem seguir atalho.
    fd = os.open("/", os.O_RDONLY | os.O_DIRECTORY)
    try:
        for parte in [x for x in h.split("/") if x]:
            try: novo = os.open(parte, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW, dir_fd=fd)
            finally: os.close(fd)
            fd = novo
    except OSError as e:
        sys.exit("não consegui abrir uma das pastas pessoais cadastradas (%s); confira à mão" % (e.errno and __import__("errno").errorcode.get(e.errno, e.errno)))
    try:
        st = os.fstat(fd)
        if stat.S_IMODE(st.st_mode) & 0o007: os.fchmod(fd, stat.S_IMODE(st.st_mode) & ~0o007)
    finally: os.close(fd)
' "$CASA" <<<"$lista" || erro "não consegui fechar as pastas pessoais (veja a linha acima); parei aqui"
}
# A prova de que o agente não entra em nenhuma delas é da PONTE, em toda partida
# (inclusive no boot), com as permissões do agente: pasta aberta = a ponte não liga.
# Motor Claude: a ponte só aceita o Claude Code instalado pelo ADMINISTRADOR (npm em
# $CLAUDE_PREFIXO, tudo do root): o agente não pode mexer no programa que o cerca (Revisor r31-r33).
CLAUDE_PREFIXO="/Library/Escudeiro/claude"
CLAUDE_NPM="$CLAUDE_PREFIXO/lib/node_modules/@anthropic-ai/claude-code/bin/claude.exe"
claude_do_admin() {
  local r d
  r="$(/usr/bin/python3 -I -c 'import os,sys; print(os.path.realpath(sys.argv[1]))' "$CLAUDE_NPM" 2>/dev/null)" || return 1
  [ -f "$r" ] && [ -x "$r" ] || return 1
  d="$r"
  while :; do
    if [ -L "$d" ] || [ "$(stat -f '%u' "$d")" != 0 ] || [ $(( 0$(stat -f '%Lp' "$d") & 022 )) != 0 ] || ! sem_acl "$d"; then
      echo "   (a conferência do Claude falhou em: $d — tem de ser do root, sem escrita nem ACL para outros)" >&2
      return 1
    fi
    [ "$d" = / ] && return 0
    d="$(dirname "$d")"
  done
}
# acesso.json (quem pode falar com o agente): a MESMA regra da ponte e do pareamento (r52/r53):
# ID = número inteiro ou texto só de dígitos, conferido o TIPO antes de converter.
# 0 = alguém pareado · 1 = lista vazia · 2 = ilegível, fora do formato ou com entrada que não é
# ID · 3 = Node ausente ou falhou · 4 = não existe · 5 = existe mas não é arquivo comum (atalho,
# pasta, FIFO...). Nunca mostra o conteúdo.
acesso_estado() {
  local rc=0
  [ -n "$NODE" ] || return 3
  if [ -L "$DIR/acesso.json" ] || { [ -e "$DIR/acesso.json" ] && [ ! -f "$DIR/acesso.json" ]; }; then return 5; fi
  [ -e "$DIR/acesso.json" ] || return 4
  "$NODE" -e 'const fs=require("fs");const ok=x=>(typeof x==="number"&&Number.isSafeInteger(x))||(typeof x==="string"&&/^(0|-?[1-9]\d{0,19})$/.test(x));let d;try{d=JSON.parse(fs.readFileSync(process.argv[1],"utf8"))}catch{process.exit(2)}if(!d||!Array.isArray(d.permitidos)||!d.permitidos.every(ok))process.exit(2);process.exit(d.permitidos.length?0:1)' "$DIR/acesso.json" >/dev/null 2>&1 || rc=$?
  case "$rc" in 0|1|2) return "$rc" ;; *) return 3 ;; esac
}
pareado() { acesso_estado; }
casa_de() { dscl . -read "/Users/$1" NFSHomeDirectory 2>/dev/null | awk '{print $2}'; }

# Regras do sudo de uma conta, em inglês fixo (LC_ALL=C). Sai "NENHUMA", as
# linhas de regra, ou "ERRO" (consulta falhou = na dúvida, tem poder).
regras_sudo() {
  local out rc=0
  out="$(LC_ALL=C sudo -l -U "$1" 2>&1)" || rc=$?
  if grep -qE "^User [^ ]+ is not allowed to run sudo" <<<"$out"; then echo NENHUMA
  elif [ "$rc" != 0 ]; then echo ERRO
  elif grep -q "may run the following" <<<"$out"; then grep -E '^[[:space:]]+\(' <<<"$out" || echo ERRO
  else echo ERRO; fi
}
# Poderes de administrador: grupos conhecidos, UID 0 ou qualquer regra do sudo.
tem_poder() {
  local gs u
  # Consulta que falha ou volta vazia = na dúvida, tem poder.
  gs="$(id -Gn "$1" 2>/dev/null)" && [ -n "$gs" ] || return 0
  u="$(id -u "$1" 2>/dev/null)" && [ -n "$u" ] || return 0
  tr ' ' '\n' <<<"$gs" | grep -qxE 'admin|wheel|root|sudo' && return 0
  [ "$u" = 0 ] && return 0
  [ "$(regras_sudo "$1")" = NENHUMA ] || return 0
  return 1
}
# Conta dedicada: só os grupos permitidos (o próprio, os que o macOS põe em toda
# conta sem dar poder e, para a ponte, o do agente).
grupos_extras() {
  local conta="$1" g p ok gs; shift
  # Consulta que falha ou volta vazia não vira "nenhum grupo extra" (Revisor r25).
  gs="$(id -Gn "$conta" 2>/dev/null)" && [ -n "$gs" ] || { echo "(não deu para consultar os grupos de $conta)"; return 0; }
  for g in $gs; do
    ok=0
    [[ "$g" =~ ^(everyone|localaccounts|_lpoperator|com\.apple\.sharepoint\.group\.[0-9]+)$ ]] && ok=1
    for p in "$conta" "$@"; do [ "$g" = "$p" ] && ok=1; done
    [ "$ok" = 1 ] || echo "$g"
  done
}
# Resumo SEM os nomes dos grupos (eles podem carregar nome de pessoa ou de equipe, e a
# mensagem de erro costuma ir para quem ajuda): só a contagem e como ver à mão (Revisor r47).
grupos_resumo() {   # grupos_resumo "<saída de grupos_extras>" <conta>
  case "$1" in "(não deu"*) echo "grupos que não deu para consultar (veja com: id -Gn $2)" ;;
    *) echo "$(printf '%s\n' "$1" | grep -c .) grupo(s) além dos permitidos (veja com: id -Gn $2)" ;; esac
}
# A volta automática só guarda/restaura ponte a partir da 0.7.5 (a primeira do Mac
# com a marca de partida "pid N desde T" que este instalador confere). Compara pelo VERSAO.
PISO_VOLTA="0.7.5"
versao_ok() {   # versao_ok <arquivo VERSAO>: a linha inteira tem de ser X.Y.Z, >= PISO_VOLTA
  local v; v="$(head -n 1 "$1" 2>/dev/null | tr -d '\r')" || return 1
  [[ "$v" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || return 1
  # sort -V não existe no Mac antigo: compara número a número.
  local a b i
  for i in 1 2 3; do
    a="$(echo "$PISO_VOLTA" | cut -d. -f$i)"; b="$(echo "$v" | cut -d. -f$i)"
    [ "$b" -gt "$a" ] && return 0
    [ "$b" -lt "$a" ] && return 1
  done
  return 0
}
# Um número livre (de conta E de grupo) entre 450 e 499: abaixo de 500 a conta
# não aparece na tela de login.
numero_livre() {
  local n usados
  # Consulta que falhou NÃO vira "número livre": aborta.
  usados="$( { dscl . -list /Users UniqueID && dscl . -list /Groups PrimaryGroupID; } | awk '{print $2}')" || return 1
  [ -n "$usados" ] || return 1
  for n in $(seq 450 499); do
    grep -qx "$n" <<<"$usados" && continue
    echo "$n"; return 0
  done
  return 1
}
# Cria conta + grupo do mesmo nome, escondida e sem senha (ninguém entra nela).
criar_conta() {   # criar_conta <nome> <casa> <shell> <descrição>
  local n
  n="$(numero_livre)" || erro "não achei um número livre entre 450 e 499 para a conta $1"
  existe_grupo "$1" && erro "já existe um grupo $1 sem a conta $1; confira à mão (dscl . -read /Groups/$1)"
  dscl . -create "/Groups/$1"
  dscl . -create "/Groups/$1" PrimaryGroupID "$n"
  dscl . -create "/Groups/$1" RealName "$4"
  dscl . -create "/Groups/$1" Password '*'
  dscl . -create "/Users/$1"
  dscl . -create "/Users/$1" UniqueID "$n"
  dscl . -create "/Users/$1" PrimaryGroupID "$n"
  dscl . -create "/Users/$1" UserShell "$3"
  dscl . -create "/Users/$1" NFSHomeDirectory "$2"
  dscl . -create "/Users/$1" RealName "$4"
  dscl . -create "/Users/$1" Password '*'
  dscl . -create "/Users/$1" IsHidden 1
}
# Copia um ponte.env trocando o valor das linhas CHAVE= pedidas (pares chave valor),
# em UTF-8. Valor vazio deixa a linha como está. Grava num provisório e troca no fim.
trocar_env() {   # trocar_env <origem> <destino> CHAVE valor [CHAVE valor ...]
  /usr/bin/python3 -I -c '
import os, re, sys, tempfile
orig, dest, pares = sys.argv[1], sys.argv[2], sys.argv[3:]
valores = {pares[i]: pares[i + 1] for i in range(0, len(pares), 2) if pares[i + 1] != ""}
for v in valores.values():
    if "\n" in v or "\r" in v:
        sys.exit("valor com quebra de linha")
with open(orig, encoding="utf-8") as f:
    linhas = f.read().split("\n")
for i, l in enumerate(linhas):
    m = re.match(r"^\s*([A-Z_]+)\s*=", l)
    if m and m.group(1) in valores:
        linhas[i] = m.group(1) + "=" + valores[m.group(1)]
fd, tmp = tempfile.mkstemp(dir=os.path.dirname(dest), prefix=".ponte.env.")
with os.fdopen(fd, "w", encoding="utf-8") as f:
    f.write("\n".join(linhas))
os.replace(tmp, dest)
' "$@"
}
# Serviço carregado, ausente, ou consulta que falhou (= erro, nunca "ausente").
# estado_servico: imprime carregado | ausente | erro (nunca sai do script).
estado_servico() {
  local out rc=0
  out="$(launchctl print "system/$ROTULO" 2>&1)" || rc=$?
  if [ "$rc" = 0 ]; then echo carregado
  elif grep -qi "could not find service" <<<"$out"; then echo ausente
  else echo erro; fi
}
servico_carregado() {   # 0 = carregado, 1 = ausente; consulta que falhou = erro (sai)
  case "$(estado_servico)" in carregado) return 0 ;; ausente) return 1 ;; esac
  erro "não consegui consultar o serviço $ROTULO (launchctl print)"
}
# O serviço CARREGADO é a nossa ponte? Pelo programa em execução: uma linha de
# argumento exatamente igual ao caminho da ponte (saída inteira capturada, status conferido).
servico_e_nosso() {
  local out rc=0
  out="$(launchctl print "system/$ROTULO" 2>&1)" || rc=$?
  [ "$rc" = 0 ] || return 1
  # No bloco "arguments = { ... }": o 5º argumento é o caminho da ponte; e a conta do
  # serviço ("username = ") é a da ponte; e o arquivo dele ("path = ") é o nosso.
  # O bloco "arguments = { ... }" INTEIRO tem de ser igual aos argumentos do nosso
  # plist em disco (que o remover/ligar conferem campo a campo), o programa tem de
  # ser /bin/sh, a conta a da ponte e o arquivo o nosso.
  local carregados esperados usuario caminho programa
  carregados="$(awk '/^\targuments = \{$/{f=1;next} f&&/^\t\}$/{exit} f{sub(/^[[:space:]]+/,""); print}' <<<"$out")"
  esperados="$(/usr/bin/python3 -I -c 'import plistlib,sys; print("\n".join(plistlib.load(open(sys.argv[1],"rb"))["ProgramArguments"]))' "$PLIST" 2>/dev/null)" || return 1
  programa="$(awk -F' = ' '/^\tprogram = /{print $2; exit}' <<<"$out")"
  usuario="$(awk -F' = ' '/^\tusername = /{print $2; exit}' <<<"$out")"
  caminho="$(awk -F' = ' '/^\tpath = /{print $2; exit}' <<<"$out")"
  [ -n "$carregados" ] && [ "$carregados" = "$esperados" ] && [ "$programa" = /bin/sh ] \
    && [ "$(sed -n 1p <<<"$esperados")" = /bin/sh ] && [ "$(sed -n 5p <<<"$esperados")" = "$DIR/ponte.mjs" ] \
    && [ "$usuario" = "$PONTE" ] && [ "$caminho" = "$PLIST" ]
}
pid_servico() { { launchctl print "system/$ROTULO" 2>/dev/null || true; } | awk '$1=="pid" && $2=="=" {print $3; exit}'; }

acha_codex() {
  local c
  for c in /usr/local/lib/node_modules/@openai/codex/bin/codex.js /opt/homebrew/lib/node_modules/@openai/codex/bin/codex.js; do
    [ -f "$c" ] && { echo "$c"; return 0; }
  done
  return 0
}

# Só Mac com contas LOCAIS: com diretório de rede/empresa (Active Directory, LDAP), as
# conferências de número, grupo e identidade não conseguem cobrir tudo. A política de
# busca EFETIVA tem de ser só o diretório local.
so_contas_locais() {
  local sp
  sp="$(dscl -plist /Search -read / SearchPath 2>/dev/null | /usr/bin/python3 -I -c '
import plistlib, sys
print("\n".join(plistlib.loads(sys.stdin.buffer.read())["dsAttrTypeStandard:SearchPath"]))')" && [ -n "$sp" ] \
    || erro "não consegui ler a política de busca de contas do Mac (dscl /Search); nada foi mudado"
  [ "$sp" = /Local/Default ] \
    || erro "este Mac usa outros diretórios de contas além do local (veja com: dscl /Search -read / SearchPath). O Escudeiro só funciona com contas locais; nada foi mudado"
  return 0
}
# A pasta base e as contas locais, antes de qualquer ação (Revisor r23/r26).
so_contas_locais
base_conferida
# Antes de entregar um segredo ou ligar: as contas e os grupos são os do Escudeiro
# (marca/identificador) E nenhuma das duas contas ganhou poder (grupo ou sudo) depois
# do preparar. O identificador não muda quando a conta ganha poder: as duas coisas.
contas_seguras() {   # contas_seguras <o que ia fazer>
  local X R
  contas_conferidas
  uid_confere "$PONTE"; uid_confere "$AGENTE"   # números só delas (as permissões de dono vão por número)
  grupos_fechados
  tem_poder "$AGENTE" && erro "a conta $AGENTE ganhou poderes de administrador (grupo ou regra do sudo); tire antes de $1"
  X="$(grupos_extras "$AGENTE")"; [ -z "$X" ] || erro "a conta $AGENTE entrou em $(grupos_resumo "$X" "$AGENTE"); tire antes de $1: sudo dseditgroup -o edit -d $AGENTE -t user <grupo>"
  X="$(grupos_extras "$PONTE" "$AGENTE")"; [ -z "$X" ] || erro "a conta $PONTE entrou em $(grupos_resumo "$X" "$PONTE"); tire antes de $1: sudo dseditgroup -o edit -d $PONTE -t user <grupo>"
  R="$(regras_sudo "$PONTE")"
  if [ "$(id -u "$PONTE" 2>/dev/null || echo 0)" = 0 ] || id -Gn "$PONTE" | tr ' ' '\n' | grep -qxE 'admin|wheel|root|sudo' || [ "$R" = ERRO ] || grep -vqE "^[[:space:]]+\($AGENTE\) NOPASSWD: ALL\$" <<<"$R"; then
    erro "a conta $PONTE tem poderes além da regra da ponte; confira /etc/sudoers.d e os grupos dela"
  fi
}

# ── token-bot: o token do BotFather no ponte.env, sem aparecer na tela ───────
# Sem editor: o nano pelo sudo roda sem UTF-8 e estraga o emoji e os acentos do
# arquivo. O token é lido sem eco e vai ao Python do root pela entrada padrão.
# chave-groq: o mesmo, para a chave do áudio (GROQ_API_KEY).
if [ "$ACAO" = token-bot ] || [ "$ACAO" = chave-groq ]; then
  [ -f "$DIR/ponte.env" ] || erro "rode antes o preparar"
  contas_seguras "guardar o segredo"   # o ponte.env fica legível pelo grupo da ponte
  if [ "$ACAO" = token-bot ]; then
    CHAVE_ENV=TELEGRAM_BOT_TOKEN; FORMATO='^[0-9]{5,}:[A-Za-z0-9_-]{20,}$'
    echo "Cole o token do BotFather (algo como 1234567890:AAH...) e aperte Enter."
  else
    CHAVE_ENV=GROQ_API_KEY; FORMATO='^gsk_[A-Za-z0-9_-]{20,}$'
    echo "Cole a chave da Groq (começa com gsk_) e aperte Enter."
  fi
  echo "Ela não aparece enquanto você cola."
  IFS= read -r -s TOKEN_BOT || true
  echo
  TOKEN_BOT="$(printf '%s' "$TOKEN_BOT" | tr -d '[:space:]')"
  [[ "$TOKEN_BOT" =~ $FORMATO ]] || erro "isso não parece o que foi pedido; nada foi gravado"
  # O token vai pela entrada padrão (nunca na linha de comando, que o "ps" mostra).
  printf '%s' "$TOKEN_BOT" | /usr/bin/python3 -I -c '
import os, re, sys, tempfile
tok, dest, chave = sys.stdin.read().strip(), sys.argv[1], sys.argv[2]
with open(dest, encoding="utf-8") as f:
    linhas = f.read().split("\n")
achou = False
for i, l in enumerate(linhas):
    if re.match(r"^\s*" + chave + r"\s*=", l):
        linhas[i] = chave + "=" + tok; achou = True
if not achou:
    linhas.append(chave + "=" + tok)
fd, tmp = tempfile.mkstemp(dir=os.path.dirname(dest), prefix=".ponte.env.")
with os.fdopen(fd, "w", encoding="utf-8") as f:
    f.write("\n".join(linhas))
os.replace(tmp, dest)
' "$DIR/ponte.env" "$CHAVE_ENV" || erro "não consegui gravar em $DIR/ponte.env"
  unset TOKEN_BOT
  chown root:"$PONTE" "$DIR/ponte.env"; chmod 640 "$DIR/ponte.env"
  ok "$CHAVE_ENV guardado em $DIR/ponte.env (só a conta $PONTE lê)"
  exit 0
fi

# ── token-claude: o login do Claude na conta escondida ───────────────────────
# A conta escondida não tem o Chaveiro do macOS aberto (ninguém faz login na tela
# dela), e o "claude auth login" não consegue guardar o login. O caminho oficial
# para máquina sem tela é o token de longa duração do "claude setup-token"
# (vale 1 ano). Ele é digitado aqui sem aparecer na tela, vai pela entrada padrão
# (nunca na linha de comando, que outras contas veem no "ps") e é gravado pela
# PRÓPRIA conta do agente no ~/.claude/settings.json dela (0600, campo env).
if [ "$ACAO" = token-claude ]; then
  # Versão SIMPLES: guarda o
  # token novo e confere que o Claude responde. Sem cópia, sem marca, sem volta
  # automática: token ruim = o agente fica sem responder até colar um bom.
  contas_seguras "guardar o login"   # o token vai para um processo da ponte que age como o agente
  claude_do_admin || erro "falta o Claude Code do administrador (tudo do root): sudo -H npm install -g --prefix $CLAUDE_PREFIXO @anthropic-ai/claude-code"
  [ -f "$DIR/ponte.mjs" ] && [ -f "$DIR/ponte.env" ] || erro "rode antes o preparar (a conferência usa a ponte)"
  # Com a ponte DESLIGADA (a conferência não disputa a conta do agente com uma conversa).
  if servico_carregado; then
    erro "desligue a ponte antes de trocar o login: sudo launchctl bootout system/$ROTULO ; depois rode o token-claude e, no fim, o ligar"
  fi
  echo "Cole o token do 'claude setup-token' (começa com sk-ant-oat) e aperte Enter."
  echo "Ele não aparece enquanto você cola."
  IFS= read -r -s TOKEN_CLAUDE || true
  echo
  TOKEN_CLAUDE="$(printf '%s' "$TOKEN_CLAUDE" | tr -d '[:space:]')"
  [[ "$TOKEN_CLAUDE" =~ ^sk-ant-oat[0-9]{2}-[A-Za-z0-9_-]{20,}$ ]] || erro "isso não parece um token do claude setup-token (começa com sk-ant-oat); nada foi gravado"
  # O token tem uns 108 caracteres e costuma quebrar em 2 ou 3 linhas na tela:
  # copiado só em parte, ele é recusado pela Anthropic (erro 401).
  [ "${#TOKEN_CLAUDE}" -ge 90 ] || erro "o token colado tem só ${#TOKEN_CLAUDE} caracteres (o inteiro tem uns 108): parece que faltou um pedaço. Nada foi gravado; copie de novo, todas as linhas"
  # A PONTE grava e confere, com a trava dela (exclusão mútua com uma ponte que tente
  # ligar no meio): o token vai pela entrada padrão; ela grava PELA conta do agente
  # (temporário de nome fixo, bloqueado pela cerca, → rename) e confere o login.
  printf '%s' "$TOKEN_CLAUDE" | sudo -u "$PONTE" -H "$NODE" "$DIR/ponte.mjs" --guardar-token-claude \
    || { unset TOKEN_CLAUDE; erro "o login NÃO ficou valendo (leia a linha acima). Gere outro token com o setup-token e rode o token-claude de novo"; }
  unset TOKEN_CLAUDE
  ok "login do Claude guardado na conta $AGENTE (só ela lê) e respondendo."
  echo "   Primeira vez? Rode também a prova de segurança (uma vez): sudo -u $PONTE -H $NODE $DIR/ponte.mjs --provar-claude"
  echo "   Depois: sudo bash mac/instalar-agente.sh ligar $NOME"
  exit 0
fi

# ── remover: desliga e apaga as contas (a memória só com --apagar-memoria) ──
if [ "$ACAO" = remover ]; then
  # Só mexe no que é do Escudeiro (Revisor r9-r11): as duas contas e os dois grupos
  # têm de ter a marca EXATA (a conta do agente também, mesmo quando é preservada:
  # os processos dela são derrubados). Serviço e regra do sudo, só os nossos, pelo
  # conteúdo. Pastas, só com o dono certo e sem atalho. Tudo conferido ANTES.
  for par in "$PONTE|$MARCA_PONTE" "$AGENTE|$MARCA_AGENTE"; do
    c="${par%%|*}"; m="${par#*|}"
    if existe_conta "$c" && ! e_nossa Users "$c" "$m"; then erro "a conta $c não é do Escudeiro (nome completo diferente de \"$m\"); nada foi apagado"; fi
    if existe_grupo "$c" && ! e_nossa Groups "$c" "$m"; then erro "o grupo $c não é do Escudeiro; nada foi apagado"; fi
  done
  # O número de cada conta, conferido ANTES de parar qualquer coisa: é por ele que a
  # sessão de sistema é desmontada e os processos são derrubados.
  UID_PONTE=""; UID_AGENTE=""
  if existe_conta "$PONTE"; then uid_confere "$PONTE"; UID_PONTE="$UID_OK"; fi
  if existe_conta "$AGENTE"; then uid_confere "$AGENTE"; UID_AGENTE="$UID_OK"; fi
  if [ -e "$PLIST" ] || [ -L "$PLIST" ]; then
    [ -f "$PLIST" ] && [ ! -L "$PLIST" ] \
      && [ "$(plutil -extract Label raw -o - "$PLIST" 2>/dev/null)" = "$ROTULO" ] \
      && [ "$(plutil -extract UserName raw -o - "$PLIST" 2>/dev/null)" = "$PONTE" ] \
      && [ "$(plutil -extract ProgramArguments.4 raw -o - "$PLIST" 2>/dev/null)" = "$DIR/ponte.mjs" ] \
      || erro "$PLIST não é o serviço do Escudeiro para $NOME; nada foi apagado"
  fi
  if [ -e "$SUD" ] || [ -L "$SUD" ]; then
    ESPERADO="$(printf 'Defaults:%s !use_pty, umask=0027, umask_override\n%s ALL=(%s) NOPASSWD: ALL' "$PONTE" "$PONTE" "$AGENTE")"
    [ -f "$SUD" ] && [ ! -L "$SUD" ] && [ "$(cat "$SUD")" = "$ESPERADO" ] || erro "$SUD não é exatamente a regra do Escudeiro; nada foi apagado"
  fi
  confere_pasta() {   # confere_pasta <pasta> <dono>: não existe, ou é pasta comum desse dono
    [ ! -e "$1" ] && [ ! -L "$1" ] && return 0
    [ -d "$1" ] && [ ! -L "$1" ] && [ "$(stat -f '%Su' "$1")" = "$2" ] || erro "$1 não é a pasta esperada (dono $2, sem atalho); nada foi apagado"
  }
  confere_pasta "$DIR" root; confere_pasta "$CASA_PONTE" "$PONTE"; confere_pasta "$ENTRADA" "$PONTE"; confere_pasta "$LOG_PASTA" "$PONTE"
  if [ "$APAGAR_MEMORIA" = 1 ] && { [ -e "$CASA" ] || [ -L "$CASA" ]; }; then
    existe_conta "$AGENTE" && [ "$(casa_de "$AGENTE")" = "$CASA" ] || erro "$CASA não confere com o cadastro da conta $AGENTE; nada foi apagado"
    confere_pasta "$CASA" "$AGENTE"
  fi
  # 1. Serviço: o que está CARREGADO tem de ser o nosso (pelo programa em execução,
  #    não só pelo arquivo em disco); depois para e CONFERE.
  if servico_carregado; then
    servico_e_nosso || erro "o serviço carregado $ROTULO não é a ponte do Escudeiro para $NOME (ou não deu para confirmar); nada foi apagado"
  fi
  if servico_carregado; then
    launchctl bootout "system/$ROTULO" 2>/dev/null || true
    for i in $(seq 1 30); do servico_carregado || break; sleep 1; done
    servico_carregado && erro "a ponte não parou em 30 s; nada foi apagado. Tente de novo"
  fi
  # 2. Processos: primeiro a PONTE (que pode lançar o agente), depois o agente.
  #    pgrep: 1 = nenhum processo; qualquer outro código = não deu para confirmar.
  #    Antes do pkill, desmonta a sessão de sistema da conta (launchctl user/<número>):
  #    sem isso, o macOS ressuscita na hora processos de sistema dela (o distnoted,
  #    num teste real) e o pgrep acusa, mesmo com tudo parado. O número foi conferido acima.
  for par in "$PONTE|$UID_PONTE" "$AGENTE|$UID_AGENTE"; do
    c="${par%%|*}"; u="${par#*|}"
    existe_conta "$c" || continue
    uid_confere "$c"   # de novo, completo, logo antes de agir pelo número
    [ -n "$u" ] && [ "$UID_OK" = "$u" ] || erro "o número da conta $c mudou durante o remover; nada mais foi apagado. Confira à mão"
    launchctl bootout "user/$u" >/dev/null 2>&1 || true
    pkill -KILL -u "$u" 2>/dev/null || true
    sleep 1
    rc=0; pgrep -u "$u" >/dev/null 2>&1 || rc=$?
    [ "$rc" = 1 ] || erro "não consegui confirmar que a conta $c parou; nada mais foi apagado. Reinicie o Mac e rode de novo"
  done
  # 3. Só agora os arquivos (a regra do sudo primeiro: a ponte perde o poder de agir como o agente).
  rm -f "$SUD" "$PLIST"
  rm -rf "$DIR" "$CASA_PONTE" "$ENTRADA" "$LOG_PASTA"
  # Registros de erro dos formatos antigos (em /Library/Logs): só se forem da ponte.
  LEGADO="$LOGS_ANTIGO/ponte-$NOME.log"
  for f in "$LEGADO" "$LEGADO.1"; do
    if [ -f "$f" ] && [ ! -L "$f" ] && [ "$(stat -f '%Su' "$f")" = "$PONTE" ]; then rm -f "$f"; fi
  done
  L="$LOGS_ANTIGO/ponte-$NOME"
  if [ -d "$L" ] && [ ! -L "$L" ] && [ "$(stat -f '%Su' "$L")" = "$PONTE" ]; then rm -rf "$L"; fi
  rmdir "$LOGS_ANTIGO" 2>/dev/null || true   # a pasta comum só sai se ficou vazia
  if [ "$APAGAR_MEMORIA" = 1 ] && [ -d "$CASA" ]; then rm -rf "$CASA"; fi
  # 4. As contas. Apagar conta é mais protegido que criar: por SSH, o macOS só deixa
  # se a "Sessão Remota" tiver acesso total ao disco. Falhou? Explica (o que sobra
  # fica inerte: sem senha, sem serviço) e dá para rodar o remover de novo.
  SOBROU=""
  apagar_reg() { if "existe_$1" "$2"; then dscl . -delete "/$3/$2" >/dev/null 2>&1 || SOBROU="$SOBROU $2"; fi; }
  apagar_reg conta "$PONTE" Users; apagar_reg grupo "$PONTE" Groups
  if [ "$APAGAR_MEMORIA" = 1 ]; then apagar_reg conta "$AGENTE" Users; apagar_reg grupo "$AGENTE" Groups; fi
  if [ -n "$SOBROU" ]; then
    echo "⚠️  O macOS não deixou apagar:$SOBROU" >&2
    echo "   O resto foi apagado, e o que sobrou fica inerte (sem senha, sem serviço, ninguém entra)." >&2
    echo "   Se você entrou por SSH: Ajustes do Sistema → Geral → Compartilhamento → Sessão Remota (ⓘ) →" >&2
    echo "   ligue \"Permitir acesso total ao disco para usuários remotos\", rode este remover de novo e DESLIGUE a opção." >&2
    echo "   Na frente do Mac: dê \"Acesso Total ao Disco\" ao Terminal (Privacidade e Segurança) e rode de novo." >&2
    exit 1
  fi
  # A marca guardada sai junto com a conta (a do agente fica, se a conta ficou).
  rm -f "$BASE/.marca-$PONTE"
  if [ "$APAGAR_MEMORIA" = 1 ]; then rm -f "$BASE/.marca-$AGENTE"; fi
  rmdir "$BASE" 2>/dev/null || true   # a pasta comum só sai se ficou vazia
  if [ "$APAGAR_MEMORIA" = 1 ]; then
    ok "agente $NOME removido, com a memória e os logins da conta $AGENTE"
  else
    ok "ponte de $NOME removida. A conta $AGENTE e a memória ($PASTA) ficaram; para apagar tudo: sudo bash mac/instalar-agente.sh remover $NOME --apagar-memoria"
  fi
  exit 0
fi

if [ "$ACAO" = preparar ]; then
  # ── O que precisa estar instalado ─────────────────────────────────────────
  [[ "$MOTOR" =~ ^(codex|claude)$ ]] || erro "escolha o motor: --motor codex (ChatGPT) ou --motor claude (Claude)"
  [ -n "$NODE" ] || erro "falta o Node: instale o Node 22 LTS pelo instalador oficial (nodejs.org)"
  case "$NODE" in /Users/*) erro "o Node está dentro de uma pasta pessoal (veja com: command -v node); as contas escondidas não chegam lá. Instale o Node pelo instalador oficial (nodejs.org) ou pelo Homebrew" ;; esac
  CODEX_JS=""
  if [ "$MOTOR" = codex ]; then
    CODEX_JS="$(acha_codex)"
    [ -n "$CODEX_JS" ] || erro "falta o Codex para todas as contas (em /usr/local): sudo -H npm install -g --prefix /usr/local @openai/codex@0.172.0"
  fi
  if [ "$MOTOR" = claude ]; then
    claude_do_admin || erro "falta o Claude Code do administrador (em $CLAUDE_PREFIXO, tudo do root): sudo -H npm install -g --prefix $CLAUDE_PREFIXO @anthropic-ai/claude-code"
  fi
  [ -f "$PACOTE/codex/ponte/ponte.mjs" ] && [ -d "$PACOTE/modelo" ] && [ -f "$PACOTE/ferramentas/gerar-manuais.py" ] \
    || erro "rode de dentro da pasta do Escudeiro (não achei codex/ponte/, modelo/ e ferramentas/gerar-manuais.py)"
  /usr/bin/python3 -c 'import sys; sys.exit(0 if sys.version_info >= (3, 9) else 1)' 2>/dev/null \
    || erro "falta o Python 3 (vem com as Ferramentas de Linha de Comando): xcode-select --install"
  grep -qE '^#includedir /private/etc/sudoers.d|^@includedir /private/etc/sudoers.d' /etc/sudoers \
    || erro "o /etc/sudoers deste Mac não lê a pasta /etc/sudoers.d; confira à mão antes de seguir"

  # ponte.env que já existe: nunca é sobrescrito, e o motor que vale é o de lá.
  # Conferido ANTES de mexer em qualquer coisa (Revisor r9).
  if [ -f "$DIR/ponte.env" ]; then
    ATUAL="$("$NODE" -e '
      const fs=require("fs");let v="";
      for (const l of fs.readFileSync(process.argv[1],"utf8").split(/\r?\n/)) {
        const m=l.match(/^\s*([A-Z_]+)\s*=\s*(.*?)\s*$/); if (m && m[1]==="MOTOR") v=m[2].replace(/^"(.*)"$/,"$1"); }
      process.stdout.write((v||"codex").trim().toLowerCase());' "$DIR/ponte.env")" || erro "não consegui ler $DIR/ponte.env (nada foi mudado)"
    case "$ATUAL" in codex|claude) ;; *) erro "a linha MOTOR= do $DIR/ponte.env não é codex nem claude; corrija à mão e rode de novo" ;; esac
    [ "$ATUAL" = "$MOTOR" ] || erro "o ponte.env que já existe usa MOTOR=$ATUAL, e você pediu --motor $MOTOR. Trocar de motor é decisão de quem administra: edite a linha MOTOR= do $DIR/ponte.env e rode de novo"
  fi

  # Contas e grupos que já existem têm de ser DO ESCUDEIRO (a marca exata), antes
  # de qualquer mudança (Revisor r11).
  for par in "$PONTE|$MARCA_PONTE" "$AGENTE|$MARCA_AGENTE"; do
    c="${par%%|*}"; m="${par#*|}"
    if existe_conta "$c" && ! e_nossa Users "$c" "$m"; then erro "já existe uma conta $c que não é do Escudeiro (o nome completo não é \"$m\"); escolha outro nome"; fi
    if existe_grupo "$c" && ! e_nossa Groups "$c" "$m"; then erro "já existe um grupo $c que não é do Escudeiro; escolha outro nome"; fi
  done

  # ── As duas contas ───────────────────────────────────────────────────────
  install -d -o root -g wheel -m 755 "$BASE"
  [ ! -L "$BASE" ] && [ "$(stat -f '%u:%Lp' "$BASE")" = "0:755" ] || erro "$BASE não é uma pasta do root (755); confira à mão"
  existe_conta "$PONTE" || criar_conta "$PONTE" "$CASA_PONTE" /usr/bin/false "$MARCA_PONTE"
  NOVA_CONTA=0
  if ! existe_conta "$AGENTE"; then
    criar_conta "$AGENTE" "$CASA" /bin/zsh "$MARCA_AGENTE"
    NOVA_CONTA=1
  fi
  [ "$(casa_de "$AGENTE")" = "$CASA" ] || erro "a conta $AGENTE já existe com outra pasta pessoal; escolha outro nome"
  [ "$(casa_de "$PONTE")" = "$CASA_PONTE" ] || erro "a conta $PONTE já existe com outra pasta pessoal; escolha outro nome"
  # Números só delas, ANTES de mexer em casas, grupos ou marcas (as permissões de dono vão por número).
  uid_confere "$PONTE"; uid_confere "$AGENTE"
  # Casas: a da ponte é do root por cima (BASE) e só dela por dentro; a do agente, só dele (e do grupo).
  install -d -o "$PONTE" -g "$PONTE" -m 700 "$CASA_PONTE"
  if [ ! -e "$CASA" ] && [ ! -L "$CASA" ]; then install -d -o "$AGENTE" -g "$AGENTE" -m 750 "$CASA"; fi
  [ -d "$CASA" ] && [ ! -L "$CASA" ] && [ "$(stat -f '%Su' "$CASA")" = "$AGENTE" ] || erro "$CASA não é uma pasta comum da conta $AGENTE"
  # Antes de abrir a casa ao grupo: os grupos conferidos, o grupo da pasta É o do agente
  # e sem ACL (Revisor r30).
  grupos_fechados
  chgrp "$AGENTE" "$CASA"
  sem_acl "$CASA" || erro "$CASA tem ACL (permissões extras); confira à mão: ls -lde $CASA (parei aqui)"
  [ "$(stat -f '%Sg' "$CASA")" = "$AGENTE" ] || erro "o grupo de $CASA não é $AGENTE; confira à mão (parei aqui)"
  chmod 750 "$CASA"
  # A ponte pode ter UMA regra do sudo: a nossa, para agir como o agente. Qualquer outra = poder demais.
  R_PONTE="$(regras_sudo "$PONTE")"
  if id -Gn "$PONTE" | tr ' ' '\n' | grep -qxE 'admin|wheel|root|sudo' || [ "$(id -u "$PONTE")" = 0 ] \
     || [ "$R_PONTE" = ERRO ] || { [ "$R_PONTE" != NENHUMA ] && grep -vqE "^[[:space:]]+\($AGENTE\) NOPASSWD: ALL\$" <<<"$R_PONTE"; }; then
    erro "a conta $PONTE tem poderes de administrador (grupo ou regra do sudo além da nossa); tire antes de seguir"
  fi
  tem_poder "$AGENTE" && erro "a conta $AGENTE tem poderes de administrador (grupo ou regra do sudo); tire antes de seguir"
  X="$(grupos_extras "$AGENTE")"; [ -z "$X" ] || erro "a conta $AGENTE está em $(grupos_resumo "$X" "$AGENTE"); ela tem de ser dedicada: sudo dseditgroup -o edit -d $AGENTE -t user <grupo>"
  dseditgroup -o edit -a "$PONTE" -t user "$AGENTE"   # a ponte entra na pasta do agente (lê a memória)
  X="$(grupos_extras "$PONTE" "$AGENTE")"; [ -z "$X" ] || erro "a conta $PONTE está em $(grupos_resumo "$X" "$PONTE"); ela tem de ser dedicada: sudo dseditgroup -o edit -d $PONTE -t user <grupo>"
  # Conferidas como nossas (ou recém-criadas): guarda o identificador e devolve a
  # marca no nome completo, se a atualização do macOS a tirou.
  guardar_marca "$PONTE" "$MARCA_PONTE"; guardar_marca "$AGENTE" "$MARCA_AGENTE"
  # O grupo da ponte (que vai ler os segredos) só com ela, ANTES de qualquer chown do ponte.env.
  grupos_fechados
  ok "contas escondidas $PONTE (ponte) e $AGENTE (agente), sem poderes de administrador"

  # ── Pastas pessoais fechadas: a de quem está instalando e as outras ──────
  # No Mac, a pasta pessoal nasce aberta para leitura (755). As contas escondidas
  # não podem passear por ela.
  # Só as casas cadastradas no macOS (não qualquer pasta de /Users), sem seguir atalho.
  # Caminho inteiro (pode ter espaço): tira só o 1º campo (o nome da conta).
  fechar_casas
  ok "pastas pessoais (em /Users) fechadas para as outras contas"

  # ── A regra do sudo: a ponte (e só ela) age como o agente ───────────────
  # umask 0027: o que o motor cria (a resposta, a memória) fica legível pelo
  # grupo do agente, onde está a ponte. !use_pty: sem terminal de mentira no meio.
  printf 'Defaults:%s !use_pty, umask=0027, umask_override\n%s ALL=(%s) NOPASSWD: ALL\n' "$PONTE" "$PONTE" "$AGENTE" > "$SUD.tmp"
  chmod 440 "$SUD.tmp"; chown root:wheel "$SUD.tmp"
  /usr/sbin/visudo -cf "$SUD.tmp" >/dev/null || { rm -f "$SUD.tmp"; erro "a regra do sudo saiu inválida"; }
  mv "$SUD.tmp" "$SUD"
  ok "regra do sudo em $SUD"

  # Pasta dos registros de erro do serviço: conferida ANTES de parar a ponte (Revisor r19).
  [ ! -L "$LOG_PASTA" ] || erro "$LOG_PASTA é um atalho; confira à mão"
  install -d -o "$PONTE" -g "$PONTE" -m 700 "$LOG_PASTA"
  [ -d "$LOG_PASTA" ] && [ ! -L "$LOG_PASTA" ] && [ "$(stat -f '%Su:%Lp' "$LOG_PASTA")" = "$PONTE:700" ] || erro "$LOG_PASTA não é uma pasta da conta $PONTE (700); confira à mão"
  # Serviço ainda carregado (preparar de novo, ex.: atualização ou outro Node)?
  # Para ANTES de trocar qualquer arquivo que ele roda (Revisor r17/r18): conferido
  # contra o plist ATUAL, que é o que ele carregou. O "ligar" sobe o serviço novo.
  if servico_carregado; then
    servico_e_nosso || erro "o serviço carregado $ROTULO não é a ponte do Escudeiro para $NOME (ou não deu para confirmar); não mexi nele"
    # O aviso é armado ANTES do bootout e vale assim que o pedido de parada é aceito
    # (Revisor r20): uma consulta que falhe depois também avisa.
    trap 'aviso_desligada $?' EXIT
    launchctl bootout "system/$ROTULO" 2>/dev/null || erro "não consegui parar a ponte que estava rodando (nada da ponte foi trocado)"
    DESLIGOU=1
    for i in $(seq 1 30); do servico_carregado || break; sleep 1; done
    if servico_carregado; then erro "a ponte que estava rodando não parou em 30 s (nada da ponte foi trocado); tente de novo"; fi
    ok "a ponte que estava rodando foi desligada; ela volta no \"ligar\""
  fi
  # ── A ponte em /Library/Escudeiro (do root; a conta da ponte só lê) ──────
  install -d -o root -g wheel -m 755 "$DIR"
  # Atualização: a ponte que estava rodando fica guardada como .anterior (mesmas
  # regras do instalador do Linux: um .anterior existente não é trocado; só
  # versão >= PISO_VOLTA; o par só vale completo).
  if [ -f "$DIR/ponte.mjs.anterior" ] && [ ! -f "$DIR/VERSAO.anterior" ]; then rm -f "$DIR/ponte.mjs.anterior"; fi
  rm -f "$DIR/ponte.mjs.anterior.novo" "$DIR/VERSAO.anterior.novo"
  if [ -f "$DIR/ponte.mjs" ] && [ ! -f "$DIR/ponte.mjs.anterior" ] && ! cmp -s "$DIR/ponte.mjs" "$PACOTE/codex/ponte/ponte.mjs" \
     && versao_ok "$DIR/VERSAO"; then
    install -o root -g wheel -m 644 "$DIR/ponte.mjs" "$DIR/ponte.mjs.anterior.novo"
    install -o root -g wheel -m 644 "$DIR/VERSAO" "$DIR/VERSAO.anterior.novo"
    mv -f "$DIR/VERSAO.anterior.novo" "$DIR/VERSAO.anterior"
    mv -f "$DIR/ponte.mjs.anterior.novo" "$DIR/ponte.mjs.anterior"
    ok "a ponte anterior ficou guardada (volta sozinha se a nova falhar ao ligar)"
  fi
  install -o root -g wheel -m 644 "$PACOTE/codex/ponte/ponte.mjs" "$PACOTE/codex/ponte/VERSAO" "$PACOTE/codex/ponte/ponte.env.exemplo" "$DIR/"
  install -d -o "$PONTE" -g "$PONTE" -m 700 "$DIR/estado"
  # Conta do agente criada AGORA = agente novo, ainda sem dona (ver o instalador do Linux).
  if [ "$NOVA_CONTA" = 1 ]; then
    install -o "$PONTE" -g "$PONTE" -m 600 /dev/null "$DIR/estado/primeiro-pareamento"
  fi
  install -d -o "$PONTE" -g "$AGENTE" -m 730 "$DIR/respostas"
  if [ ! -f "$DIR/ponte.env" ]; then
    # Pelo Python, em UTF-8 explícito: o emoji da reação e os acentos passam
    # inteiros (o sed e o nano, pelo sudo, rodam sem UTF-8 e estragam).
    trocar_env "$PACOTE/codex/ponte/ponte.env.exemplo" "$DIR/ponte.env" \
      PASTA_AGENTE "$PASTA" CONTA_AGENTE "$AGENTE" CODEX_JS "$CODEX_JS" PASTA_ENTRADA "$ENTRADA" MOTOR "$MOTOR" \
      NOME_AGENTE "$AG_NOME" || erro "não consegui criar $DIR/ponte.env"
  fi
  chown root:"$PONTE" "$DIR/ponte.env"; chmod 640 "$DIR/ponte.env"
  # Antes do pareamento, o acesso.json é da conta da ponte (o --parear grava nele).
  # Sem acesso.json: cria VAZIO (arquivo novo pelo mktemp, já da ponte e 600, e renomeado para
  # um nome que NÃO existe). Existe e é válido: não mexe. Existe e está estragado, ou não é arquivo
  # comum: para e manda para o SOCORRO (o conserto é à mão, com a ponte parada).
  rc=0; acesso_estado || rc=$?
  case "$rc" in
    0|1) ;;
    3) erro "não consegui conferir o acesso.json (o Node falhou)" ;;
    4) t_="$(mktemp "$DIR/.acesso.json.XXXXXX")" || erro "não consegui criar o acesso.json"
       { printf '{"permitidos":[]}\n' > "$t_" && chown "$PONTE":"$PONTE" "$t_" && chmod 600 "$t_" \
         && [ ! -e "$DIR/acesso.json" ] && [ ! -L "$DIR/acesso.json" ] && mv -n "$t_" "$DIR/acesso.json" && [ ! -e "$t_" ]; } \
         || { rm -f "$t_"; erro "não consegui criar o acesso.json"; } ;;
    *) erro "o acesso.json da ponte não é um arquivo comum, está ilegível ou fora do formato: veja o mac/SOCORRO.md, item 12" ;;
  esac
  ok "ponte em $DIR (motor: $MOTOR)"

  # ── Entrada (fotos e arquivos): fora da pasta do agente, pai do root ─────
  install -d -o "$PONTE" -g "$AGENTE" -m 2750 "$ENTRADA"
  ok "entrada em $ENTRADA (a ponte grava, o agente só lê)"

  # ── A pasta do agente (a memória): o root só mexe se ela ainda não existe ─
  if [ ! -e "$PASTA" ] && [ ! -L "$PASTA" ]; then
    [ -n "$AG_NOME" ] && [ -n "$DONO" ] || erro "falta o batismo: preparar $NOME --motor $MOTOR --agente <Nome do agente> --dono <Nome da pessoa>"
    MODELO="$(mktemp -d /private/var/tmp/modelo-agente.XXXXXX)"   # nasce 700, só do root
    trap 'rc=$?; aviso_desligada $rc; rm -rf "$MODELO" || true; exit $rc' EXIT
    cp -R "$PACOTE/modelo/." "$MODELO/"
    # O áudio é da ponte (chave da Groq no ponte.env); o manual é o do motor escolhido.
    rm -f "$MODELO/CLAUDE.md" "$MODELO/AGENTS.md" "$MODELO/audio.json.exemplo"
    if [ "$MOTOR" = claude ]; then MOTOR_MANUAL=claude-ponte; else MOTOR_MANUAL=codex; fi
    /usr/bin/python3 "$PACOTE/ferramentas/gerar-manuais.py" --saida "$MODELO" --nome "$AG_NOME" --dono "$DONO" \
      --personalidade "$PERS" --motor "$MOTOR_MANUAL" >/dev/null || erro "o batismo (gerar-manuais.py) falhou"
    # O socorro com os comandos do Mac (já com o nome). Troca pelo Python: o texto
    # (nome, dono) vai como argumento, sem passar por nenhuma interpretação do shell.
    /usr/bin/python3 -c 'import sys; t=open(sys.argv[1],encoding="utf-8").read(); t=t.replace("<nome>",sys.argv[3]).replace("{{NOME}}",sys.argv[4]).replace("{{DONO}}",sys.argv[5]); open(sys.argv[2],"w",encoding="utf-8").write(t)' \
      "$PACOTE/mac/SOCORRO.md" "$MODELO/SOCORRO.md" "$NOME" "$AG_NOME" "$DONO" || erro "não consegui montar o SOCORRO.md"
    rm -f "$MODELO/MANUAL-BASE.md"   # a fonte dos manuais fica no pacote, não na pasta do agente
    # Só a conta do agente lê (pelo grupo); as outras contas da máquina, não.
    chown -R root:"$AGENTE" "$MODELO"; chmod -R u=rwX,g=rX,o= "$MODELO"
    # Copia numa pasta provisória (da conta do agente) e só no fim dá o nome definitivo.
    NOVA="$CASA/.agente-novo-$$"
    sudo -u "$AGENTE" mkdir -m 2770 "$NOVA" || erro "não consegui criar a pasta provisória como $AGENTE"
    sudo -u "$AGENTE" chmod 2770 "$NOVA"
    sudo -u "$AGENTE" cp -R "$MODELO/." "$NOVA/" || erro "não consegui copiar o modelo (apague $NOVA e rode de novo)"
    rm -rf "$MODELO"
    [ ! -e "$PASTA" ] && [ ! -L "$PASTA" ] || erro "$PASTA apareceu durante a cópia; apague $NOVA e rode de novo"
    sudo -u "$AGENTE" mv "$NOVA" "$PASTA" || erro "não consegui dar o nome final a $PASTA (apague $NOVA e rode de novo)"
    ok "pasta do agente criada em $PASTA"
  else
    [ -d "$PASTA" ] && [ ! -L "$PASTA" ] || erro "$PASTA existe mas não é uma pasta comum; confira à mão antes de seguir"
    ok "pasta do agente já existe em $PASTA (não mexi nela)"
    if [ "$NOVA_CONTA" = 1 ]; then rm -f "$DIR/estado/primeiro-pareamento"; fi
  fi

  # ── O serviço que liga sozinho com o Mac (fica desligado até o "ligar") ──
  # LaunchDaemon (e não LaunchAgent): liga no boot, mesmo sem ninguém entrar no Mac.
  # No boot o Wi-Fi pode demorar: espera até ~2 min o Telegram responder e liga de
  # qualquer jeito. Ao ligar, gira o registro de erros se passou de 1 MB. O arquivo é
  # gerado pelo plistlib do Python (caminhos com & ou < viram XML certo).
  /usr/bin/python3 -I -c '
import plistlib, sys
rotulo, ponte, pasta, node, prog, log, destino = sys.argv[1:8]
# Sem a pasta do registro (apagada por alguém), liga assim mesmo, sem registro de
# erros: a ponte tem o registro dela (estado/ponte.log), e o agente não fica mudo.
script = ("for i in $(seq 1 24); do /usr/bin/nc -z -G 3 api.telegram.org 443 >/dev/null 2>&1 && break; sleep 2; done; "
          "L=\"$2\"; [ -d \"${L%/*}\" ] || L=/dev/null; "
          "[ \"$L\" = /dev/null ] || { [ \"$(stat -f %z \"$L\" 2>/dev/null || echo 0)\" -gt 1048576 ] && mv -f \"$L\" \"$L.1\"; }; "
          "exec \"$0\" \"$1\" 2>>\"$L\"")
d = {"Label": rotulo, "UserName": ponte, "GroupName": ponte, "WorkingDirectory": pasta,
     "ProgramArguments": ["/bin/sh", "-c", script, node, prog, log],
     "EnvironmentVariables": {"PATH": "/usr/bin:/bin:/usr/sbin:/sbin"},
     "RunAtLoad": True, "KeepAlive": True, "ThrottleInterval": 60, "Umask": 63,
     "StandardOutPath": "/dev/null"}
with open(destino, "wb") as f:
    plistlib.dump(d, f)
' "$ROTULO" "$PONTE" "$DIR" "$NODE" "$DIR/ponte.mjs" "$LOG_SERVICO" "$PLIST.tmp" || erro "não consegui gerar o serviço (plist)"
  plutil -lint "$PLIST.tmp" >/dev/null || { rm -f "$PLIST.tmp"; erro "o serviço (plist) saiu inválido"; }
  chown root:wheel "$PLIST.tmp"; chmod 644 "$PLIST.tmp"; mv -f "$PLIST.tmp" "$PLIST"
  ok "serviço $ROTULO criado (ainda desligado)"
  echo
  # Atualização (token do bot guardado E alguém já pareado): os passos de instalação
  # não se repetem. Instalação que parou no meio cai nos passos completos abaixo.
  if grep -qE '^TELEGRAM_BOT_TOKEN=.+' "$DIR/ponte.env" 2>/dev/null && pareado; then
    echo "Próximo passo (atualização): sudo bash mac/instalar-agente.sh ligar $NOME"
    echo "  (token do bot, login e pareamento continuam valendo; não precisa repetir)"
    exit 0
  fi
  echo "Próximos passos (mac/INSTALAR-MAC.md):"
  echo "  1. sudo bash mac/instalar-agente.sh token-bot $NOME   → cole o token do BotFather"
  if [ "$MOTOR" = codex ]; then
    echo "  2. sudo -u $AGENTE -H /bin/zsh -c 'cd ~ && codex login --device-auth'"
  else
    echo "  2. instale e entre no Claude na conta do agente (Parte 4 do guia)"
  fi
  echo "  3. teste e pareamento; depois: sudo bash mac/instalar-agente.sh ligar $NOME"
  exit 0
fi

# ── ligar: tranca o acesso.json e liga o serviço ───────────────────────────
[ -f "$DIR/ponte.mjs" ] && [ -f "$PLIST" ] || erro "rode primeiro: sudo bash mac/instalar-agente.sh preparar $NOME --motor codex|claude --agente <Nome> --dono <Nome>"
rc=0; acesso_estado || rc=$?
case "$rc" in
  0) ;;
  1) erro "ninguém pareado ainda: rode o pareamento (guia) antes" ;;
  3) erro "não consegui conferir o pareamento: o Node falhou ou não está instalado (guia)" ;;
  4) erro "não achei o acesso.json da ponte: rode o preparar de novo (ele cria) e pareie (guia)" ;;
  *) erro "o acesso.json da ponte não é um arquivo comum, está ilegível ou fora do formato: veja o mac/SOCORRO.md, item 12" ;;
esac
# As contas de novo (alguém pode ter mexido depois do preparar): as mesmas e sem poder.
contas_seguras "ligar"
# Contas novas desde o preparar: fecha de novo (a ponte prova na partida).
fechar_casas
# Daqui em diante, falha com uma ponte anterior guardada = volta para ela e religa.
falha() {
  if [ -f "$DIR/ponte.mjs.anterior" ] && versao_ok "$DIR/VERSAO.anterior" \
     && { ! cmp -s "$DIR/ponte.mjs.anterior" "$DIR/ponte.mjs" || ! cmp -s "$DIR/VERSAO.anterior" "$DIR/VERSAO"; }; then
    if install -o root -g wheel -m 644 "$DIR/ponte.mjs.anterior" "$DIR/ponte.mjs" \
       && install -o root -g wheel -m 644 "$DIR/VERSAO.anterior" "$DIR/VERSAO"; then
      EST="$(estado_servico)"
      if { [ "$EST" = carregado ] && servico_e_nosso && launchctl kickstart -k "system/$ROTULO" 2>/dev/null; } \
         || { [ "$EST" = ausente ] && launchctl bootstrap system "$PLIST" 2>/dev/null; }; then
        echo "↩️  a versão nova falhou: voltei os arquivos para a ponte anterior e pedi para religar." >&2
        echo "   Ainda NÃO está confirmado que ela ficou pronta: rode de novo  sudo bash mac/instalar-agente.sh ligar $NOME" >&2
      else
        echo "↩️  voltei os arquivos para a ponte anterior, mas o serviço NÃO religou: tail -n 30 $LOG_PONTE (e os erros em $LOG_SERVICO)" >&2
      fi
    else
      echo "⚠️  não consegui voltar os arquivos da ponte anterior (ficaram como .anterior em $DIR)" >&2
    fi
  fi
  erro "$*"
}
{ chown root:"$PONTE" "$DIR/acesso.json" && chmod 640 "$DIR/acesso.json" \
  && chown root:wheel "$DIR" "$DIR/ponte.mjs" "$DIR/VERSAO" && chmod 755 "$DIR" && chmod 644 "$DIR/ponte.mjs" "$DIR/VERSAO"; } \
  || falha "não consegui acertar as permissões dos arquivos da ponte em $DIR"
if servico_carregado; then
  servico_e_nosso || erro "o serviço carregado $ROTULO não é a ponte do Escudeiro para $NOME (ou não deu para confirmar); não mexi nele"
  launchctl bootout "system/$ROTULO" 2>/dev/null || falha "não consegui parar a ponte que estava rodando"
  # O bootout devolve antes de o processo sair de vez: espera até 30 s. Daqui em
  # diante, consulta que falha vai para a falha() (que tenta a volta), não sai seco.
  EST=carregado
  for i in $(seq 1 30); do EST="$(estado_servico)"; [ "$EST" = carregado ] || break; sleep 1; done
  [ "$EST" = ausente ] || falha "a ponte que estava rodando não parou em 30 s (ou não deu para consultar o serviço)"
fi
sudo -u "$PONTE" -H "$NODE" "$DIR/ponte.mjs" --conferir || falha "a conferência falhou: leia a mensagem acima"
# Pronto de verdade = ESTA partida do serviço: a linha inteira
# "[hora] PONTE-PRONTA: pid <número> desde <segundos>: ..." com o número do processo
# que o launchd ligou e a hora de início dele DEPOIS deste "ligar" (o número sozinho
# pode se repetir). O registro mora na estado/, da conta da ponte: quem lê é ELA
# (não o root), só arquivo comum conferido JÁ ABERTO, no máximo 4 MB, prazo de 10 s.
# Falha de leitura sai como uma linha "ERRO-LEITURA" (diferente de "nada ainda").
ler_registro() {
  sudo -u "$PONTE" /usr/bin/perl -e '
    alarm 10;
    for my $f (@ARGV) {
      use Fcntl;
      my $h;
      unless (sysopen($h, $f, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)) {
        next if $!{ENOENT};                                         # não existe: normal
        print "ERRO-LEITURA\n"; next;                               # atalho, sem permissão, outro erro
      }
      unless (-f $h) { print "ERRO-LEITURA\n"; next }              # não é arquivo comum (no aberto)
      my ($buf, $tot) = ("", 0);
      while ($tot < 4194304) {
        my $n = sysread($h, my $p, 65536);
        if (!defined $n) { print "ERRO-LEITURA\n"; last }         # erro de leitura
        last if $n == 0;                                            # fim do arquivo
        $buf .= $p; $tot += $n;
      }
      for my $l (split /\n/, $buf) { print "$l\n" if $l =~ /^\[[^\]]*\] (PONTE-(PRONTA|PAROU): pid \d+ desde \d+: |dica: )/ && length($l) < 4000 }
    }' "$LOG_PONTE.1" "$LOG_PONTE" 2>/dev/null || echo "ERRO-LEITURA"
}
T0="$(date +%s)"
launchctl bootstrap system "$PLIST" || falha "o serviço não partiu: sudo tail -n 30 $LOG_PONTE (e os erros em $LOG_SERVICO)"
PID=""
for i in $(seq 1 60); do PID="$(pid_servico)"; [ -n "$PID" ] && break; sleep 1; done
[ -n "$PID" ] || falha "o serviço não partiu em 60 s: sudo tail -n 30 $LOG_PONTE (e os erros em $LOG_SERVICO)"
# A marca desta partida: mesmo pid E início a partir do T0 (2 s de folga no relógio).
marca_desta() {   # marca_desta PRONTA|PAROU: imprime as linhas da marca desta partida (nada = vazio, status 0)
  local l d
  { grep -E "^\[[^]]*\] PONTE-$1: pid $PID desde [0-9]+: " <<<"$NOVAS" || true; } | while IFS= read -r l; do
    d="$(sed -E 's/^.* desde ([0-9]+): .*$/\1/' <<<"$l")"
    if [ "$d" -ge "$((T0 - 2))" ]; then printf '%s\n' "$l"; fi
  done
  return 0
}
# Prazo do instalador para confirmar a prontidão: 15 min (ver o instalador do Linux).
LIMITE=$((SECONDS + 900)); FALHAS_LEITURA=0
while [ "$SECONDS" -lt "$LIMITE" ]; do
  sleep 3
  NOVAS="$(ler_registro)"
  if grep -qx "ERRO-LEITURA" <<<"$NOVAS"; then
    FALHAS_LEITURA=$((FALHAS_LEITURA + 1))
    [ "$FALHAS_LEITURA" -lt 10 ] || falha "não consegui ler o registro da ponte ($LOG_PONTE) 10 vezes seguidas"
    continue
  fi
  FALHAS_LEITURA=0
  PAROU="$(marca_desta PAROU)"
  if [ -n "$PAROU" ]; then
    grep -B1 -F "$PAROU" <<<"$NOVAS" | tail -2
    falha "a ponte parou: leia as linhas acima (e o SOCORRO.md)"
  fi
  [ "$(pid_servico)" = "$PID" ] || falha "a ponte reiniciou antes de ficar pronta: sudo tail -n 30 $LOG_PONTE (e os erros em $LOG_SERVICO)"
  if [ -n "$(marca_desta PRONTA)" ]; then
    sleep 2
    [ "$(pid_servico)" = "$PID" ] || falha "a ponte caiu logo depois de ligar: sudo tail -n 30 $LOG_PONTE (e os erros em $LOG_SERVICO)"
    rm -f "$DIR/ponte.mjs.anterior" "$DIR/VERSAO.anterior"   # a nova provou que funciona
    ok "ponte-$NOME ligada (e liga sozinha quando o Mac ligar, mesmo sem ninguém entrar)"; exit 0
  fi
done
if [ "$(pid_servico)" = "$PID" ]; then
  erro "a ponte está no ar, mas ainda não confirmou em 15 minutos (computador lento ou rede ruim). Acompanhe com: sudo tail -f $LOG_PONTE (procure PONTE-PRONTA ou PONTE-PAROU)"
fi
falha "a ponte não ficou pronta em 15 minutos: sudo tail -n 30 $LOG_PONTE (e os erros em $LOG_SERVICO)"
