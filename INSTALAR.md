# Instalar o Escudeiro no Mac (jeito simples)

> **Este é o jeito simples**, na sua própria conta do Mac: o agente consegue ler o token do bot e
> não manda arquivos. O **recomendado** é o `mac/INSTALAR-MAC.md`: duas contas escondidas, o token
> longe do agente, envio de arquivos e áudio, com o motor Codex ou Claude. Tem um computador com
> **Linux** ligado 24 horas? `linux/INSTALAR-LINUX.md`.

Leva uns 30 a 40 minutos, com calma. Os comandos vão no **Terminal** (Cmd +
Espaço, digite "Terminal", Enter). Cole cada linha inteira e aperte Enter.

Nos exemplos, o agente se chama **Aurora**, o dono **Ana**, e a pasta do agente
fica em `~/agentes/aurora`. Troque pelos seus.

> Dica: evite pôr a pasta do agente dentro de Documentos, Mesa ou Downloads. O
> macOS bloqueia essas pastas para as rotinas em segundo plano.

---

## Parte A — comum aos dois jeitos

### A1. Programas
- **Python 3** (já vem com o macOS; teste com `python3 --version`. Se pedir para
  instalar as "ferramentas de linha de comando", aceite).
- **Node.js 18 ou mais novo** (nodejs.org, a versão LTS). Teste: `node --version`.

### A2. O bot do Telegram
1. No Telegram, abra uma conversa com **@BotFather**.
2. Mande `/newbot`, escolha um nome ("Aurora") e um usuário terminado em `bot`.
3. Ele te dá o **token** (algo como `1234567890:AAH...`). Guarde: é a chave do
   bot. Nunca mande o token por mensagem, e-mail ou print.

### A3. Copiar e batizar a pasta do agente
Entre na pasta onde você baixou o Escudeiro (a que tem este `INSTALAR.md`).
Nos exemplos ela está em `~/Downloads/escudeiro`; troque pelo seu caminho. Vários
passos adiante (C3, D3) voltam a ela:

    cd ~/Downloads/escudeiro
    mkdir -p ~/agentes
    cp -R modelo ~/agentes/aurora
    cp ~/agentes/aurora/escudeiro.conf.exemplo ~/agentes/aurora/escudeiro.conf
    python3 ferramentas/gerar-manuais.py --saida ~/agentes/aurora --nome Aurora --dono Ana \
      --personalidade "Aurora é calma, direta e bem-humorada. Explica sem complicar e sempre pergunta antes de mexer no que é importante."

Isso escreve o `CLAUDE.md` e o `AGENTS.md` já com o nome e a personalidade, e
preenche os nomes no caderninho, no `escudeiro.conf` e na memória sem perda.
Personalidade comprida? Escreva num arquivo e use `--personalidade-arquivo`.

Se não for usar o Codex, pode apagar o `AGENTS.md` (e vice-versa).

### A4. Escuta de áudio (opcional, sugerido)
1. Entre em **console.groq.com**, crie a conta (não pede cartão).
2. Em **API Keys**, clique em **Create API Key** e copie a chave (`gsk_...`).
3. Cole você mesmo, no computador (nunca pelo Telegram). No Claude Code:

       cd ~/agentes/aurora
       cp audio.json.exemplo audio.json
       open -e audio.json          # cole a chave no lugar de gsk_COLE_SUA_CHAVE_AQUI e salve
       chmod 600 audio.json

   No Codex no Mac, deixe sem áudio: o Codex roda com a mesma conta da ponte e
   conseguiria ler a chave, então a ponte não liga com ela (veja o item S3 do
   "Socorro da ponte" em `codex/LEIA-ME.md`).

O áudio vai para os servidores da Groq para ser transcrito.

---

## Parte B — com o Claude Code (o jeito principal)

### B1. Claude Code e bun
1. Instale o Claude Code pelo site oficial (claude.com/claude-code) e entre na
   sua conta: `claude` no Terminal, e siga o login.
2. Instale o **bun** (o canal do Telegram roda em cima dele):

       curl -fsSL https://bun.sh/install | bash

   Feche o Terminal e abra de novo. Teste: `bun --version`.

### B2. O plugin do Telegram
Dentro do Claude Code (`claude` no Terminal), rode:

    /plugin install telegram@claude-plugins-official

Depois, ainda dentro dele, configure o token do bot (A2) com
`/telegram:configure` e siga as instruções. Saia com `/exit`.

### B3. Primeira vez acordando o agente

    cd ~/agentes/aurora && claude --channels plugin:telegram@claude-plugins-official

- Ele vai perguntar se você confia na pasta: **sim** (é a sua pasta).
- No Telegram, mande `/start` para o seu bot. Vai chegar um código de
  pareamento; aprove no Claude Code com `/telegram:access` (siga o que ele
  mostrar). Pronto: só você conversa com ele.
- Mande "oi". A primeira resposta tem de chegar no Telegram.

Das próximas vezes, use `--continue` (retoma a mesma conversa):

    cd ~/agentes/aurora && claude --continue --channels plugin:telegram@claude-plugins-official

Para deixar rodando sem janela: `screen -dmS aurora ~/agentes/aurora/iniciar.sh`
(espiar: `screen -r aurora`; sair sem desligar: Ctrl+A e depois D). Nunca deixe
duas janelas do agente abertas ao mesmo tempo (erro 409, bot mudo).

### B4. A memória sem perda
Rode uma vez à mão (os hooks já estão no `.claude/settings.json`):

    python3 ~/agentes/aurora/ferramentas/memoria-sem-perda/arquivar.py --falar

Recomendado: em `~/.claude/settings.json`, `"cleanupPeriodDays": 365`. Detalhes
em `ferramentas/memoria-sem-perda/INSTALAR.md`.

Continue na **Parte D**.

---

## Parte C — com o Codex (o jeito alternativo)

Leia antes o `codex/LEIA-ME.md`: ali está o que muda (sem hooks, sem internet
nos comandos, sem arquivo sem perda na v1.0).

1. Instale o Codex e entre com a conta do ChatGPT:

       npm install -g @openai/codex
       codex login

2. Habilidades no lugar que o Codex procura:

       mkdir -p ~/agentes/aurora/.agents/skills
       cp -R ~/agentes/aurora/.claude/skills/* ~/agentes/aurora/.agents/skills/

3. A ponte, FORA da pasta do agente (a cópia sai da pasta do Escudeiro):

       cd ~/Downloads/escudeiro
       cp -R codex/ponte ~/ponte-aurora
       cd ~/ponte-aurora
       cp ponte.env.exemplo ponte.env && chmod 600 ponte.env
       open -e ponte.env

   Preencha `TELEGRAM_BOT_TOKEN=` (o token da A2), `PASTA_AGENTE=` com o caminho
   completo (o que aparecer quando você rodar `echo ~/agentes/aurora`),
   `NOME_AGENTE=Aurora`. Deixe `GROQ_API_KEY=` vazio no Mac (veja a A4).
   Salve. (Se mais adiante a ponte disser "não achei o Codex",
   preencha também `CODEX_JS=`: o `ponte.env.exemplo` explica como.)

4. Confira, pareie e ligue:

       node ponte.mjs --conferir
       node ponte.mjs --parear --primeira-vez   # agente NOVO: mande para o bot o código de 6 dígitos que aparece
                                                # (pasta que já tinha memória da mesma dona, ex. vinda do Claude Code: --mesma-pessoa)
       node ponte.mjs --testar
       node ponte.mjs                 # fica rodando; deixe esta janela aberta

   Para continuar (Parte D), abra **outra** janela do Terminal (Cmd + N): esta
   fica ocupada com a ponte, e está na pasta `~/ponte-aurora`.

5. No `~/agentes/aurora/escudeiro.conf`, aponte o Telegram para a ponte (para o
   bom-dia e os avisos):

       TELEGRAM_ENV="$HOME/ponte-aurora/ponte.env"
       TELEGRAM_ACESSO="$HOME/ponte-aurora/acesso.json"

---

## Parte D — as rotinas do Mac (bom-dia, backup e vigias)

### D1. Bom-dia e lembretes
O Telegram já está no `escudeiro.conf` (Parte C). O teste vem na D3, depois de instalar: ele roda a
CÓPIA instalada, nunca os scripts da pasta do agente (que o agente pode alterar).

Se o chat não for achado sozinho, confira primeiro o pareamento (com a ponte, o chat vem do
`acesso.json` dela e o `TELEGRAM_CHAT_ID` é ignorado). Sem a ponte, ponha o número do seu chat em
`TELEGRAM_CHAT_ID` no `escudeiro.conf`.

### D2. Backup (opcional)
1. Instale o rclone (rclone.org/install) e crie um destino com `rclone config`
   (Google Drive, Dropbox, outro disco...). Para o Google Drive, o mais seguro é
   um client_id próprio com o escopo `drive.file`.
2. No `escudeiro.conf`: `BACKUP_DESTINO="<nome do remote>:Backup-Aurora"` (e, se
   quiser, outras pastas em `BACKUP_ORIGENS`).
3. O teste vem na D3, com a cópia instalada.

O arquivo sem perda (`~/Arquivo-Aurora`) NÃO entra no backup por padrão: é
conversa privada.

### D3. Ligar as rotinas
O instalador mora na pasta do Escudeiro (a da A3), não na do agente nem na da
ponte. Use o caminho completo, que funciona de qualquer pasta:

    bash ~/Downloads/escudeiro/mac/launchd/instalar-launchd.sh ~/agentes/aurora           # mostra o que faria
    bash ~/Downloads/escudeiro/mac/launchd/instalar-launchd.sh ~/agentes/aurora --ligar   # instala e liga

Confira a configuração que ele mostra (Telegram e backup). Só quer algumas
rotinas? Diga quais no fim (`--ligar bom-dia vigia-atrasos`).

As rotinas NÃO rodam da pasta do agente: o instalador copia os scripts do
pacote e uma cópia conferida do `escudeiro.conf` para
`~/Library/Application Support/Escudeiro/`, onde o agente não escreve. Por
isso, **mudou o `escudeiro.conf` ou atualizou o Escudeiro? Rode o instalador
de novo** (com `--ligar`). Horários e detalhes em `mac/launchd/LEIA-ME.md`.

**Testar** (sempre com a CÓPIA instalada, nunca com os scripts da pasta do agente: o agente pode
mudar os de lá, e um teste rodaria o código dele fora da cerca). No mesmo Terminal:

    E="$HOME/Library/Application Support/Escudeiro/com.escudeiro.aurora"
    rotina() { ( cd "$E" && env -i HOME="$HOME" LANG=pt_BR.UTF-8 SEM_ENVIO="${SEM_ENVIO:-}" \
        PATH="$HOME/.bun/bin:$HOME/.local/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin" \
        ESCUDEIRO_PASTA="$HOME/agentes/aurora" ESCUDEIRO_CONF="$E/escudeiro.conf" \
        ESCUDEIRO_LOGS="$HOME/Library/Logs/Escudeiro/com.escudeiro.aurora" /bin/bash "$E/ferramentas/$@" ); }
    SEM_ENVIO=1 rotina bom-dia.sh                       # bom-dia, sem enviar
    rotina avisar-telegram.sh "teste do Escudeiro"      # tem de chegar no Telegram
    rotina backup.sh && rotina confere-backup.sh        # se configurou backup

(A função `rotina` roda cada script do mesmo jeito que o Mac roda as rotinas agendadas: da pasta
instalada, com o mesmo PATH e as mesmas variáveis, e nada mais do seu Terminal.)

Trocou o nome do agente? O `com.escudeiro.aurora` é `com.escudeiro.` + o nome da pasta em
minúsculas (o instalador mostra o caminho certo em "Cópia instalada").

### D4. Mac sempre acordado (recomendado)
Ajustes do Sistema → Bateria (ou Economia de Energia) → impedir que o Mac durma
sozinho com a tela desligada, se ele ficar na tomada. Mac dormindo = agente
dormindo.

---

## Parte E — a primeira conversa

Mande pelo Telegram algo como: *"oi! me conta quem você é e o que precisa saber
de mim"*. Ele vai começar a te conhecer e anotar no caderninho.

Se for guardar o seu agente num repositório git, lembre: **nada de commit sem
perguntar**, e memória, diário e registros nunca vão para repositório público
(o `.gitignore` do modelo tem as linhas prontas para descomentar).
