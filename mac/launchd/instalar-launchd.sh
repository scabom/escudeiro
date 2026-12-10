#!/bin/bash
# Instala as rotinas do macOS (LaunchAgents) de um agente e, com --ligar, liga.
#
# Uso:
#   bash <pasta do Escudeiro>/mac/launchd/instalar-launchd.sh <pasta do agente> [rotinas...]          → só mostra o que faria
#   bash <pasta do Escudeiro>/mac/launchd/instalar-launchd.sh <pasta do agente> --ligar [rotinas...]
#
# Rotinas: bom-dia backup confere-backup vigia-atrasos (padrão: todas).
# Horários (variáveis de ambiente, opcionais):
#   HORA_BOM_DIA=7 MINUTO_BOM_DIA=10 HORA_BACKUP=22 MINUTO_BACKUP=0 HORA_CONFERE=22 MINUTO_CONFERE=40
# Rótulo: ROTULO=com.escudeiro.<nome-da-pasta-em-minúsculas> (padrão).
#
# ⚠️ POR QUE AS ROTINAS NÃO RODAM DA PASTA DO AGENTE: o agente escreve na pasta
# dele (no Codex, é a única pasta onde a cerca deixa escrever). Se o launchd
# rodasse um script de lá, bastaria o agente (ou um texto malicioso que ele leu)
# mudar esse script para o código rodar mais tarde FORA da cerca, com rede e com
# as permissões da sua conta. Por isso este instalador:
#   1. copia os scripts DO PACOTE (não os da pasta do agente) para
#      ~/Library/Application Support/Escudeiro/<rótulo>/ e tira a permissão de escrita;
#   2. faz ali uma cópia conferida do escudeiro.conf (lida como dado, nunca
#      executada) e recusa programa ou arquivo de token DENTRO da pasta do agente;
#   3. manda os logs e as marcas das rotinas para ~/Library/Logs/Escudeiro/<rótulo>/.
# Da pasta do agente as rotinas só LEEM dados (lembretes.txt) e enviam a pasta no backup.
# Consequência: mudou o escudeiro.conf ou atualizou o Escudeiro? Rode este instalador de novo.
#
# Para desligar uma rotina depois:
#   launchctl bootout gui/$(id -u) ~/Library/LaunchAgents/<rótulo>.<rotina>.plist
#
# Para testar sem mexer no sistema (gera tudo numa pasta de teste, sem launchctl):
#   ESCUDEIRO_TESTE_EM=/tmp/teste-escudeiro bash .../instalar-launchd.sh <pasta do agente> --ligar
set -u
AQUI="$(cd "$(dirname "$0")" && pwd)"
PACOTE="$(cd "$AQUI/../.." && pwd)"
PASTA="${1:-}"
[ -n "$PASTA" ] && [ -d "$PASTA" ] || { echo "uso: $0 <pasta do agente> [--ligar] [rotinas...]"; exit 1; }
PASTA="$(cd "$PASTA" && pwd -P)"
shift
LIGAR=0
[ "${1:-}" = "--ligar" ] && { LIGAR=1; shift; }
ROTINAS=("$@")
[ ${#ROTINAS[@]} -gt 0 ] || ROTINAS=(bom-dia backup confere-backup vigia-atrasos)

BASE=$(basename "$PASTA" | tr '[:upper:]' '[:lower:]' | tr -c 'a-z0-9\n' '-')
ROTULO="${ROTULO:-com.escudeiro.$BASE}"
# Sempre em minúsculas: o disco do Mac não diferencia maiúsculas, e "PROJETO" e "projeto" seriam
# a mesma instalação.
ROTULO=$(printf '%s' "$ROTULO" | LC_ALL=C tr 'A-Z' 'a-z')
case "$ROTULO" in ''|.*|*[!A-Za-z0-9._-]*) echo "❌ rótulo inválido: $ROTULO (só letras, números, ponto e hífen)"; exit 1 ;; esac

if [ -n "${ESCUDEIRO_TESTE_EM:-}" ]; then
  DESTINO="$ESCUDEIRO_TESTE_EM/LaunchAgents"
  INSTALADO="$ESCUDEIRO_TESTE_EM/Application Support/Escudeiro/$ROTULO"
  LOGS_ROTINAS="$ESCUDEIRO_TESTE_EM/Logs/Escudeiro/$ROTULO"
else
  DESTINO="$HOME/Library/LaunchAgents"
  INSTALADO="$HOME/Library/Application Support/Escudeiro/$ROTULO"
  LOGS_ROTINAS="$HOME/Library/Logs/Escudeiro/$ROTULO"
fi

# Tudo o que exige cuidado (conferir a configuração, copiar, gerar os plists com
# um serializador de verdade, o plistlib) fica no Python da Apple, isolado (-I).
# Ele grava, um por linha, os plists que gerou.
GERADOS_ARQ=$(mktemp -t escudeiro-plists) || exit 1
trap 'rm -f "$GERADOS_ARQ"' EXIT
/usr/bin/python3 -I - "$PACOTE" "$PASTA" "$INSTALADO" "$LOGS_ROTINAS" "$DESTINO" "$ROTULO" "$LIGAR" "${ROTINAS[@]}" > "$GERADOS_ARQ" <<'PY'
import os, plistlib, re, shlex, shutil, stat, sys, tempfile, unicodedata

pacote, pasta, instalado, logs, destino, rotulo, ligar = sys.argv[1:8]
rotinas = sys.argv[8:]
ligar = ligar == "1"
home = os.path.expanduser("~")
origem = os.path.join(pacote, "modelo", "ferramentas")
COPIAR = ["comum.sh", "rotina-vigiada.sh", "bom-dia.sh", "backup.sh", "confere-backup.sh",
          "lembretes.sh", "vigia-atrasos.py", "avisar-telegram.sh"]
CHAVES = ["NOME_AGENTE", "NOME_DONO", "TELEGRAM_ENV", "TELEGRAM_CHAT_ID", "TELEGRAM_ACESSO",
          "BACKUP_DESTINO", "BACKUP_ORIGENS", "RCLONE", "RCLONE_CACERT", "CLAUDE_TOKEN_ARQUIVO"]
PATH = "%s/.local/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin" % home


def erro(msg):
    print("❌ " + msg, file=sys.stderr)
    sys.exit(1)


def _sob(a, b):
    return a == b or a.startswith(b.rstrip(os.sep) + os.sep)


def dentro(caminho, de):
    return _sob(os.path.realpath(caminho), os.path.realpath(de))


def contem_por_identidade(de_fora, pasta_agente):
    """Verdadeiro se de_fora é a própria pasta do agente ou uma pasta ACIMA dela, comparando a
    identidade no disco (o Mac pode não diferenciar maiúsculas na grafia). Na dúvida, verdadeiro."""
    if not os.path.exists(de_fora):
        return False
    q = os.path.realpath(pasta_agente)
    try:
        while True:
            if os.path.samefile(q, de_fora):
                return True
            cima = os.path.dirname(q)
            if cima == q:
                return False
            q = cima
    except OSError:
        return True


def elos(caminho, limite=40):
    """Todos os lugares por onde a resolução do caminho passa, um pedaço por vez, seguindo
    cada link (inclusive links que apontam para outros links). Se qualquer um desses lugares
    estiver na pasta do agente, ele pode trocar o que é executado."""
    vistos, pedacos, atual, saltos = [], [p for p in caminho.split(os.sep) if p], os.sep, 0
    while pedacos:
        p = pedacos.pop(0)
        if p == ".":
            continue
        if p == "..":
            atual = os.path.dirname(atual)
            continue
        cand = os.path.join(atual, p)
        vistos.append(cand)
        if os.path.islink(cand):
            saltos += 1
            if saltos > limite:
                raise ValueError("links demais (laço?)")
            alvo = os.readlink(cand)
            if os.path.isabs(alvo):
                atual = os.sep
            pedacos = [q for q in alvo.split(os.sep) if q] + pedacos
        else:
            atual = cand
    vistos.append(atual)
    return vistos


def mexivel_pelo_agente(caminho, pasta_agente):
    """Verdadeiro se o agente consegue trocar o que está neste caminho: o lugar escrito, cada
    pasta do meio, cada link da cadeia (externo -> interno -> externo também) ou o destino
    final caem dentro da pasta do agente. Na dúvida (laço de links), recusa."""
    bases = {os.path.normpath(pasta_agente), os.path.realpath(pasta_agente)}
    try:
        lugares = elos(caminho)   # o valor ORIGINAL: elos resolve links e ".." na ordem do sistema
    except (OSError, ValueError):
        return True
    lugares.append(os.path.realpath(caminho))
    if any(_sob(os.path.normpath(l), b) for l in lugares for b in bases):
        return True
    # Comparar só a grafia não basta: no macOS "Agente" e "agente" são a mesma pasta.
    # Por isso cada lugar (e cada pasta acima dele) também é comparado pela IDENTIDADE no
    # disco com a pasta do agente.
    return any(_sob_identidade(l, pasta_agente) for l in lugares)


def _sob_identidade(lugar, pasta_agente):
    q = os.path.normpath(lugar)
    while True:
        try:
            if os.path.exists(q) and os.path.samefile(q, pasta_agente):
                return True
        except OSError:
            return True
        pai = os.path.dirname(q)
        if pai == q:
            return False
        q = pai


def hora(var, padrao, maximo):
    v = os.environ.get(var, str(padrao))
    if not re.fullmatch(r"\d{1,2}", v) or int(v) > maximo:
        erro("%s=%s não é um horário válido (0 a %d)" % (var, v, maximo))
    return int(v)


# --- 1. a configuração, lida como DADO (as mesmas regras do ler_conf do comum.sh) ---
def ler_conf(arq):
    conf = {}
    if not os.path.isfile(arq):
        return conf
    with open(arq, encoding="utf-8") as f:
        for linha in f:
            m = re.match(r"^\s*([A-Z_][A-Z0-9_]*)=(.*)$", linha.rstrip("\r\n"))
            if not m or m.group(1) not in CHAVES:
                continue
            v = m.group(2)
            if v.startswith('"'):
                v = v[1:].split('"', 1)[0]
            elif v.startswith("'"):
                v = v[1:].split("'", 1)[0]
            else:
                v = re.split(r"\s#", v, 1)[0].rstrip()
            v = v.replace("${HOME}", home).replace("$HOME", home)
            if v == "~" or v.startswith("~/"):
                v = home + v[1:]
            conf[m.group(1)] = v
    return conf


conf = ler_conf(os.path.join(pasta, "escudeiro.conf"))
# Marcador de modelo ({{...}}) = vazio, ANTES de decidir qualquer coisa.
for k, v in list(conf.items()):
    if "{{" in v:
        conf[k] = ""
# Com a ponte (TELEGRAM_ACESSO de verdade), o TELEGRAM_CHAT_ID é ignorado: sai antes da conferência.
if conf.get("TELEGRAM_ACESSO"):
    conf.pop("TELEGRAM_CHAT_ID", None)
for k, v in list(conf.items()):
    if '"' in v or any(ord(c) < 32 for c in v):
        erro("escudeiro.conf: %s tem aspas ou caractere de controle" % k)
    if "{{" in v:
        conf[k] = ""
# Programas e arquivos de token/chat que as rotinas usam NÃO podem morar na pasta do agente:
# o agente poderia trocá-los (programa = código fora da cerca; token = desviar as mensagens).
# Só caminho ABSOLUTO: um relativo seria conferido a partir desta pasta e usado, depois, a
# partir da pasta de trabalho da rotina (outro lugar). O caminho conferido é exatamente o
# que vai gravado na cópia instalada.
CAMINHOS = ("TELEGRAM_ENV", "TELEGRAM_ACESSO", "RCLONE", "RCLONE_CACERT", "CLAUDE_TOKEN_ARQUIVO")


def caminho_seguro(k, v):
    if not os.path.isabs(v):
        erro("escudeiro.conf: %s=%s não é caminho absoluto. Use o caminho completo (pode começar com $HOME ou ~/)." % (k, v))
    v = os.path.normpath(v)
    # Confere o lugar escrito (sem resolver link), o destino real e as pastas do meio.
    if mexivel_pelo_agente(v, pasta):
        erro("escudeiro.conf: %s aponta para DENTRO da pasta do agente (%s). Mova para fora e rode de novo." % (k, v))
    return v


conf_original = dict(conf)   # valores como escritos (só com ~ e $HOME expandidos), antes de normalizar
for k in CAMINHOS:
    if conf.get(k):
        conf[k] = caminho_seguro(k, conf[k])
# Os segredos vão para a cópia instalada pelo caminho FÍSICO resolvido a partir do valor ORIGINAL
# (os.path.realpath segue cada link antes de aplicar o ".." seguinte, como o sistema ao abrir):
# é exatamente o arquivo que o iniciar.sh e as rotinas abrem.
SEGREDOS = ("TELEGRAM_ENV", "TELEGRAM_ACESSO", "CLAUDE_TOKEN_ARQUIVO")
for k in SEGREDOS:
    if conf.get(k):
        conf[k] = os.path.realpath(conf_original[k])
        # O caminho GRAVADO (o físico) também tem de estar fora do alcance do agente, com ou sem
        # backup: um link seguido de ".." pode levar a outro lugar que o caminho normalizado.
        if mexivel_pelo_agente(conf[k], pasta):
            erro("escudeiro.conf: %s, resolvido, aponta para DENTRO da pasta do agente (%s). Mova para fora e rode de novo."
                 % (k, conf[k]))
if conf.get("TELEGRAM_CHAT_ID") and not re.fullmatch(r"-?\d+", conf["TELEGRAM_CHAT_ID"]):
    erro("escudeiro.conf: TELEGRAM_CHAT_ID tem de ser só números")
# Destino do backup: só remote com nome ("meu-drive:pasta"). Nada de remote montado na hora
# (":sftp,host=...:"), que mandaria seus arquivos para um lugar que não está no rclone config.
dest = conf.get("BACKUP_DESTINO", "")
if dest and not re.fullmatch(r"[A-Za-z0-9_][A-Za-z0-9_.+@ -]*:.*", dest):
    erro('escudeiro.conf: BACKUP_DESTINO tem de ser "<nome do remote>:<pasta>" (remote criado com rclone config)')
if dest and not conf.get("RCLONE"):
    for d in PATH.split(":"):
        c = os.path.join(d, "rclone")
        if os.path.isfile(c) and os.access(c, os.X_OK):
            conf["RCLONE"] = c
            break
if conf.get("RCLONE"):
    # Vale também para o rclone achado sozinho no PATH (que pode ter pasta relativa).
    conf["RCLONE"] = caminho_seguro("RCLONE", conf["RCLONE"])

# Segredos (token do bot, lista de acesso, token do Claude) NUNCA dentro de uma pasta do backup:
# o rclone mandaria o arquivo para a nuvem se o nome escapasse dos filtros. Mesma checagem que
# protege a pasta do agente (lugar escrito, pastas do meio, cada link e o destino final).
# Sem TELEGRAM_ENV, as rotinas usariam o .env padrão do canal: ele é conferido como o explícito,
# entra na lista de segredos (abaixo) e é gravado na cópia instalada pelo caminho físico.
if not conf.get("TELEGRAM_ENV"):
    env_padrao = os.path.join(home, ".claude", "channels", "telegram", ".env")
    if mexivel_pelo_agente(env_padrao, pasta):
        erro("o token padrão do Telegram (%s) aponta para DENTRO da pasta do agente. Corrija e rode de novo." % env_padrao)
    conf_original["TELEGRAM_ENV"] = env_padrao
    conf["TELEGRAM_ENV"] = os.path.realpath(env_padrao)

if dest:
    origens_bk = [pasta]
    origens_fisicas = []
    for item in conf.get("BACKUP_ORIGENS", "").split(":"):
        if not item:
            continue
        o = item.rsplit("=", 1)[0] if "=" in item else item
        if o == "~" or o.startswith("~/"):
            o = home + o[1:]
        # Origem relativa seria lida a partir de pastas diferentes (aqui, na conferência e no rclone).
        if not os.path.isabs(o):
            erro("escudeiro.conf: BACKUP_ORIGENS tem uma pasta que não é caminho absoluto (%s). "
                 "Use o caminho completo (pode começar com $HOME ou ~/)." % o)
        # Uma origem extra cujo caminho (pastas do meio, links) o agente possa trocar seria
        # redirecionada para qualquer pasta legível pela conta: recusa.
        if mexivel_pelo_agente(o, pasta):
            erro("escudeiro.conf: a pasta %s do BACKUP_ORIGENS fica ao alcance do agente (ou passa por ele). "
                 "Tire-a do backup e rode de novo." % o)
        origens_bk.append(o)
        # A rotina usa o caminho FÍSICO validado (não o escrito), com o mesmo nome no destino.
        fis = os.path.realpath(o)
        # O caminho escrito tem de abrir uma PASTA, e a MESMA que o caminho físico gravado.
        try:
            mesma = os.path.isdir(o) and os.path.samefile(o, fis)
        except OSError:
            mesma = False
        if not mesma:
            erro("escudeiro.conf: a pasta %s do BACKUP_ORIGENS não existe, não é pasta ou não leva à mesma "
                 "pasta pelo caminho real. Corrija e rode de novo." % o)
        if ":" in fis or "=" in fis:
            erro("escudeiro.conf: a pasta %s do BACKUP_ORIGENS tem ':' ou '=' no caminho; não dá para usá-la." % o)
        if "=" in item:
            apelido = item.rsplit("=", 1)[1]
            if not re.fullmatch(r"[A-Za-z0-9._-]+", apelido) or apelido.startswith("."):
                erro("escudeiro.conf: o apelido %s (BACKUP_ORIGENS) só pode ter letras, números, ponto e hífen." % apelido)
            origens_fisicas.append("%s=%s" % (fis, apelido))
        elif os.path.basename(fis) == os.path.basename(o.rstrip(os.sep)):
            # Sem apelido e com o mesmo nome final: fica como antes (mesma pasta no destino).
            origens_fisicas.append(fis)
        else:
            # O caminho real tem outro nome final (passa por atalho): para manter a pasta do destino,
            # o nome escrito vira apelido, e ele precisa ser simples.
            apelido = os.path.basename(o.rstrip(os.sep))
            if not re.fullmatch(r"[A-Za-z0-9._-]+", apelido) or apelido.startswith("."):
                erro("escudeiro.conf: a pasta %s passa por um atalho; dê a ela um apelido simples no "
                     "BACKUP_ORIGENS (caminho=apelido) e rode de novo." % o)
            origens_fisicas.append("%s=%s" % (fis, apelido))
    # Os segredos configurados e a pasta de pareamento do plugin do Telegram (access.json e
    # approved/, onde os nomes dos arquivos são IDs de chat).
    protegidos = [(k, conf_original[k]) for k in SEGREDOS if conf_original.get(k)]
    protegidos.append(("pareamento do Telegram", os.path.join(home, ".claude", "channels", "telegram")))
    # A configuração do rclone (credenciais do destino). O instalador NÃO executa o rclone (o
    # caminho dele vem de uma configuração que o agente edita): protege a pasta padrão inteira; o
    # arquivo efetivo é conferido de novo pelo backup, a cada execução, com o rclone já validado.
    protegidos.append(("configuração do rclone", os.path.join(home, ".config", "rclone")))
    for nome, s_orig in protegidos:
        lugares = {os.path.normpath(s_orig), os.path.realpath(s_orig)}
        for o in origens_bk:
            bases = {os.path.normpath(o), os.path.realpath(o)}
            # Nos dois sentidos: segredo dentro da origem OU origem dentro do segredo (ex.: approved/).
            if mexivel_pelo_agente(s_orig, o) or any(_sob(l.lower(), b.lower()) or _sob(b.lower(), l.lower())
                                                     for l in lugares for b in bases):
                erro("escudeiro.conf: %s fica DENTRO de uma pasta do backup (%s). Tire essa pasta do backup "
                     "(ou mova o arquivo para fora dela) e rode de novo." % (nome, o))

if dest:
    # Nomes finais no destino únicos (sem diferenciar maiúsculas, como o backup), incluindo a pasta
    # do agente: um conflito faria o backup abortar inteiro na primeira execução.
    nomes = [os.path.basename(pasta.rstrip(os.sep))]
    for item in origens_fisicas:
        nomes.append(item.rsplit("=", 1)[1] if "=" in item else os.path.basename(item.rstrip(os.sep)))
    vistos = set()
    for n in nomes:
        # Forma NFC + casefold (comparação Unicode sem caixa): a MESMA chave da função minusculo do
        # backup.sh (também no Python da Apple), então os dois concordam em qualquer letra e grafia.
        n_min = unicodedata.normalize("NFC", n).casefold()
        if n_min in vistos:
            erro("escudeiro.conf: duas pastas do backup iriam para o mesmo nome no destino (%s). Dê apelidos "
                 "diferentes no BACKUP_ORIGENS (caminho=apelido) e rode de novo." % n)
        vistos.add(n_min)
    conf["BACKUP_ORIGENS"] = ":".join(origens_fisicas)
    # Backup ligado exige um rclone achado e validado AGORA: a rotina instalada não procura outro.
    if not conf.get("RCLONE"):
        erro("BACKUP_DESTINO configurado, mas não achei o rclone. Instale-o (ou indique RCLONE) e rode de novo.")
    # O executável é gravado pelo caminho FÍSICO resolvido a partir do valor ORIGINAL (o que o
    # sistema abriria), e esse arquivo tem de ser regular, executável e fora do alcance do agente.
    rc_orig = conf_original.get("RCLONE") or conf["RCLONE"]
    rc_fis = os.path.realpath(rc_orig)
    if not (os.path.isfile(rc_orig) and os.path.isfile(rc_fis) and os.path.samefile(rc_orig, rc_fis)
            and os.access(rc_fis, os.X_OK)):
        erro("RCLONE (%s) não é um arquivo executável. Corrija e rode de novo." % rc_orig)
    if mexivel_pelo_agente(rc_orig, pasta) or mexivel_pelo_agente(rc_fis, pasta):
        erro("RCLONE (%s) fica ao alcance do agente. Corrija e rode de novo." % rc_orig)
    conf["RCLONE"] = rc_fis

# O pareamento automático do plugin (access.json e approved/) decide o destinatário dos avisos
# quando não há TELEGRAM_ACESSO nem TELEGRAM_CHAT_ID: ele não pode estar ao alcance do agente,
# com ou sem backup (cada pasta do meio e cada link conferidos).
canal = os.path.join(home, ".claude", "channels", "telegram")
for c in (canal, os.path.join(canal, "access.json"), os.path.join(canal, "approved")):
    if mexivel_pelo_agente(c, pasta):   # existindo ou não: confere cada pasta do meio
        erro("o pareamento do Telegram (%s) aponta para DENTRO da pasta do agente. Corrija e rode de novo." % c)


# Os valores FINAIS (já resolvidos) são conferidos ANTES da prévia e antes de tocar na instalação
# existente: aspa, barra invertida ou caractere de controle mudariam a leitura da cópia instalada
# (que é lida LITERALMENTE pelas rotinas, sem expandir $HOME nem ~).
for k in CHAVES:
    v = conf.get(k) or ""
    if '"' in v or "\\" in v or any(ord(c) < 32 or ord(c) == 127 for c in v):
        erro("escudeiro.conf: %s, depois de resolvido, tem aspa, barra invertida ou caractere de controle. "
             "Use um caminho/valor sem esses caracteres." % k)

# As pastas do PATH das rotinas (o do plist e o que a rotina-vigiada.sh exporta) não podem estar ao
# alcance do agente: um programa posto ali rodaria fora da cerca.
for d in ([os.path.join(home, ".bun", "bin")] + PATH.split(":")):
    if mexivel_pelo_agente(d, pasta):
        erro("a pasta %s, do PATH das rotinas, fica ao alcance do agente. Corrija e rode de novo." % d)

# A pasta dos plists (o que o launchd executa) NÃO pode estar ao alcance do agente: nem dentro da pasta do agente, nem ao alcance
# dele por pasta do meio ou atalho, nem contendo a pasta do agente.
if (dentro(destino, pasta) or dentro(pasta, destino) or contem_por_identidade(destino, pasta)
        or mexivel_pelo_agente(destino, pasta)):
    erro("a pasta dos LaunchAgents (%s) fica ao alcance do agente. Corrija e rode de novo." % destino)

ROTINAS_CONHECIDAS = ("bom-dia", "backup", "confere-backup", "vigia-atrasos")
# Rótulo já usado por OUTRO agente? ("pasta teste" e "pasta-teste" dão o mesmo rótulo padrão.)
# Os plists existentes com esse rótulo dizem de qual pasta eles são; outra pasta → recusa.
if os.path.isdir(destino):
    for nome_p in sorted(os.listdir(destino)):
        # Rótulo EXATO (sem diferenciar maiúsculas): <rótulo>.<rotina>.plist, com <rotina> conhecida.
        # Nome comparado SEM diferenciar maiúsculas (".PLIST", ".BOM-DIA" no disco do Mac são o mesmo
        # arquivo); o nome real fica para abrir.
        if not nome_p.casefold().endswith(".plist"):
            continue
        base_p = nome_p[:-len(".plist")]
        r_canon = next((r for r in ROTINAS_CONHECIDAS if base_p.casefold().endswith("." + r)), None)
        lab = base_p[:-len(r_canon) - 1] if r_canon else None
        if lab is not None and lab.casefold() == rotulo.casefold():
            try:
                # Sem seguir atalho e só arquivo comum (um atalho para um FIFO travaria a leitura).
                fd_p = os.open(os.path.join(destino, nome_p), os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK)
                with os.fdopen(fd_p, "rb") as f:
                    if not stat.S_ISREG(os.fstat(f.fileno()).st_mode):
                        raise ValueError("não é arquivo comum")
                    dados_p = plistlib.load(f)
                dono = dados_p.get("EnvironmentVariables", {}).get("ESCUDEIRO_PASTA")
                label_antigo = dados_p.get("Label")
            except Exception:
                dono, label_antigo = None, None
            # Mesma pasta = mesma IDENTIDADE no disco (o Mac não diferencia caixa no caminho).
            try:
                mesma = bool(dono) and os.path.samefile(dono, pasta)
            except OSError:
                mesma = False
            if not mesma:
                erro("o rótulo %s já é usado por outra pasta (%s). Escolha outro com ROTULO=... e rode de novo."
                     % (rotulo, dono or "não identificada"))
            # Instalação antiga com rótulo em maiúsculas (versões antes da 1.1): o serviço carregado
            # tem outro Label. Para não ficarem duas rotinas agendadas, pede para desligar a antiga antes.
            # O nome do arquivo e o Label têm de ser EXATAMENTE os canônicos (os que esta instalação
            # grava); qualquer outra grafia é instalação antiga → pede para remover antes.
            canonico = "%s.%s" % (rotulo, r_canon)
            if label_antigo != canonico or nome_p != canonico + ".plist":
                label_antigo = label_antigo or canonico
                # O plist só é apagado quando a consulta diz EXPLICITAMENTE que o serviço não existe
                # ("Could not find service"); erro de consulta preserva o arquivo e mostra o motivo.
                alvo_q = shlex.quote("gui/$UID/" + label_antigo).replace("$UID", "'\"$(id -u)\"'")
                erro("existe uma rotina antiga com o rótulo %s. Desligue-a antes e rode de novo:\n"
                     "   launchctl bootout %s 2>/dev/null; s=$(launchctl print %s 2>&1); "
                     "if [ $? -ne 0 ] && printf '%%s' \"$s\" | grep -qi 'could not find service'; "
                     "then rm -f -- %s; else echo \"a rotina ainda está carregada ou a consulta falhou: $s\"; fi"
                     % (label_antigo, alvo_q, alvo_q, shlex.quote(os.path.join(destino, nome_p))))

# --- 2. onde instalar ---
if (dentro(instalado, pasta) or dentro(pasta, instalado) or dentro(logs, pasta)
        or contem_por_identidade(instalado, pasta) or contem_por_identidade(logs, pasta)
        or mexivel_pelo_agente(instalado, pasta) or mexivel_pelo_agente(logs, pasta)):
    # Todos os elos (pastas do meio, links) da cópia instalada e dos logs: o plist aponta para lá.
    erro("a cópia instalada e os logs precisam ficar FORA do alcance da pasta do agente")
modelos = {
    "bom-dia":        ("bom-dia.sh", "/bin/bash", {"Hour": hora("HORA_BOM_DIA", 7, 23), "Minute": hora("MINUTO_BOM_DIA", 10, 59)}),
    "backup":         ("backup.sh", "/bin/bash", {"Hour": hora("HORA_BACKUP", 22, 23), "Minute": hora("MINUTO_BACKUP", 0, 59)}),
    "confere-backup": ("confere-backup.sh", "/bin/bash", {"Hour": hora("HORA_CONFERE", 22, 23), "Minute": hora("MINUTO_CONFERE", 40, 59)}),
    "vigia-atrasos":  ("vigia-atrasos.py", "/usr/bin/python3", None),
}
for r in rotinas:
    if r not in modelos:
        erro("não existe rotina '%s' (as que existem: %s)" % (r, " ".join(modelos)))
for nome in COPIAR:
    if not os.path.isfile(os.path.join(origem, nome)):
        erro("o pacote está incompleto: falta %s" % os.path.join(origem, nome))

ferr = os.path.join(instalado, "ferramentas")
conf_inst = os.path.join(instalado, "escudeiro.conf")

print("Pasta do agente:  %s" % pasta, file=sys.stderr)
print("Cópia instalada:  %s" % instalado, file=sys.stderr)
print("Logs das rotinas: %s" % logs, file=sys.stderr)
print("Configuração que as rotinas vão usar (confira):", file=sys.stderr)
for k in ("TELEGRAM_ENV", "TELEGRAM_ACESSO", "TELEGRAM_CHAT_ID", "BACKUP_DESTINO", "BACKUP_ORIGENS", "RCLONE"):
    print("   %s = %s" % (k, conf.get(k) or "(vazio)"), file=sys.stderr)
for nome in COPIAR:
    meu = os.path.join(pasta, "ferramentas", nome)
    if os.path.isfile(meu):
        with open(meu, "rb") as a, open(os.path.join(origem, nome), "rb") as b:
            if a.read() != b.read():
                print("⚠️  ferramentas/%s da pasta do agente é diferente da do pacote: as rotinas usam a do PACOTE." % nome,
                      file=sys.stderr)

if not ligar:
    for r in rotinas:
        print("→ criaria %s" % os.path.join(destino, "%s.%s.plist" % (rotulo, r)), file=sys.stderr)
    sys.exit(0)


# --- 3. copiar, e tirar a permissão de escrita ---
def destravar(p):
    # Só mexe em pastas e arquivos comuns da própria cópia instalada; atalho no meio → recusa
    # (chmod seguiria o atalho e mudaria a permissão de algo de fora).
    if os.path.islink(p):
        erro("%s é um atalho. Apague-o e rode de novo." % p)
    if os.path.isdir(p):
        # 1º confere a árvore INTEIRA (atalho ou arquivo com mais de um nome → recusa), só depois mexe.
        for raiz, dirs, arqs in os.walk(p):
            for n in dirs + arqs:
                c = os.path.join(raiz, n)
                if os.path.islink(c):
                    erro("%s é um atalho dentro da cópia instalada. Apague-o e rode de novo." % c)
                if n in arqs and os.stat(c, follow_symlinks=False).st_nlink != 1:
                    erro("%s tem mais de um nome (vínculo físico). Apague-o e rode de novo." % c)
        for raiz, dirs, arqs in os.walk(p):
            os.chmod(raiz, 0o700)
            for a in arqs:
                os.chmod(os.path.join(raiz, a), 0o600)


for p in (os.path.dirname(instalado), logs, destino):
    os.makedirs(p, exist_ok=True)
# Dentro da cópia instalada nada pode ser atalho (a pasta ferramentas, os scripts, a configuração)
# nem os plists: o launchd executaria o que estiver do outro lado do atalho.
for alvo in [instalado, ferr, conf_inst] + [os.path.join(ferr, n) for n in COPIAR] + \
        [os.path.join(destino, "%s.%s.plist" % (rotulo, r)) for r in rotinas]:
    if os.path.islink(alvo) or mexivel_pelo_agente(alvo, pasta):
        erro("%s é um atalho ou fica ao alcance do agente. Apague-o e rode de novo." % alvo)
    # Arquivo com mais de um nome (hard link): mudar permissão ou gravar nele mexeria no outro nome.
    if os.path.isfile(alvo) and os.stat(alvo, follow_symlinks=False).st_nlink != 1:
        erro("%s tem mais de um nome (vínculo físico). Apague-o e rode de novo." % alvo)
destravar(instalado)
os.makedirs(ferr, exist_ok=True)
for nome in COPIAR:
    # Revisor r90: nunca copiar POR CIMA do script que o launchd usa. Reinstalação interrompida no meio
    # deixaria o script truncado. Copia para um temporário exclusivo, ajusta a permissão e troca de uma vez.
    fd_tmp, scr_tmp = tempfile.mkstemp(prefix=".%s." % nome, dir=ferr)
    try:
        with os.fdopen(fd_tmp, "wb") as f, open(os.path.join(origem, nome), "rb") as o:
            shutil.copyfileobj(o, f)
            f.flush()
            os.fsync(f.fileno())
        os.chmod(scr_tmp, 0o500)
        os.replace(scr_tmp, os.path.join(ferr, nome))
    except BaseException:
        try:
            os.unlink(scr_tmp)
        except FileNotFoundError:
            pass
        raise
# Temporário EXCLUSIVO desta execução (mkstemp), na mesma pasta, trocado de uma vez com os.replace.
fd_tmp, conf_tmp = tempfile.mkstemp(prefix=".conf.", dir=instalado)
with os.fdopen(fd_tmp, "w", encoding="utf-8") as f:
    f.write("# Cópia conferida do escudeiro.conf, feita pelo instalar-launchd.sh. NÃO edite aqui:\n"
            "# edite o escudeiro.conf da pasta do agente e rode o instalador de novo.\n")
    for k in CHAVES:
        if conf.get(k):
            f.write('%s="%s"\n' % (k, conf[k]))
os.replace(conf_tmp, conf_inst)   # arquivo NOVO no lugar (nunca grava por cima de outro nome)
os.chmod(conf_inst, 0o400)
os.chmod(ferr, 0o500)
os.chmod(instalado, 0o500)
os.chmod(logs, 0o700)

# --- 4. os plists, gerados pelo plistlib (caminho com &, < ou acento não quebra nada) ---
for r in rotinas:
    script, interp, agenda = modelos[r]
    cmd = [interp] + (["-I"] if interp.endswith("python3") else []) + [os.path.join(ferr, script)]
    d = {
        "Label": "%s.%s" % (rotulo, r),
        "ProgramArguments": ["/bin/bash", os.path.join(ferr, "rotina-vigiada.sh"), r, "--avisar", "1", "--"] + cmd,
        # A pasta de trabalho é a cópia instalada, não a do agente: nada de lá entra
        # por acidente (um "python3 -c" procura módulos na pasta atual).
        "WorkingDirectory": instalado,
        "EnvironmentVariables": {
            "PATH": PATH,
            "LANG": "pt_BR.UTF-8",
            "ESCUDEIRO_PASTA": pasta,
            "ESCUDEIRO_CONF": conf_inst,
            "ESCUDEIRO_LOGS": logs,
        },
        "StandardOutPath": os.path.join(logs, "launchd-%s.log" % r),
        "StandardErrorPath": os.path.join(logs, "launchd-%s.log" % r),
    }
    if agenda:
        d["StartCalendarInterval"] = agenda
    else:
        d["StartInterval"] = 1800
    saida = os.path.join(destino, "%s.%s.plist" % (rotulo, r))
    fd_tmp, saida_tmp = tempfile.mkstemp(prefix=".%s." % r, dir=destino)
    with os.fdopen(fd_tmp, "wb") as f:
        plistlib.dump(d, f)
    os.replace(saida_tmp, saida)   # arquivo NOVO no lugar
    print(saida)
PY
[ $? -eq 0 ] || { echo "❌ nada foi ligado (veja a mensagem acima)."; exit 1; }

if [ "$LIGAR" = "0" ]; then
  echo "(só mostrei. Para instalar e ligar de verdade, rode de novo com --ligar)"
  exit 0
fi

FALHAS=0
N=0
while IFS= read -r saida; do
  [ -n "$saida" ] || continue
  N=$((N+1))
  r=$(basename "$saida" .plist); r="${r#"$ROTULO".}"
  if ! plutil -lint "$saida" >/dev/null; then
    echo "❌ plist inválido: $saida"; FALHAS=$((FALHAS+1)); continue
  fi
  if [ -n "${ESCUDEIRO_TESTE_EM:-}" ]; then
    echo "✅ gerado (teste, sem launchctl): $saida"; continue
  fi
  launchctl bootout "gui/$(id -u)" "$saida" 2>/dev/null
  if launchctl bootstrap "gui/$(id -u)" "$saida"; then echo "✅ ligado: $ROTULO.$r"
  else echo "❌ não consegui ligar $saida (veja: launchctl print gui/$(id -u)/$ROTULO.$r)"; FALHAS=$((FALHAS+1)); fi
done < "$GERADOS_ARQ"

if [ "$N" -ne "${#ROTINAS[@]}" ] || [ "$FALHAS" -gt 0 ]; then
  echo "❌ $FALHAS rotina(s) com problema (de ${#ROTINAS[@]} pedida(s))."
  exit 1
fi
echo "Pronto. Mudou o escudeiro.conf ou atualizou o Escudeiro? Rode este instalador de novo."
exit 0
