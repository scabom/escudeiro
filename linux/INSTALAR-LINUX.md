# Instalar o Escudeiro num computador Linux (motor Codex)

Escudeiro 1.1.0 (ponte 0.7.6). Um computador (pode ser antigo) vira servidor ligado 24 horas, com
**um ou mais agentes**, um para cada pessoa. Só com o motor Codex (assinatura do ChatGPT).
Testado no Ubuntu 26.04 (Xubuntu).
Leva umas 2 horas na primeira vez, mais uns 30 minutos por agente.

## Como vai ficar

1. O computador roda **Xubuntu** (Ubuntu com área de trabalho leve) e fica ligado o tempo todo.
2. Cada pessoa tem **duas contas** do Linux, sem poderes de administrador:
   - `ponte-<nome>`: roda a **ponte** (o programa que liga o Codex ao Telegram). Só ela lê o
     `ponte.env`, onde ficam o token do bot e a chave do áudio.
   - `agente-<nome>`: roda o **Codex**, com a cerca ligada (só escreve na pasta dele, sem
     internet nos comandos). Não lê nada da ponte nem das outras pessoas.
3. O `systemd` liga as pontes sozinho quando o computador liga, mesmo sem ninguém entrar.
4. Cada pessoa fala com o agente dela pelo Telegram, do próprio celular.

`<nome>` é um nome curto: de 2 a 16 letras minúsculas e números, começando por letra, sem acento e sem espaço.

**De quem o Escudeiro protege.** Ele protege você **do agente**: o agente (e quem conseguir
enganá-lo por uma mensagem, um arquivo ou uma página) não lê os segredos da ponte, não sai da pasta
dele e não mexe nas suas pastas. Quem administra o computador (quem tem a senha de administrador) é
de confiança: o instalador confere as contas, os grupos e as permissões, mas um administrador que
mexa de propósito nas contas escondidas depois da instalação consegue desfazer a cerca. Por isso:
só administre o computador quem cuida dele.

## Antes de começar

1. **Backup**: o Windows (e tudo o que está no disco) vai ser apagado.
2. Um **pendrive de 8 GB ou mais**, que pode ser apagado.
3. O computador na **tomada** e a **senha do Wi-Fi** (ou um cabo de rede).
4. Para cada pessoa: a conta do **ChatGPT** dela (Plus ou Pro; uma conta por pessoa, sem dividir)
   e o **Telegram** no celular dela.
5. O Escudeiro: o zip da versão, baixado da página do projeto no GitHub (Releases ou "Code → Download ZIP").
6. Contas **locais** (o normal num Xubuntu instalado em casa). Computador de empresa, ligado a
   diretório de rede (LDAP, Active Directory pelo SSSD), não é suportado: o instalador para e avisa.

Senhas, token do bot e chave da Groq: **quem digita é a própria pessoa**, ali no computador.
Nada disso passa por mensagem.

## Parte 0 — Teste antes de apagar o Windows (máquina antiga)

Em processador muito antigo, vale provar antes que o Node e o Codex rodam. Nada é instalado.

1. Grave o pendrive com o Xubuntu (próxima parte, passos 1 e 2) e ligue o computador por ele
   (Parte 1, passo 3). Escolha **"Experimentar o Xubuntu"**, não "Instalar".
2. Conecte no Wi-Fi e abra o **Terminal** (menu → Emulador de terminal). Um comando por vez:

       sudo apt update && sudo apt install -y nodejs npm bubblewrap

       node -e "console.log('node ok', process.version)"

       sudo npm install -g @openai/codex@0.172.0

       codex --version

       mkdir -p ~/t && cd ~/t && codex sandbox -c sandbox_mode=workspace-write -- sh -c "echo dentro > ok.txt && cat ok.txt"

3. Tem que aparecer `node ok`, a versão do Codex e `dentro`. Apareceu **"Instrução ilegal"** ou
   outro erro? **Pare aqui**, desligue e me mande foto: o Windows continua intacto.

## Parte 1 — Instalar o Xubuntu

1. Em outro computador, baixe o **Xubuntu 26.04 LTS** em xubuntu.org (arquivo `.iso`).
2. Grave no pendrive com o **balenaEtcher** (etcher.balena.io) ou o **Rufus** (Windows).
3. No computador antigo, ligue segurando a tecla do menu de boot (Samsung: **F10** ou **Esc**;
   HP: **F9**; Dell: **F12**) e escolha o pendrive. Se nenhuma abrir, entre na BIOS (Samsung antigo:
   **F2 segurado ANTES** de apertar o botão de ligar), aba **Boot**, e ponha o USB em 1º.
4. **Instalar o Xubuntu** → português → teclado do computador → conecte no Wi-Fi.
5. **Instalação normal**, marque "Baixar atualizações" e **"Apagar o disco e instalar"**.
6. Usuário: a conta de **administrador** de quem cuida da máquina (ex.: `suporte`), com senha forte
   e anotada em lugar seguro. Marque **"Exigir minha senha para entrar"**.
7. Reinicie, tire o pendrive, entre e rode no Terminal:

       sudo apt update && sudo apt full-upgrade -y

⚠️ **BIOS antiga (2010-2013) que diz "Reboot and Select proper Boot device" depois de instalar:**
o instalador cria o disco no formato novo (GPT) e algumas BIOS com a opção "UEFI Boot Support"
desligada pulam esse disco. O conserto mexe na tabela de partições do disco e depende do desenho
exato dele: **não tente sozinho**. Peça ajuda a quem conhece Linux, mostrando a saída de
`sudo parted -l` (dada pelo pendrive, em "Try Xubuntu"). Outra saída é reinstalar com a BIOS em modo UEFI ("UEFI Boot Support" ligada e o pendrive
escolhido como UEFI), mas reinstalar APAGA o disco: só com a cópia dos dados conferida e certeza de
qual é o disco de destino.

## Parte 2 — Deixar o computador ligado o tempo todo

1. **Wi-Fi para todos**: ícone de rede → **Editar conexões** → a sua rede → engrenagem → aba
   **Geral** → marque **"Todos os usuários podem se conectar a esta rede"**. Sem isso, depois de
   uma queda de luz, a internet só volta quando alguém entrar na tela.
2. **Não dormir**: menu → Configurações → **Gerenciador de energia** → aba **Geral**: "Ao fechar a
   tampa" → **Não fazer nada** (na tomada e na bateria). Aba **Sistema**: suspender quando inativo
   → **Nunca** (na tomada e na bateria).
3. **Tampa fechada sem dormir** (vale mesmo sem ninguém na tela). No Terminal, um por vez:

       sudo mkdir -p /etc/systemd/logind.conf.d

       printf '[Login]\nHandleLidSwitch=ignore\nHandleLidSwitchExternalPower=ignore\nHandleLidSwitchDocked=ignore\n' | sudo tee /etc/systemd/logind.conf.d/tampa.conf

       sudo systemctl restart systemd-logind

   Confira: feche a tampa por 1 minuto, abra, e veja que ele não dormiu (o Wi-Fi continua ligado).

4. **Voltar sozinho depois de queda de luz**: se a BIOS tiver "AC Power Recovery" / "Power On
   After Power Fail", ligue. (Em notebook, a bateria já segura as quedas curtas.)
5. Deixe em lugar arejado, e não em cima de cama ou almofada.

## Parte 3 — Node, Codex e o pacote (uma vez só)

No Terminal, um comando por vez:

    sudo apt install -y nodejs npm bubblewrap unzip

    sudo apt install -y --no-install-recommends pandoc weasyprint python3-docx python3-reportlab python3-openpyxl fonts-dejavu-core

(A segunda linha é opcional: são as ferramentas para o agente criar PDF, Word e planilhas e mandar
pelo Telegram.)

    sudo npm install -g @openai/codex@0.172.0

    codex --version

Copie o zip do Escudeiro para a pasta pessoal (ex.: pelo pendrive ou pelo Firefox) e extraia; entre
na pasta que saiu dele (a que tem o `INSTALAR.md` e a pasta `linux`). Exemplo:

    cd ~ && unzip escudeiro-1.1.0.zip && cd escudeiro-1.1.0

⚠️ Não atualize o Codex sozinho depois: as versões novas mudam, e a ponte foi testada nesta.

## Parte 4 — Um agente para cada pessoa

Repita as Partes 4 a 7 para cada pessoa, trocando `<nome>`.

**4.1 Contas, pastas e batismo** (dentro da pasta do Escudeiro). Exemplo com o agente **Aurora**
da **Ana** (troque pelos seus; a personalidade é opcional e dá para mudar depois):

    sudo bash linux/instalar-agente.sh preparar ana --agente Aurora --dono Ana --personalidade "Aurora é calma, direta e bem-humorada."

Ele cria as duas contas, a regra do sudo, a ponte em `/opt/ponte-<nome>`, a caixa de entrada das
fotos em `/var/lib/entrada-<nome>`, a pasta do agente em `/home/agente-<nome>/agente` já batizada
(com o `AGENTS.md` do Escudeiro, no nome e no jeito escolhidos) e o serviço (ainda desligado). Tudo
tem que sair com ✅.

**4.2 Criar o bot (no celular da pessoa)**

1. No Telegram, procure **@BotFather** (selo azul) e mande **/newbot**.
2. Nome de exibição: o nome do agente (o mesmo do `--agente` da 4.1).
3. Nome de usuário terminando em **"bot"**.
4. Ele responde com o **token** (`1234567890:AAH...`). É a chave do bot: não mande a ninguém.
   No celular, o token aparece em letra de "código": **um toque simples em cima dele copia só o
   token** ("Copiado"). Evite passar por bloco de notas (as Notas do iPhone sincronizam com a
   nuvem); se precisar, apague a nota depois, inclusive de "Apagados Recentemente".

**4.3 Colar o token** (a própria pessoa digita, ali no computador):

    sudo nano /opt/ponte-<nome>/ponte.env

Cole o token logo depois de `TELEGRAM_BOT_TOKEN=` (sem espaço) e escreva o nome do agente em
`NOME_AGENTE=`. No nano, colar é **Ctrl+Shift+V** (a tecla **End** leva ao fim da linha). Salve com
**Ctrl+O**, Enter, e só então saia com **Ctrl+X** (sair sem o Ctrl+O perde o que foi colado). As outras
linhas o instalador já preencheu: não mexa.

Dica: com o **Telegram Desktop** instalado neste computador (`sudo snap install telegram-desktop`),
a pessoa copia o token direto da conversa com o BotFather. Cada pessoa entra com a própria conta e
sai (Configurações → Sair) quando terminar.

**4.4 Login do Codex na conta do agente**

    sudo -iu agente-<nome> codex login --device-auth

Ele mostra um **endereço** e um **código**. No celular ou no computador DELA (não neste), a pessoa
abre o endereço, entra na conta do ChatGPT dela e digita o código. Confira:

    sudo -iu agente-<nome> codex login status

Tem que aparecer **"Logged in using ChatGPT"**.

⚠️ **Conta nova do ChatGPT:** se a página mostrar uma mensagem vermelha pedindo para "ativar o login
com código de dispositivo", toque no link "configurações de segurança" dela (ou: ChatGPT → foto →
Configurações → Segurança), ligue **"Ativar login com código de dispositivo para Codex"**, volte ao
terminal, **Ctrl+C**, rode o login de novo e use o código NOVO.

## Parte 5 — Primeira conversa no terminal (opcional)

O batismo já foi feito na 4.1. Se quiser conferir o agente antes do Telegram:

    sudo -iu agente-<nome>

    cd ~/agente && codex

1. Se perguntar se confia na pasta: **sim**. Converse à vontade (ex.: "quem é você?").
2. ⚠️ Se pedir permissão para mexer em algo **fora** da pasta `agente`, responda **não**.
3. Para sair: **Ctrl+C** duas vezes (**nunca Ctrl+Z**, que só pausa e deixa o Codex rodando
   escondido) e depois `exit`. Se aparecer "Parado", rode `kill %1` e depois `exit`.

## Parte 6 — Teste de isolamento e pareamento

**6.1 Teste automático** (a ponte tenta de verdade o que o agente não pode fazer):

    sudo -u ponte-<nome> node /opt/ponte-<nome>/ponte.mjs --testar

**Tudo ✅?** Siga. **Algum ❌?** Pare e mande para quem está ajudando só as linhas com ❌.

**6.2 Parear o celular da pessoa:**

    sudo -u ponte-<nome> node /opt/ponte-<nome>/ponte.mjs --parear

Aparece um **código de 6 dígitos**. No celular, a pessoa abre o bot novo, toca em **Iniciar** e
manda esse código. Ela recebe "Pareado! ✅". Só esse Telegram vai conseguir falar com o agente.
(O código vale 10 minutos; se vencer, rode de novo.) Se a ponte disser que "não achou registro de dona"
(instalação que parou no meio e foi repetida), acrescente `--primeira-vez` se o agente é novo e nunca
conversou com ninguém; se é a MESMA pessoa recuperando um agente que já usava, `--mesma-pessoa`.
Atenção: a conversa pelo terminal da Parte 5 já conta como uso. Se ela aconteceu e a ponte recusar o
`--primeira-vez`, use `--mesma-pessoa` (é a mesma pessoa que conversou no terminal).

## Parte 7 — Ligar sozinho e primeira conversa

    sudo bash linux/instalar-agente.sh ligar <nome>

Ele tranca o pareamento, confere tudo, liga o serviço `ponte-<nome>` e espera a ponte dizer
`PONTE-PRONTA` (a primeira busca no Telegram deu certo; até 15 minutos num computador antigo). O serviço volta sozinho quando o computador reinicia. Pelo celular:

1. **Conversa:** "oi, quem é você?" → aparece um 👀 e ele responde com o nome escolhido.
   A primeira resposta pode levar um ou dois minutos (computador antigo).
2. **Memória:** "anota que minha fruta favorita é manga". Confira:

       sudo -u agente-<nome> grep -ri manga /home/agente-<nome>/agente/working-memory.md /home/agente-<nome>/agente/memoria

   Tem que aparecer a LINHA com a preferência, no caderninho `working-memory.md` ou numa seção
   da pasta `memoria/` (como `preferencias.md`): o agente escolhe onde guardar.

3. **Reinício:** `sudo reboot`. Uns 2 minutos depois de ligar, mande "oi" de novo, sem entrar na tela.

## Parte 8 — Áudio (opcional)

1. Em **console.groq.com**, a pessoa cria a conta (grátis) → **API Keys** → **Create API Key** →
   copia a chave (começa com `gsk_`).
2. `sudo nano /opt/ponte-<nome>/ponte.env` → na linha `GROQ_API_KEY=` cole a chave, sem espaço.
3. Rode de novo o teste da Parte 6.1. Tudo ✅? Religue: `sudo systemctl restart ponte-<nome>`.
4. O áudio vai para os servidores da Groq para virar texto; não fica gravado no computador.

## Atualizar de uma versão anterior

1. Extraia o Escudeiro novo e rode de novo `sudo bash linux/instalar-agente.sh preparar <nome>`
   (sem `--agente`/`--dono`: a pasta já existe): ele troca a ponte e a unidade, sem mexer no
   `ponte.env` nem na pasta do agente (a memória).
2. A pasta do agente guarda o `AGENTS.md` dele e o instalador não mexe nela. Se a versão nova trouxe
   regra nova para o agente (veja o CHANGELOG), copie o trecho do `modelo/AGENTS.md` do Escudeiro
   novo para o `AGENTS.md` do agente, trocando os marcadores `{{...}}` pelos nomes:

       sudo -u agente-<nome> nano /home/agente-<nome>/agente/AGENTS.md
3. `sudo bash linux/instalar-agente.sh ligar <nome>`.

## No dia a dia

1. Computador desligado = agentes dormindo. Mensagem mandada nessa hora é respondida quando ele
   ligar, se for em **até 24 horas**.
2. Pode escrever em várias mensagens seguidas: ele junta e responde tudo de uma vez.
3. **/nova** (também no botão de menu do Telegram) começa uma conversa do zero. A memória continua.
4. A memória fica em `/home/agente-<nome>/agente` (`working-memory.md` e a pasta `memoria`).

## Socorro (Linux)

- **Está ligada?** `systemctl status ponte-<nome>` (tem que dizer "active (running)").
- **O que aconteceu por último?** `sudo -u ponte-<nome> tail -20 /opt/ponte-<nome>/estado/ponte.log`
  (`PONTE-PAROU: ...` explica o motivo e o que fazer).
- **Religar:** `sudo systemctl restart ponte-<nome>`.
- **"codex falhou":** `sudo -iu agente-<nome> codex login status`. Sem "Logged in", refaça a 4.4.
  Com "Logged in", pode ser o limite de uso do plano: espere algumas horas.
- **Erro 409 (bot mudo):** tem outra ponte lendo o mesmo bot (por exemplo, rodada à mão num
  terminal). Feche o terminal ou reinicie o computador.
- **Token vazou ou o celular foi perdido:** no @BotFather, `/revoke` gera um token novo; cole no
  `ponte.env` (4.3) e religue. Celular novo ou conta nova do Telegram: siga o item 8 do
  `SOCORRO.md` (não apague o `acesso.json` à mão; a ponte lembra de quem já foi dona e só aceita
  conta nova da MESMA pessoa, com `--mesma-pessoa`). Outra pessoa = outro agente.

## O que ainda não tem (no Linux)

1. Lembrete com hora marcada: ele só fala quando a pessoa fala.
2. E-mail, agenda e Drive.
