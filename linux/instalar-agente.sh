#!/bin/bash
# =============================================================================
#  Instala um agente do Escudeiro (motor Codex) num Linux, com DUAS contas:
#    ponte-<nome>   roda a ponte; é a única que lê o ponte.env (token, Groq)
#    agente-<nome>  roda o Codex; não lê nada da ponte, não tem sudo
#  A ponte chama o Codex como agente-<nome> (regra do sudo só para isso).
#
#  Uso (na conta de administrador, dentro da pasta extraída do pacote):
#    sudo bash linux/instalar-agente.sh preparar <nome> --agente Aurora --dono Ana \
#         [--personalidade "Aurora é calma e direta..."]   cria contas, pastas e batiza
#    (cola o token no ponte.env, faz o login do Codex, teste e pareamento)
#    sudo bash linux/instalar-agente.sh ligar <nome>      tranca e liga sozinho
#
#  Pode rodar de novo: o que já existe é conferido, não apagado. O ponte.env e
#  a pasta do agente (a memória) nunca são sobrescritos. Na pasta do agente o
#  root só mexe na PRIMEIRA vez (quando ela ainda não existe): depois quem
#  manda nela é o agente, e o root não segue caminhos que o agente controla.
# =============================================================================
set -euo pipefail

erro() { echo "❌ $*" >&2; exit 1; }
ok() { echo "✅ $*"; }

[ "$(id -u)" = 0 ] || erro "rode com sudo: sudo bash linux/instalar-agente.sh <ação> <nome> [opções] (veja o guia)"
ACAO="${1:-}"; NOME="${2:-}"
[[ "$ACAO" =~ ^(preparar|ligar)$ ]] || erro "uso: sudo bash linux/instalar-agente.sh preparar <nome> --agente <Nome> --dono <Nome> | ligar <nome>"
[[ "$NOME" =~ ^[a-z][a-z0-9]{1,15}$ ]] || erro "nome inválido: de 2 a 16 letras minúsculas e números, começando por letra, sem acento e sem espaço"
# Um instalador por agente de cada vez: preparar e ligar do mesmo agente nunca
# rodam juntos (um apagaria o backup ou o temporário do outro). A trava vale até
# o script terminar.
command -v flock >/dev/null || erro "falta o flock (pacote util-linux)"
# A trava mora numa pasta só do root (nenhuma outra conta cria nem troca o
# arquivo), e é aberta sem apagar o conteúdo (>>).
TRAVAS=/run/escudeiro   # /run é só do root (o /run/lock pode ser gravável por outros)
if [ -e "$TRAVAS" ] || [ -L "$TRAVAS" ]; then
  [ -d "$TRAVAS" ] && [ ! -L "$TRAVAS" ] && [ "$(stat -c '%u:%a' "$TRAVAS")" = "0:700" ] \
    || erro "$TRAVAS existe mas não é uma pasta só do root; confira à mão"
else
  # Dois instaladores ao mesmo tempo podem tentar criar: quem perder confere a pasta do outro.
  mkdir -m 700 "$TRAVAS" 2>/dev/null || true
  [ -d "$TRAVAS" ] && [ ! -L "$TRAVAS" ] && [ "$(stat -c '%u:%a' "$TRAVAS")" = "0:700" ] \
    || erro "não consegui criar $TRAVAS como pasta só do root"
fi
if [ -e "$TRAVAS/$NOME.lock" ] || [ -L "$TRAVAS/$NOME.lock" ]; then
  [ -f "$TRAVAS/$NOME.lock" ] && [ ! -L "$TRAVAS/$NOME.lock" ] && [ "$(stat -c '%u' "$TRAVAS/$NOME.lock")" = 0 ] \
    || erro "a trava $TRAVAS/$NOME.lock não é um arquivo comum do root; apague à mão"
fi
exec 9>>"$TRAVAS/$NOME.lock" || erro "não consegui abrir a trava em $TRAVAS"
flock -n 9 || erro "já tem outra instalação do agente $NOME rodando; espere ela terminar"

# Batismo (só usado quando a pasta do agente ainda não existe).
AG_NOME=""; DONO=""; PERS="Calmo, direto e gentil. Explica sem complicar e pergunta antes de mexer no que é importante."
shift 2 || true
while [ $# -gt 0 ]; do
  case "$1" in
    --agente) AG_NOME="${2:-}"; shift 2 ;;
    --dono) DONO="${2:-}"; shift 2 ;;
    --personalidade) PERS="${2:-}"; shift 2 ;;
    *) erro "há uma opção que eu não conheço (confira o comando no guia; nome com espaço vai entre aspas)" ;;
  esac
done
PACOTE="$(cd "$(dirname "$0")/.." && pwd)"
PONTE="ponte-$NOME"; AGENTE="agente-$NOME"
DIR="/opt/ponte-$NOME"; CASA="/home/$AGENTE"; PASTA="$CASA/agente"
ENTRADA="/var/lib/entrada-$NOME"
NODE="$(command -v node || true)"

# Regras do sudo de uma conta, em inglês fixo (LC_ALL=C). Sai "NENHUMA", as
# linhas de regra, ou "ERRO" (consulta falhou = na dúvida, tem poder).
regras_sudo() {
  local out rc=0
  # A negativa explícita vale com qualquer código de saída (no Ubuntu 26.04 é 0;
  # outras versões do sudo saem com 1); qualquer outra falha continua ERRO.
  out="$(LC_ALL=C sudo -l -U "$1" 2>&1)" || rc=$?
  if grep -qE "^User [^ ]+ is not allowed to run sudo" <<<"$out"; then echo NENHUMA
  elif [ "$rc" != 0 ]; then echo ERRO
  elif grep -q "may run the following" <<<"$out"; then grep -E '^[[:space:]]+\(' <<<"$out" || echo ERRO
  else echo ERRO; fi
}
# Poderes de administrador: grupos conhecidos, UID 0 ou qualquer regra do sudo.
tem_poder() {
  id -Gn "$1" 2>/dev/null | tr ' ' '\n' | grep -qxE 'sudo|admin|wheel|root' && return 0
  [ "$(id -u "$1" 2>/dev/null)" = 0 ] && return 0
  [ "$(regras_sudo "$1")" = NENHUMA ] || return 0
  return 1
}
# A volta automática só guarda/restaura ponte a partir da 0.7.3 (a que pede a
# confirmação por botão antes de mandar arquivo). Compara pelo arquivo VERSAO.
PISO_VOLTA="0.7.3"
versao_ok() {   # versao_ok <arquivo VERSAO>: a linha inteira tem de ser X.Y.Z
  local v; v="$(head -n 1 "$1" 2>/dev/null | tr -d '\r')" || return 1
  [[ "$v" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || return 1
  [ "$(printf '%s\n%s\n' "$PISO_VOLTA" "$v" | sort -V | head -1)" = "$PISO_VOLTA" ]
}

# Conta dedicada: só os grupos permitidos (o próprio e, para a ponte, o do agente).
# Qualquer outro (docker, lxd, adm, disk...) pode dar poder por outro caminho.
grupos_extras() {
  local conta="$1" g p ok gs; shift
  gs="$(id -Gn "$conta" 2>/dev/null)" && [ -n "$gs" ] || { echo "(não deu para consultar os grupos de $conta)"; return 0; }
  for g in $gs; do
    ok=0; for p in "$conta" "$@"; do [ "$g" = "$p" ] && ok=1; done
    [ "$ok" = 1 ] || echo "$g"
  done
}
# Resumo SEM os nomes dos grupos (eles podem carregar nome de pessoa ou de equipe, e a
# mensagem de erro costuma ir para quem ajuda): só a contagem e como ver à mão (Revisor r47).
grupos_resumo() {   # grupos_resumo "<saída de grupos_extras>" <conta>
  case "$1" in "(não deu"*) echo "grupos que não deu para consultar (veja com: id -Gn $2)" ;;
    *) echo "$(printf '%s\n' "$1" | grep -c .) grupo(s) além dos permitidos (veja com: id -Gn $2)" ;; esac
}
# Pastas pessoais: TODAS as casas cadastradas em /home ficam fechadas para "outros"
# (a do agente fica 750, só dele e do grupo dele). Antes só a de quem instalava
# e as dos agentes eram fechadas (Revisor r31).
casas_de_home() {   # as MESMAS que a ponte prova: número ≥ 1000, casas em /home e agente-* (menos o nobody)
  local l
  l="$(getent passwd)" || erro "não consegui listar as contas (getent); parei aqui"
  # Conta elegível com casa que não é caminho absoluto: para (Revisor r39).
  awk -F: '$3 != 65534 && ($3 >= 1000 || $1 ~ /^agente-/ || $6 ~ /^\/home\/[^\/]+$/) { if ($6 !~ /^\//) { print "ERRO-CASA-RELATIVA"; exit 1 } if ($6 != "/") print $6 }' <<<"$l" | sort -u
}
fechar_casas() {
  local lista
  # A lista primeiro (consulta que falha ou volta vazia = para; não vira "nada a fechar").
  lista="$(set -o pipefail; casas_de_home)" && [ -n "$lista" ] || erro "não consegui listar as pastas pessoais das contas; parei aqui"
  # Cada casa: caminho canônico (nenhum atalho em NENHUMA parte dele), aberta sem seguir
  # atalho, e o chmod é feito no descritor JÁ aberto (Revisor r34). Pasta que não existe: pula.
  python3 -I -c '
import os, stat, sys
pular = sys.argv[1]
try: texto = sys.stdin.buffer.read().decode("utf-8")
except UnicodeDecodeError: sys.exit("caminho de casa com bytes que não são UTF-8; confira à mão")
for h in texto.split("\n"):
    if not h or h == pular: continue
    if not h.startswith("/"): sys.exit("caminho de casa inválido na lista; parei")
    if not os.path.lexists(h): continue
    if os.path.realpath(h) != h: sys.exit("uma das pastas pessoais cadastradas tem atalho no caminho; confira à mão (as casas: getent passwd)")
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
' "" <<<"$lista" || erro "não consegui fechar as pastas pessoais (veja a linha acima); parei aqui"
}
# A prova de que o agente não entra em nenhuma delas é da PONTE, em toda partida
# (inclusive no boot), com as permissões do agente: pasta aberta = a ponte não liga.
# Contas e grupos só de fontes LOCAIS e enumeráveis (arquivos do sistema; o systemd só
# cria contas dinâmicas próprias): com LDAP/SSSD/NIS, as conferências de número e de
# grupo não cobrem tudo, e o instalador para (Revisor r28).
fontes_locais() {
  local base fontes f estado
  # passwd, group e initgroups (grupos suplementares; sem a linha, ela segue a de group).
  for base in passwd group initgroups; do
    # Chave até o ":" (com ou sem espaço antes), comentários fora, ações [..] inteiras fora.
    [ -r /etc/nsswitch.conf ] || erro "não consegui ler /etc/nsswitch.conf; nada foi mudado"
    fontes="$(sed -e 's/#.*//' /etc/nsswitch.conf | awk -v b="$base" '
      { i = index($0, ":"); if (!i) next
        k = substr($0, 1, i - 1); gsub(/[ \t]/, "", k); if (k != b) next
        r = substr($0, i + 1); gsub(/\[[^]]*\]/, " ", r); n = split(r, f, /[ \t]+/)
        for (j = 1; j <= n; j++) if (f[j] != "") print f[j]; achou = 1 }
      END { if (!achou) exit 0 }')" || erro "não consegui ler /etc/nsswitch.conf; nada foi mudado"
    if [ -z "$fontes" ]; then
      [ "$base" = initgroups ] && continue
      erro "/etc/nsswitch.conf sem a linha \"$base:\"; nada foi mudado"
    fi
    while IFS= read -r f; do
      case "$f" in
        files|systemd) ;;
        # O Ubuntu de mesa já vem com "sss" na lista, com o SSSD sem configuração e parado:
        # aí ele não traz conta nenhuma. Configurado, ativo ou estado desconhecido = para.
        sss)
          if [ -e /etc/sssd/sssd.conf ] || compgen -G '/etc/sssd/conf.d/*.conf' >/dev/null; then
            erro "este computador tem o SSSD configurado (contas de rede/empresa). O Escudeiro só funciona com contas locais; nada foi mudado"
          fi
          estado="$(systemctl is-active sssd 2>/dev/null || true)"
          [ "$estado" = inactive ] || erro "não deu para confirmar que o SSSD (contas de rede) está parado (estado: ${estado:-desconhecido}); nada foi mudado" ;;
        # Ação do NSS ([NOTFOUND=return] etc.) não é fonte.
        \[*) ;;
        *) erro "este computador busca contas/grupos também em \"$f\" (/etc/nsswitch.conf, linha $base). O Escudeiro só funciona com contas locais; nada foi mudado" ;;
      esac
    done <<<"$fontes"
  done
}
# O número da conta é SÓ dela (as permissões de dono vão por número).
uid_unico() {   # uid_unico <conta>
  local u l
  u="$(id -u "$1" 2>/dev/null)" && [[ "$u" =~ ^[0-9]+$ ]] || erro "não consegui ler o número da conta $1; parei aqui"
  l="$(getent passwd)" || erro "não consegui listar as contas (getent); parei aqui"
  [ "$(awk -F: -v u="$u" '$3==u {print $1}' <<<"$l")" = "$1" ] || erro "o número $u não é só da conta $1; confira à mão (parei aqui)"
}
# Grupos fechados (Revisor r27-r29): o da PONTE (lê o ponte.env) só com ela; o do AGENTE
# (lê a memória e a entrada) só com o agente e a ponte. Membros só o permitido, número do
# grupo só dele, só a conta dona com ele como grupo principal. Consulta que falha = para.
grupo_fechado() {   # grupo_fechado <grupo> <único membro permitido, ou "">
  local linha gid membros
  linha="$(getent group "$1")" || erro "não consegui ler o grupo $1 (getent); parei aqui"
  gid="$(cut -d: -f3 <<<"$linha")"; membros="$(cut -d: -f4 <<<"$linha")"
  [[ "$gid" =~ ^[0-9]+$ ]] || erro "não consegui ler o número do grupo $1; parei aqui"
  [ -z "$membros" ] || [ "$membros" = "$2" ] || erro "o grupo $1 tem membros a mais (veja com: getent group $1). Tire: sudo gpasswd -d <conta> $1 (parei aqui)"
  linha="$(getent group)" || erro "não consegui listar os grupos (getent); parei aqui"
  [ "$(awk -F: -v g="$gid" '$3==g {print $1}' <<<"$linha")" = "$1" ] || erro "outro grupo usa o mesmo número do grupo $1 ($gid); confira à mão (parei aqui)"
  linha="$(getent passwd)" || erro "não consegui listar as contas (getent); parei aqui"
  [ "$(awk -F: -v g="$gid" '$4==g {print $1}' <<<"$linha")" = "$1" ] || erro "outra conta tem o grupo $1 como principal; confira à mão (parei aqui)"
}
grupos_fechados() { grupo_fechado "$PONTE" ""; grupo_fechado "$AGENTE" "$PONTE"; }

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

acha_codex() {
  for c in /usr/local/lib/node_modules/@openai/codex/bin/codex.js /usr/lib/node_modules/@openai/codex/bin/codex.js; do
    [ -f "$c" ] && { echo "$c"; return 0; }
  done
  return 0
}

# Contas só locais, antes de qualquer ação (Revisor r28).
fontes_locais

if [ "$ACAO" = preparar ]; then
  # ── O que precisa estar instalado ─────────────────────────────────────────
  [ -n "$NODE" ] || erro "falta o Node: sudo apt install -y nodejs npm"
  command -v bwrap >/dev/null || erro "falta a cerca do Codex: sudo apt install -y bubblewrap"
  CODEX_JS="$(acha_codex)"
  [ -n "$CODEX_JS" ] || erro "falta o Codex: sudo npm install -g @openai/codex@0.172.0"
  [ -f "$PACOTE/codex/ponte/ponte.mjs" ] && [ -d "$PACOTE/modelo" ] && [ -f "$PACOTE/ferramentas/gerar-manuais.py" ] \
    || erro "rode de dentro da pasta do Escudeiro (não achei codex/ponte/, modelo/ e ferramentas/gerar-manuais.py)"
  command -v python3 >/dev/null || erro "falta o Python 3: sudo apt install -y python3"

  # ── As duas contas ───────────────────────────────────────────────────────
  id "$PONTE" >/dev/null 2>&1 || useradd --system --create-home --home-dir "/var/lib/$PONTE" --shell /usr/sbin/nologin "$PONTE"
  NOVA_CONTA=0
  if ! id "$AGENTE" >/dev/null 2>&1; then
    useradd --create-home --shell /bin/bash "$AGENTE"
    passwd -l "$AGENTE" >/dev/null   # sem senha: ninguém entra nela pela tela
    NOVA_CONTA=1
  fi
  uid_unico "$PONTE"; uid_unico "$AGENTE"   # antes de qualquer chown/install
  [ "$(getent passwd "$AGENTE" | cut -d: -f6)" = "$CASA" ] || erro "a conta $AGENTE já existe com outra pasta pessoal; escolha outro nome"
  # A ponte pode ter UMA regra do sudo: a nossa, para agir como o agente. Qualquer outra = poder demais.
  R_PONTE="$(regras_sudo "$PONTE")"
  if id -Gn "$PONTE" | tr ' ' '\n' | grep -qxE 'sudo|admin|wheel|root' || [ "$(id -u "$PONTE")" = 0 ] \
     || [ "$R_PONTE" = ERRO ] || { [ "$R_PONTE" != NENHUMA ] && grep -vqE "^[[:space:]]+\($AGENTE\) NOPASSWD: ALL\$" <<<"$R_PONTE"; }; then
    erro "a conta $PONTE tem poderes de administrador (grupo ou regra do sudo além da nossa); tire antes de seguir"
  fi
  tem_poder "$AGENTE" && erro "a conta $AGENTE tem poderes de administrador (grupo ou regra do sudo); tire antes de seguir"
  X="$(grupos_extras "$AGENTE")"; [ -z "$X" ] || erro "a conta $AGENTE está em $(grupos_resumo "$X" "$AGENTE"); ela tem de ser dedicada: sudo gpasswd -d $AGENTE <grupo>"
  X="$(grupos_extras "$PONTE" "$AGENTE")"; [ -z "$X" ] || erro "a conta $PONTE está em $(grupos_resumo "$X" "$PONTE"); ela tem de ser dedicada: sudo gpasswd -d $PONTE <grupo>"
  grupos_fechados
  usermod -aG "$AGENTE" "$PONTE"     # a ponte entra na pasta do agente (lê a memória)
  # /home é do root: o agente não troca a própria casa por um atalho. Mesmo assim, confere antes do chmod.
  [ -d "$CASA" ] && [ ! -L "$CASA" ] && [ "$(stat -c %U "$CASA")" = "$AGENTE" ] || erro "$CASA não é uma pasta comum da conta $AGENTE"
  # Antes de abrir a casa ao grupo: o grupo da pasta É o do agente e sem ACL (Revisor r30).
  chgrp "$AGENTE" "$CASA"
  case "$(ls -ld "$CASA" | cut -c11)" in +) erro "$CASA tem ACL (permissões extras); confira à mão: getfacl $CASA (parei aqui)" ;; esac
  [ "$(stat -c %G "$CASA")" = "$AGENTE" ] || erro "o grupo de $CASA não é $AGENTE; confira à mão (parei aqui)"
  chmod 750 "$CASA"
  ok "contas $PONTE (ponte) e $AGENTE (agente), sem poderes de administrador"

  # ── Pastas pessoais fechadas: TODAS as de /home (Revisor r31) ───────────
  fechar_casas
  ok "pastas pessoais (em /home) fechadas para as outras contas"

  # ── A regra do sudo: a ponte (e só ela) age como o agente ───────────────
  # umask 0027: o que o Codex cria (a resposta, a memória) fica legível pelo
  # grupo do agente, onde está a ponte. !use_pty: sem terminal de mentira no meio.
  SUD="/etc/sudoers.d/ponte-$NOME"
  printf 'Defaults:%s !use_pty, umask=0027, umask_override\n%s ALL=(%s) NOPASSWD: ALL\n' "$PONTE" "$PONTE" "$AGENTE" > "$SUD.tmp"
  chmod 440 "$SUD.tmp"
  visudo -cf "$SUD.tmp" >/dev/null || { rm -f "$SUD.tmp"; erro "a regra do sudo saiu inválida"; }
  mv "$SUD.tmp" "$SUD"
  ok "regra do sudo em $SUD"

  # ── A ponte em /opt (do root; a conta da ponte só lê) ────────────────────
  install -d -o root -g root -m 755 "$DIR"
  # Atualização: a ponte que estava rodando fica guardada como .anterior. Se a
  # nova não ficar pronta no "ligar", ele volta para ela sozinho. Regras:
  # - um .anterior que já existe NÃO é trocado (ele é a última que ficou pronta;
  #   a de agora ainda não provou nada);
  # - só guarda ponte da versão PISO_VOLTA em diante (confirmação por botão).
  # O par (programa + VERSAO) é gravado em nomes provisórios e só vira
  # ".anterior" no fim, VERSAO primeiro e o programa por último: o programa
  # .anterior só existe quando o par está completo. Par incompleto é descartado.
  if [ -f "$DIR/ponte.mjs.anterior" ] && [ ! -f "$DIR/VERSAO.anterior" ]; then rm -f "$DIR/ponte.mjs.anterior"; fi
  rm -f "$DIR/ponte.mjs.anterior.novo" "$DIR/VERSAO.anterior.novo"
  if [ -f "$DIR/ponte.mjs" ] && [ ! -f "$DIR/ponte.mjs.anterior" ] && ! cmp -s "$DIR/ponte.mjs" "$PACOTE/codex/ponte/ponte.mjs" \
     && versao_ok "$DIR/VERSAO"; then
    install -o root -g root -m 644 "$DIR/ponte.mjs" "$DIR/ponte.mjs.anterior.novo"
    install -o root -g root -m 644 "$DIR/VERSAO" "$DIR/VERSAO.anterior.novo"
    mv -f "$DIR/VERSAO.anterior.novo" "$DIR/VERSAO.anterior"
    mv -f "$DIR/ponte.mjs.anterior.novo" "$DIR/ponte.mjs.anterior"
    ok "a ponte anterior ficou guardada (volta sozinha se a nova falhar ao ligar)"
  fi
  install -o root -g root -m 644 "$PACOTE/codex/ponte/ponte.mjs" "$PACOTE/codex/ponte/VERSAO" "$PACOTE/codex/ponte/ponte.env.exemplo" "$DIR/"
  install -d -o "$PONTE" -g "$PONTE" -m 700 "$DIR/estado"
  # CONTA DO AGENTE CRIADA AGORA = agente novo, ainda sem dona: marca para o
  # primeiro pareamento não precisar provar que é "a mesma pessoa" (mesmo que a
  # pessoa converse antes pelo terminal, Parte 5). Só quando a conta nasceu
  # nesta execução (conta que já existia = pode ter login e conversas de alguém).
  # A marca fica na pasta de estado: um "preparar" interrompido e repetido a mantém.
  if [ "$NOVA_CONTA" = 1 ]; then
    install -o "$PONTE" -g "$PONTE" -m 600 /dev/null "$DIR/estado/primeiro-pareamento"
  fi
  install -d -o "$PONTE" -g "$AGENTE" -m 730 "$DIR/respostas"
  if [ ! -f "$DIR/ponte.env" ]; then
    sed -e "s#^PASTA_AGENTE=.*#PASTA_AGENTE=$PASTA#" -e "s#^CONTA_AGENTE=.*#CONTA_AGENTE=$AGENTE#" \
        -e "s#^CODEX_JS=.*#CODEX_JS=$CODEX_JS#" -e "s#^PASTA_ENTRADA=.*#PASTA_ENTRADA=$ENTRADA#" \
      "$PACOTE/codex/ponte/ponte.env.exemplo" > "$DIR/ponte.env"
  else
    # Instalação de antes da caixa de entrada externa: o valor que VALE é o da
    # ponte (mesmo leitor: a última linha, espaços e aspas). Vazio → migra.
    ATUAL="$("$NODE" -e '
      const fs=require("fs");let v="";
      for (const l of fs.readFileSync(process.argv[1],"utf8").split(/\r?\n/)) {
        const m=l.match(/^\s*([A-Z_]+)\s*=\s*(.*?)\s*$/); if (m && m[1]==="PASTA_ENTRADA") v=m[2].replace(/^"(.*)"$/,"$1"); }
      process.stdout.write(v);' "$DIR/ponte.env")" || erro "não consegui ler $DIR/ponte.env (nada foi mudado)"
    if [ -z "$ATUAL" ]; then
      # Arquivo novo criado já fechado (0600, mktemp), no mesmo diretório; só
      # troca o original se tudo foi lido e gravado. O resto fica como está.
      NOVO="$(mktemp "$DIR/.ponte.env.XXXXXX")" || erro "não consegui criar o arquivo provisório em $DIR"
      # Interrompido no meio (Ctrl+C, erro)? O provisório é apagado na saída.
      trap 'rm -f "$NOVO"' EXIT
      if awk '!/^[[:space:]]*PASTA_ENTRADA[[:space:]]*=/' "$DIR/ponte.env" > "$NOVO" \
         && echo "PASTA_ENTRADA=$ENTRADA" >> "$NOVO" && chown root:"$PONTE" "$NOVO" && chmod 640 "$NOVO" \
         && mv -f "$NOVO" "$DIR/ponte.env"; then
        trap - EXIT
      else rm -f "$NOVO"; trap - EXIT; erro "não consegui atualizar $DIR/ponte.env (o original ficou como estava)"; fi
    fi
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
    *) erro "o acesso.json da ponte não é um arquivo comum, está ilegível ou fora do formato: veja o linux/SOCORRO.md, item 11" ;;
  esac
  ok "ponte em $DIR"

  # ── Entrada (fotos e arquivos): fora da pasta do agente, pai do root ─────
  install -d -o "$PONTE" -g "$AGENTE" -m 2750 "$ENTRADA"
  ok "entrada em $ENTRADA (a ponte grava, o agente só lê)"

  # ── A pasta do agente (a memória): o root só mexe se ela ainda não existe ─
  if [ ! -e "$PASTA" ] && [ ! -L "$PASTA" ]; then
    # O modelo é montado FORA da casa do agente (numa pasta do root), e quem
    # cria a pasta e copia é a própria conta do agente: o root nunca escreve
    # num caminho que o agente controla. O mkdir falha se a pasta já existir.
    [ -n "$AG_NOME" ] && [ -n "$DONO" ] || erro "falta o batismo: preparar $NOME --agente <Nome do agente> --dono <Nome da pessoa>"
    MODELO="$(mktemp -d /var/tmp/modelo-agente.XXXXXX)"   # nasce 700, só do root
    # A limpeza vale desde já: erro ou Ctrl+C no meio não deixam a pasta (com o
    # nome da pessoa e os manuais batizados) esquecida em /var/tmp.
    trap 'rm -rf "$MODELO"' EXIT
    cp -r "$PACOTE/modelo/." "$MODELO/"
    # Só o motor Codex no Linux: sai o manual do Claude Code e o áudio do Claude
    # (aqui o áudio é da ponte, pela chave da Groq no ponte.env).
    rm -f "$MODELO/CLAUDE.md" "$MODELO/audio.json.exemplo"
    python3 "$PACOTE/ferramentas/gerar-manuais.py" --saida "$MODELO" --nome "$AG_NOME" --dono "$DONO" \
      --personalidade "$PERS" --motor codex >/dev/null || { rm -rf "$MODELO"; erro "o batismo (gerar-manuais.py) falhou"; }
    # O socorro com os comandos do Linux (já com o nome).
    SOC="$(cat "$PACOTE/linux/SOCORRO.md")"
    # Substituição entre aspas: no bash 5.2 um "&" sem aspas no nome viraria o texto achado.
    SOC="${SOC//<nome>/"$NOME"}"; SOC="${SOC//\{\{NOME\}\}/"$AG_NOME"}"; SOC="${SOC//\{\{DONO\}\}/"$DONO"}"
    printf '%s\n' "$SOC" > "$MODELO/SOCORRO.md"
    rm -f "$MODELO/MANUAL-BASE.md"   # a fonte dos manuais fica no pacote, não na pasta do agente
    # Só a conta do agente lê (pelo grupo); as outras contas da máquina, não.
    chown -R root:"$AGENTE" "$MODELO"; chmod -R u=rwX,g=rX,o= "$MODELO"
    # Copia numa pasta provisória (da conta do agente) e só no fim dá o nome
    # definitivo: uma cópia interrompida nunca vira "pasta do agente que já existe".
    NOVA="$CASA/.agente-novo-$$"
    sudo -u "$AGENTE" mkdir -m 2770 "$NOVA" || { rm -rf "$MODELO"; erro "não consegui criar a pasta provisória como $AGENTE"; }
    sudo -u "$AGENTE" chmod 2770 "$NOVA"
    sudo -u "$AGENTE" cp -r --no-preserve=mode,ownership "$MODELO/." "$NOVA/" || { rm -rf "$MODELO"; erro "não consegui copiar o modelo (apague $NOVA e rode de novo)"; }
    rm -rf "$MODELO"
    sudo -u "$AGENTE" mv -T "$NOVA" "$PASTA" || erro "não consegui dar o nome final a $PASTA (apague $NOVA e rode de novo)"
    ok "pasta do agente criada em $PASTA"
  else
    [ -d "$PASTA" ] && [ ! -L "$PASTA" ] || erro "$PASTA existe mas não é uma pasta comum; confira à mão antes de seguir"
    ok "pasta do agente já existe em $PASTA (não mexi nela)"
    # Conta criada agora, mas a pasta já estava lá (casa antiga preservada)? Então
    # há memória de alguém: isto é recuperação, não agente novo. Sem a marca.
    if [ "$NOVA_CONTA" = 1 ]; then rm -f "$DIR/estado/primeiro-pareamento"; fi
  fi

  # ── O serviço que liga sozinho (fica desligado até o "ligar") ───────────
  cat > "/etc/systemd/system/ponte-$NOME.service" <<EOF
[Unit]
Description=Ponte do agente ($NOME)
After=network-online.target
Wants=network-online.target

[Service]
User=$PONTE
WorkingDirectory=$DIR
# No boot o Wi-Fi pode demorar mais que o "rede pronta" do sistema: espera até
# ~2 min o endereço do Telegram responder (cada consulta limitada a 3 s) e depois
# liga de qualquer jeito. TimeoutStartSec com folga para a espera não ser cortada.
ExecStartPre=/bin/sh -c "for i in \$\$(seq 1 24); do timeout 3 getent hosts api.telegram.org >/dev/null 2>&1 && exit 0; sleep 2; done; exit 0"
TimeoutStartSec=300
ExecStart=$NODE $DIR/ponte.mjs
Restart=always
RestartSec=60
UMask=0077

[Install]
WantedBy=multi-user.target
EOF
  systemctl daemon-reload
  ok "serviço ponte-$NOME criado (ainda desligado)"
  echo
  echo "Próximos passos (Parte 4 do guia):"
  echo "  1. sudo nano $DIR/ponte.env   → cole o token e o nome do agente"
  echo "  2. sudo -iu $AGENTE codex login --device-auth"
  echo "  3. teste e pareamento (Parte 6); depois: sudo bash linux/instalar-agente.sh ligar $NOME"
  exit 0
fi

# ── ligar: tranca o acesso.json e liga o serviço ───────────────────────────
[ -f "$DIR/ponte.mjs" ] || erro "rode primeiro: sudo bash linux/instalar-agente.sh preparar $NOME --agente <Nome> --dono <Nome>"
rc=0; acesso_estado || rc=$?
case "$rc" in
  0) ;;
  1) erro "ninguém pareado ainda: rode o pareamento (guia) antes" ;;
  3) erro "não consegui conferir o pareamento: o Node falhou ou não está instalado (guia)" ;;
  4) erro "não achei o acesso.json da ponte: rode o preparar de novo (ele cria) e pareie (guia)" ;;
  *) erro "o acesso.json da ponte não é um arquivo comum, está ilegível ou fora do formato: veja o linux/SOCORRO.md, item 11" ;;
esac
# As contas de novo (alguém pode ter mexido depois do preparar).
tem_poder "$AGENTE" && erro "a conta $AGENTE ganhou poderes de administrador (grupo ou regra do sudo); tire antes de ligar"
X="$(grupos_extras "$AGENTE")"; [ -z "$X" ] || erro "a conta $AGENTE entrou em $(grupos_resumo "$X" "$AGENTE"); tire antes de ligar: sudo gpasswd -d $AGENTE <grupo>"
X="$(grupos_extras "$PONTE" "$AGENTE")"; [ -z "$X" ] || erro "a conta $PONTE entrou em $(grupos_resumo "$X" "$PONTE"); tire antes de ligar: sudo gpasswd -d $PONTE <grupo>"
uid_unico "$PONTE"; uid_unico "$AGENTE"
grupos_fechados
# Contas novas desde o preparar: fecha de novo (a ponte prova na partida).
fechar_casas
R_PONTE="$(regras_sudo "$PONTE")"
if [ "$(id -u "$PONTE" 2>/dev/null || echo 0)" = 0 ] || id -Gn "$PONTE" | tr ' ' '\n' | grep -qxE 'sudo|admin|wheel|root' || [ "$R_PONTE" = ERRO ] || grep -vqE "^[[:space:]]+\($AGENTE\) NOPASSWD: ALL\$" <<<"$R_PONTE"; then
  erro "a conta $PONTE tem poderes além da regra da ponte; confira /etc/sudoers.d e os grupos dela"
fi
# Daqui em diante, falha com uma ponte anterior guardada = volta para ela e religa.
# A cópia .anterior só é apagada quando uma versão fica pronta de verdade.
falha() {
  # Restaura se o PAR guardado é diferente do instalado (permite terminar uma
  # restauração que parou no meio).
  if [ -f "$DIR/ponte.mjs.anterior" ] && versao_ok "$DIR/VERSAO.anterior" \
     && { ! cmp -s "$DIR/ponte.mjs.anterior" "$DIR/ponte.mjs" || ! cmp -s "$DIR/VERSAO.anterior" "$DIR/VERSAO"; }; then
    if install -o root -g root -m 644 "$DIR/ponte.mjs.anterior" "$DIR/ponte.mjs" \
       && install -o root -g root -m 644 "$DIR/VERSAO.anterior" "$DIR/VERSAO"; then
      if systemctl restart "ponte-$NOME.service" 2>/dev/null; then
        echo "↩️  a versão nova falhou: voltei os arquivos para a ponte anterior e pedi para religar." >&2
        echo "   Ainda NÃO está confirmado que ela ficou pronta: rode de novo  sudo bash linux/instalar-agente.sh ligar $NOME" >&2
      else
        echo "↩️  voltei os arquivos para a ponte anterior, mas o serviço NÃO religou: journalctl -u ponte-$NOME -n 30" >&2
      fi
    else
      echo "⚠️  não consegui voltar os arquivos da ponte anterior (ficaram como .anterior em $DIR)" >&2
    fi
  fi
  erro "$*"
}
{ chown root:"$PONTE" "$DIR/acesso.json" && chmod 640 "$DIR/acesso.json" \
  && chown root:root "$DIR" "$DIR/ponte.mjs" "$DIR/VERSAO" && chmod 755 "$DIR" && chmod 644 "$DIR/ponte.mjs" "$DIR/VERSAO"; } \
  || falha "não consegui acertar as permissões dos arquivos da ponte em $DIR"
if systemctl is-active --quiet "ponte-$NOME.service"; then
  systemctl stop "ponte-$NOME.service" || falha "não consegui parar a ponte que estava rodando"
fi
sudo -u "$PONTE" "$NODE" "$DIR/ponte.mjs" --conferir || falha "a conferência falhou: leia a mensagem acima"
systemctl enable "ponte-$NOME.service" >/dev/null 2>&1 || falha "não consegui deixar a ponte ligando sozinha (systemctl enable)"
# Pronto de verdade = ESTA partida do serviço (o InvocationID do systemd, sem
# depender do relógio) escreveu "PONTE-PRONTA" (a 1ª busca no Telegram deu
# certo: token, Groq, sem 409/401) e continua no ar.
systemctl restart "ponte-$NOME.service" || falha "o serviço não partiu: journalctl -u ponte-$NOME -n 30"
INV="$(systemctl show -p InvocationID --value "ponte-$NOME.service")" || falha "não consegui consultar o serviço: systemctl status ponte-$NOME"
[ -n "$INV" ] || falha "não consegui identificar a partida do serviço: systemctl status ponte-$NOME"
# Prazo do instalador para confirmar a prontidão: 15 min, contados no relógio (não em voltas).
# Somando os tetos de cada etapa da partida (rede ~30 s, Groq até 3 tentativas ~4 min, versão
# do Codex 60 s, checagens locais com 30-60 s cada) a conta passa de 8 min num computador antigo.
# Se o prazo vencer com a ponte ainda no ar, ela NÃO é dada como quebrada: o aviso manda acompanhar.
LIMITE=$((SECONDS + 900))
while [ "$SECONDS" -lt "$LIMITE" ]; do
  sleep 3
  NOVAS="$(journalctl _SYSTEMD_INVOCATION_ID="$INV" --no-pager -o cat 2>&1)" || falha "não consegui ler o registro do serviço: $NOVAS"
  # Parada = a linha "[hora] PONTE-PAROU: ..." que só a própria ponte escreve ao
  # parar (um "❌" vindo de outro programa no registro não conta).
  if grep -qE '^\[[^]]*\] PONTE-PAROU: ' <<<"$NOVAS"; then grep -E '^\[[^]]*\] PONTE-PAROU: |^   👉 ' <<<"$NOVAS" | tail -2; falha "a ponte parou: leia as linhas acima (e o SOCORRO.md)"; fi
  # A partida mudou (o serviço reiniciou antes de ficar pronto) = ela parou no meio.
  [ "$(systemctl show -p InvocationID --value "ponte-$NOME.service")" = "$INV" ] \
    || falha "a ponte reiniciou antes de ficar pronta: journalctl -u ponte-$NOME -n 30"
  # Só a linha da própria ponte: "[hora] PONTE-PRONTA: ..." no começo (um caminho
  # com esse texto no meio de outra linha não conta).
  if grep -qE '^\[[^]]*\] PONTE-PRONTA: ' <<<"$NOVAS"; then
    sleep 2
    systemctl is-active --quiet "ponte-$NOME.service" && [ "$(systemctl show -p InvocationID --value "ponte-$NOME.service")" = "$INV" ] \
      || falha "a ponte caiu logo depois de ligar: journalctl -u ponte-$NOME -n 30"
    rm -f "$DIR/ponte.mjs.anterior" "$DIR/VERSAO.anterior"   # a nova provou que funciona
    ok "ponte-$NOME ligada (e liga sozinha quando o computador ligar)"; exit 0
  fi
done
if systemctl is-active --quiet "ponte-$NOME.service" && [ "$(systemctl show -p InvocationID --value "ponte-$NOME.service")" = "$INV" ]; then
  erro "a ponte está no ar, mas ainda não confirmou em 15 minutos (computador lento ou rede ruim). Acompanhe com: journalctl -fu ponte-$NOME (procure PONTE-PRONTA ou PONTE-PAROU)"
fi
falha "a ponte não ficou pronta em 15 minutos: journalctl -u ponte-$NOME -n 30"
