# Instalar o Escudeiro num Mac (duas contas, Codex ou Claude)

Escudeiro 1.1.0 (ponte 0.7.6). O jeito **completo** no Mac: o agente roda numa conta escondida do
macOS, separada da ponte, e não consegue ler o token do bot nem a chave do áudio. Funciona com
**qualquer um dos dois motores**, cada um com uma assinatura só:

- **Codex** (assinatura do ChatGPT);
- **Claude** (assinatura do Claude, com o Claude Code).

Leva uns 40 minutos por agente. Testado no macOS 15 (Sequoia), Mac Intel.

## Como vai ficar

1. Para cada agente, o instalador cria **duas contas escondidas** do macOS (não aparecem na tela de
   login, ninguém entra nelas, não têm senha):
   - `ponte-<nome>`: roda a **ponte** (o programa que liga o agente ao Telegram). Só ela lê o
     `ponte.env`, onde ficam o token do bot e a chave do áudio. Funciona como o cofre.
   - `agente-<nome>`: é onde o agente mora (a pasta dele, a memória e o login do Codex ou do
     Claude). Não lê nada da ponte, nem as suas pastas.
2. A ponte liga **sozinha quando o Mac liga**, mesmo sem ninguém entrar (um serviço do sistema).
3. Você fala com o agente pelo Telegram. Ele pode **mandar arquivos** (com um botão "Enviar" seu
   antes de cada envio) e, se você quiser, **escutar áudio**.

`<nome>` é um nome curto: de 2 a 16 letras minúsculas e números, começando por letra, sem acento e
sem espaço (ex.: `ana`).

**De quem o Escudeiro protege.** Ele protege você **do agente**: o agente (e quem conseguir
enganá-lo por uma mensagem, um arquivo ou uma página) não lê os segredos da ponte, não sai da pasta
dele e não mexe nas suas pastas. Quem administra o computador (quem tem a senha de administrador) é
de confiança: o instalador confere as contas, os grupos e as permissões, mas um administrador que
mexa de propósito nas contas escondidas depois da instalação consegue desfazer a cerca. Por isso:
só administre o computador quem cuida dele.

⚠️ O instalador **fecha a sua pasta pessoal** (e as das outras contas do Mac) para as contas
escondidas: tira a leitura de "outros" em `/Users/<você>`. Para você nada muda. Só deixa de funcionar
o compartilhamento da pasta "Público" para outras contas deste Mac (raramente usado).

## Antes de começar

1. Você precisa ser **administrador** do Mac (a sua senha de entrar no Mac serve).
2. Para cada pessoa: a assinatura do **ChatGPT** (Plus ou Pro) **ou** do **Claude** (Pro ou Max)
   dela, uma conta por pessoa, sem dividir, e o **Telegram** no celular dela.
3. O Escudeiro: o zip da versão, baixado da página do projeto no GitHub.
4. Um Mac só com contas **locais** (o normal em casa). Mac de empresa, ligado a diretório de rede
   (Active Directory, LDAP), não é suportado: o instalador para e avisa.

Senhas, token do bot e chave da Groq: **quem digita é a própria pessoa**, ali no Mac. Nada disso
passa por mensagem.

## Parte 1 — Node, motor e o pacote (uma vez só)

1. **Node 22 LTS**: baixe o instalador para macOS em **nodejs.org** e instale (próximo, próximo).
   Ele fica em `/usr/local/bin/node`, onde as contas escondidas também alcançam.
2. **Ferramentas de linha de comando** (trazem o Python 3), se ainda não tiver:

       xcode-select --install

3. **Só para o motor Codex**: instale o Codex para todas as contas do Mac (o `-H` e o `--prefix`
   garantem que ele vá para `/usr/local`, onde as contas escondidas alcançam, mesmo que o seu npm
   esteja configurado para instalar em outra pasta):

       sudo -H npm install -g --prefix /usr/local @openai/codex@0.172.0

   **Só para o motor Claude**: instale o Claude Code para todas as contas, do mesmo jeito (fica do
   administrador; o agente não consegue mexer no programa que aplica a cerca dele):

       sudo -H npm install -g --prefix /Library/Escudeiro/claude @anthropic-ai/claude-code
4. Extraia o zip do Escudeiro e entre na pasta que saiu dele (a que tem o `INSTALAR.md`):

       cd ~/Downloads/escudeiro-1.1.0

## Parte 2 — Contas, pastas e batismo

Exemplo com o agente **Aurora** da **Ana** (troque pelos seus; `--motor` é `codex` ou `claude`; a
personalidade é opcional e dá para mudar depois):

    sudo bash mac/instalar-agente.sh preparar ana --motor claude --agente Aurora --dono Ana --personalidade "Aurora é calma, direta e bem-humorada."

O Mac pede a **sua senha** (ela não aparece enquanto você digita). O instalador cria as duas contas
escondidas, a regra do sudo, a ponte em `/Library/Escudeiro/ponte-<nome>`, a caixa de entrada das
fotos em `/Library/Escudeiro/entrada-<nome>`, a pasta do agente em `/Users/agente-<nome>/agente` já
batizada e o serviço (ainda desligado). Tudo tem que sair com ✅.

## Parte 3 — O bot e o token

**3.1 Criar o bot (no celular da pessoa)**

1. No Telegram, procure **@BotFather** (selo azul) e mande **/newbot**.
2. Nome de exibição: o nome do agente.
3. Nome de usuário terminando em **"bot"**.
4. Ele responde com o **token** (`1234567890:AAH...`). É a chave do bot: não mande a ninguém.
   No celular, **um toque simples em cima do token copia só ele** ("Copiado"). Evite passar por
   bloco de notas (as Notas do iPhone sincronizam com a nuvem); se precisar, apague a nota depois,
   inclusive de "Apagados Recentemente".

Dica: com o **Telegram para Mac** aberto, a pessoa copia o token direto da conversa com o BotFather.

**3.2 Guardar o token** (a própria pessoa cola, ali no Mac; o token não aparece na tela):

    sudo bash mac/instalar-agente.sh token-bot <nome>

Cole o token e aperte Enter. Tem que sair ✅. (Não edite o `ponte.env` com o nano pelo sudo: ele salva
sem acentos e sem emoji.)

## Parte 4 — O login do motor, na conta do agente

**Motor Codex:**

    sudo -u agente-<nome> -H /bin/zsh -c 'cd ~ && codex login --device-auth'

Ele mostra um **endereço** e um **código**. No navegador, a pessoa abre o endereço, entra na conta
do ChatGPT dela e digita o código. Confira:

    sudo -u agente-<nome> -H /bin/zsh -c 'cd ~ && codex login status'

Tem que aparecer **"Logged in using ChatGPT"**. (Conta nova do ChatGPT com mensagem vermelha sobre
"código de dispositivo": ChatGPT → foto → Configurações → Segurança → ligue "Ativar login com código
de dispositivo para Codex" e rode o login de novo.)

**Motor Claude:** o Claude Code já foi instalado na Parte 1 (para todas as contas). Agora, o login. A conta escondida não tem o Chaveiro do macOS aberto, então o login normal não
consegue se guardar. O caminho oficial para máquina sem tela é um **token de longa duração** (vale
1 ano):

    sudo -u agente-<nome> -H /bin/zsh -c 'cd ~ && /Library/Escudeiro/claude/bin/claude setup-token'

Ele mostra um **endereço**: no navegador, a pessoa entra na conta do Claude dela e autoriza; se a
página mostrar um **código**, cole no Terminal onde pede. No fim aparece o **token** (começa com
`sk-ant-oat`). Copie inteiro e guarde na conta do agente (ele não aparece enquanto você cola):

    sudo bash mac/instalar-agente.sh token-claude <nome>

Ele confere que o Claude Code é o do administrador (em `/Library/Escudeiro/claude`, tudo do root), guarda o token
e confere que o Claude responde (tem que sair ✅). Para atualizar o Claude depois:
`sudo -H npm install -g --prefix /Library/Escudeiro/claude @anthropic-ai/claude-code` e religue com o `ligar`. Se não
responder, gere outro token e rode de novo. Depois apague o token da tela E do histórico de rolagem:
no Terminal do Mac, menu Editar → **Limpar Buffer de Rolagem** (**⌘K**; o `clear` sozinho deixa o
token lá em cima, é só rolar).

**Prova de segurança (uma vez, depois do primeiro token):** o Claude de verdade, com a mesma cerca
da conversa, tenta ver o login no ambiente dos comandos e ler o arquivo de login. Tem que sair ✅:

    sudo -u ponte-<nome> -H node /Library/Escudeiro/ponte-<nome>/ponte.mjs --provar-claude

O token fica no `~/.claude/settings.json` da conta do agente, que só ela lê. Daqui a 1 ano (ou se
vazar), gere outro e troque assim, com a ponte desligada durante a troca:

    sudo launchctl bootout system/com.escudeiro.ponte-<nome>
    sudo bash mac/instalar-agente.sh token-claude <nome>
    sudo bash mac/instalar-agente.sh ligar <nome>

## Parte 5 — Teste de isolamento e pareamento

**5.1 Teste automático** (a ponte tenta de verdade o que o agente não pode fazer):

    sudo -u ponte-<nome> -H node /Library/Escudeiro/ponte-<nome>/ponte.mjs --testar

**Tudo ✅?** Siga. **Algum ❌?** Pare e mande para quem está ajudando só as linhas com ❌.

**5.2 Parear o celular da pessoa:**

    sudo -u ponte-<nome> -H node /Library/Escudeiro/ponte-<nome>/ponte.mjs --parear

Aparece um **código de 6 dígitos**. No celular, a pessoa abre o bot novo, toca em **Iniciar** e manda
esse código. Ela recebe "Pareado! ✅". Só esse Telegram vai conseguir falar com o agente. (O código
vale 10 minutos.) Se a ponte disser que "não achou registro de dona" (instalação que parou no meio e
foi repetida), acrescente `--primeira-vez` se o agente é novo; se é a MESMA pessoa recuperando um
agente que já usava, `--mesma-pessoa`.

## Parte 6 — Ligar sozinho e primeira conversa

    sudo bash mac/instalar-agente.sh ligar <nome>

Ele tranca o pareamento, confere tudo, liga o serviço e espera a ponte dizer `PONTE-PRONTA` (a
primeira busca no Telegram deu certo). Pelo celular:

1. **Conversa:** "oi, quem é você?" → aparece um 👀 e ele responde com o nome escolhido.
2. **Memória:** "anota que minha fruta favorita é manga". Confira:

       sudo -u agente-<nome> grep -ri manga /Users/agente-<nome>/agente/working-memory.md /Users/agente-<nome>/agente/memoria

   Tem que aparecer a LINHA com a preferência, no caderninho `working-memory.md` ou numa seção
   da pasta `memoria/` (como `preferencias.md`): o agente escolhe onde guardar.

3. **Arquivo:** "me manda um PDF com uma frase bonita". Ele pergunta com os botões **Enviar** e
   **Cancelar**; o arquivo só vai se você tocar em Enviar.
4. **Reinício:** reinicie o Mac e, sem entrar na sua conta, mande "oi" de novo uns 2 minutos depois.

## Parte 7 — Áudio (opcional)

1. Em **console.groq.com**, a pessoa cria a conta (grátis) → **API Keys** → **Create API Key** →
   copia a chave (começa com `gsk_`).
2. `sudo bash mac/instalar-agente.sh chave-groq <nome>` (de dentro da pasta do pacote) → cole a chave
   e Enter (ela não aparece na tela).
3. Rode de novo o teste da Parte 5.1. Tudo ✅? Religue (de dentro da pasta do pacote): `sudo bash mac/instalar-agente.sh ligar <nome>`.
4. O áudio vai para os servidores da Groq para virar texto; não fica gravado no Mac.

## Atualizar de uma versão anterior

1. Extraia o Escudeiro novo e rode de novo `sudo bash mac/instalar-agente.sh preparar <nome> --motor <o mesmo>`
   (sem `--agente`/`--dono`: a pasta já existe): ele troca a ponte e o serviço, sem mexer no
   `ponte.env` nem na pasta do agente (a memória).
2. Se a versão nova trouxe regra nova para o agente (veja o CHANGELOG), gere o manual novo numa
   pasta à parte, já com os nomes, e copie o trecho para o manual do agente
   (`/Users/agente-<nome>/agente/AGENTS.md` no Codex, `CLAUDE.md` no Claude):

       T="$(mktemp -d)" && cp -R modelo/. "$T/" && python3 ferramentas/gerar-manuais.py --saida "$T" --motor claude-ponte --nome Aurora --dono Ana --personalidade "a mesma de antes" && echo "$T"

   (no Codex, `--motor codex`). O manual novo fica na pasta que ele mostrou no fim. Depois de copiar
   o trecho: `rm -rf "$T"` (na mesma janela do Terminal).
   O `SOCORRO.md` que está na pasta do agente é o da instalação antiga: daqui em diante, use o
   `mac/SOCORRO.md` do pacote NOVO (ele religa pelo `ligar`, que confere as contas antes).
3. `sudo bash mac/instalar-agente.sh ligar <nome>`. Se a ponte nova falhar ao ligar, ele volta
   sozinho para a anterior (quando a anterior é a 0.7.5 ou mais nova). Se ela demorar mais de 15
   minutos mas continuar no ar, ele NÃO volta: avisa e manda acompanhar o registro.

## Tirar um agente do Mac

    sudo bash mac/instalar-agente.sh remover <nome>

Desliga o serviço e apaga a ponte e a conta da ponte. A conta do agente e a memória ficam. Para
apagar tudo, inclusive a memória e os logins do agente (não tem volta):

    sudo bash mac/instalar-agente.sh remover <nome> --apagar-memoria

⚠️ Apagar conta do macOS é mais protegido que criar: **na frente do Mac**, o Terminal precisa de
"Acesso Total ao Disco" (Ajustes do Sistema → Privacidade e Segurança → Acesso Total ao Disco →
ligue o Terminal; tire depois). Por SSH, a Sessão Remota precisa da opção "Permitir acesso total ao
disco para usuários remotos" (Compartilhamento → Sessão Remota → ⓘ), ligada só durante o remover.
Sem isso, o remover apaga tudo menos as duas contas, que ficam inertes (sem senha, sem serviço), e
avisa. Se o agente era do motor Claude, revogue também o token de login dele na conta do Claude.

## No dia a dia

1. Mac desligado ou dormindo = agente dormindo. Mensagem mandada nessa hora é respondida quando ele
   acordar, se for em **até 24 horas**. Para ficar sempre de pé: Ajustes do Sistema → Bateria (ou
   Economia de Energia) → impedir o repouso automático com a tela desligada.
2. Pode escrever em várias mensagens seguidas: ele junta e responde tudo de uma vez.
3. **/nova** começa uma conversa do zero. A memória continua.
4. A memória fica em `/Users/agente-<nome>/agente` (`working-memory.md` e a pasta `memoria`).

## Socorro (Mac)

O guia completo está no `SOCORRO.md` dentro da pasta do agente (com os comandos já com o nome).
Depois de uma ATUALIZAÇÃO, use o `mac/SOCORRO.md` do pacote novo, que é o mais recente. O
essencial:

- **Está ligada?** `sudo launchctl print system/com.escudeiro.ponte-<nome> | grep -E "state|pid"`
- **O que aconteceu por último?** `sudo tail -20 /Library/Escudeiro/ponte-<nome>/estado/ponte.log`
  (`PONTE-PAROU: ...` explica o motivo e o que fazer).
- **Religar** (de dentro da pasta do pacote; confere as contas antes): `sudo bash mac/instalar-agente.sh ligar <nome>`.
- **Token vazou:** no @BotFather, `/revoke` gera um token novo; guarde com o `token-bot` (3.2) e religue.
