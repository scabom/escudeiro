# Socorro — quando {{NOME}} não responde (Mac)

Guia de {{DONO}}. Comece pelo item 1 e vá descendo. Os comandos são digitados
no Terminal da sua conta de administrador do Mac (ele pede a sua senha); `<nome>`
é o nome curto usado na instalação (o mesmo de `/Library/Escudeiro/ponte-<nome>`).

## 1. O Mac está ligado e acordado?

{{NOME}} só funciona com o Mac ligado, acordado e com internet. Mac dormindo,
sem luz ou sem Wi-Fi? A mensagem fica esperando e é respondida quando ele
voltar (se for em até 24 horas; depois disso o Telegram descarta: mande de novo).

## 2. A ponte está rodando?

    sudo launchctl print system/com.escudeiro.ponte-<nome> | grep -E "state|pid"

Tem que dizer "state = running" e mostrar um "pid". O que aconteceu por último:

    sudo tail -20 /Library/Escudeiro/ponte-<nome>/estado/ponte.log

- `ponte v... de pé` → ligou; `PONTE-PRONTA` logo depois → está escutando o Telegram.
- `PONTE-PAROU: ...` → ela mesma explica o motivo e o que fazer.
- `codex falhou` (ou o Claude devolveu erro) → o problema é no motor: veja o item 4.

Para religar (de dentro da pasta do pacote; ele confere as contas antes): `sudo bash mac/instalar-agente.sh ligar <nome>`.
O serviço não aparece? Ligue de novo com o instalador (de dentro da pasta do
pacote): `sudo bash mac/instalar-agente.sh ligar <nome>`.

## 3. "outro programa está lendo este bot (erro 409)"

Tem duas pontes lendo o mesmo bot (por exemplo, uma rodada à mão num
Terminal). Feche os Terminais abertos ou reinicie o Mac.

## 4. O motor falhou

Motor Codex:

    sudo -u agente-<nome> -H /bin/zsh -c 'cd ~ && codex login status'

- Não aparece "Logged in"? Rode `sudo -u agente-<nome> -H /bin/zsh -c 'cd ~ && codex login --device-auth'`
  e entre de novo com a conta do ChatGPT.

Motor Claude:

    sudo -u agente-<nome> -H /bin/zsh -c 'cd ~ && /Library/Escudeiro/claude/bin/claude auth status'

- Não está logado (ou o token venceu, depois de 1 ano)? Gere outro com
  `sudo -u agente-<nome> -H /bin/zsh -c 'cd ~ && /Library/Escudeiro/claude/bin/claude setup-token'` e guarde com
  `sudo bash mac/instalar-agente.sh token-claude <nome>` (de dentro da pasta do pacote), com a ponte
  desligada antes (`sudo launchctl bootout system/com.escudeiro.ponte-<nome>`) e religada depois
  (`sudo bash mac/instalar-agente.sh ligar <nome>`).

Está logado? Pode ser o limite de uso do plano. Espere algumas horas.

## 5. Ele esqueceu quem é ou ficou estranho

Mande `/nova` no Telegram. Ele começa uma conversa nova, relê a memória e volta
ao normal. A memória em arquivos (`working-memory.md` e `memoria/`) continua lá.

## 6. Apareceu o aviso da pasta ".codex"

Alguém (talvez o próprio agente, enganado por um documento) criou uma pasta
`.codex` dentro da pasta do agente. Ela poderia afrouxar as travas:

    sudo -u agente-<nome> rm -rf /Users/agente-<nome>/agente/.codex && sudo bash mac/instalar-agente.sh ligar <nome>

## 6b. A ponte diz "outra ponte acabou de abrir junto"

Espere 2 minutos e religue (item 2). Se continuar:
`sudo -u ponte-<nome> rm /Library/Escudeiro/ponte-<nome>/estado/ponte.lock` e religue.

## 6c. A ponte diz "da última vez o Codex não fechou"

Raro: um trabalho do agente travou e nem à força fechou, ou uma conferência do Claude
(`token-claude`, `--checar-login`, `--provar-claude`) foi interrompida antes de confirmar que
a conta do agente ficou limpa. Reinicie o Mac e rode
`sudo -u ponte-<nome> rm /Library/Escudeiro/ponte-<nome>/estado/codex-preso.txt`.
Se o serviço estava ligado, a ponte volta sozinha em até 1 minuto. Se estava desligado
(o caso da conferência do Claude, que roda com a ponte parada), religue com
`sudo bash mac/instalar-agente.sh ligar <nome>` e confira pelo item 2.

## 7. Token do bot vazou

1. No Telegram, **@BotFather** → `/mybots` → o bot → "API Token" → "Revoke".
2. De dentro da pasta do pacote: `sudo bash mac/instalar-agente.sh token-bot <nome>`
   → cole o token novo e Enter (ele não aparece na tela).
3. Religue a ponte (item 2).

## 8. Celular perdido ou roubado

Trocar o token NÃO basta: quem está com o celular continua sendo "{{DONO}}"
para o bot.
1. Pare a ponte: `sudo launchctl bootout system/com.escudeiro.ponte-<nome>`.
2. Em outro aparelho, encerre as sessões do Telegram: Configurações →
   Dispositivos → "Encerrar todas as outras sessões". Bloqueie o chip.
3. Com o Telegram recuperado, pareie de novo:
   `sudo chown ponte-<nome> /Library/Escudeiro/ponte-<nome>/acesso.json`, depois
   `sudo -u ponte-<nome> -H node /Library/Escudeiro/ponte-<nome>/ponte.mjs --parear`.
   Com a MESMA conta do Telegram, o pareamento novo substitui o antigo. Se
   {{DONO}} criou uma conta NOVA do Telegram, a ponte recusa até você confirmar
   que é a mesma pessoa: acrescente `--mesma-pessoa` no fim do comando. Se o
   agente for passar para OUTRA pessoa, não pareie: crie outro agente para ela
   (a memória, o login e o histórico deste são de {{DONO}}).
4. Religue com `sudo bash mac/instalar-agente.sh ligar <nome>` (de dentro da
   pasta do pacote).

## 9. A ponte não liga por causa da chave da Groq

A ponte só liga com a chave do áudio se confirmar que o agente NÃO consegue ler
o `ponte.env`. Rode o teste e mande para quem ajudou na instalação só as linhas com ❌:

    sudo -u ponte-<nome> -H node /Library/Escudeiro/ponte-<nome>/ponte.mjs --testar

Pra voltar a funcionar já, sem áudio, apague a chave do `ponte.env` e religue a ponte:

    sudo sed -i '' 's/^GROQ_API_KEY=.*/GROQ_API_KEY=/' /Library/Escudeiro/ponte-<nome>/ponte.env

## 10. O registro diz "RECUSADO colar o working-memory.md"

O caderninho do agente virou um atalho ou algo que não é um arquivo comum. A
ponte não lê, para não colar na conversa um arquivo de fora da pasta. O agente
continua funcionando; peça para quem ajudou na instalação conferir a pasta
`/Users/agente-<nome>/agente`.

## 11. Depois de atualizar o macOS, o agente não volta

A atualização do macOS pode mexer nas contas escondidas (troca o nome completo delas)
e apagar pastas de registro. Da pasta do pacote do Escudeiro, rode de novo, com o mesmo
motor de antes:

    sudo bash mac/instalar-agente.sh preparar <nome> --motor <o mesmo>
    sudo bash mac/instalar-agente.sh ligar <nome>

O `preparar` reconhece as contas pelo identificador que guardou na instalação (no arquivo
`/Library/Escudeiro/.marca-<conta>`), devolve a marca no nome completo delas e recria as
pastas e o serviço, sem mexer no `ponte.env` nem na memória do agente. Token do bot, login
e pareamento continuam valendo.

**Ele diz que a CONTA "não é do Escudeiro"?** Pare e peça ajuda a quem fez a instalação. Só
há um caso em que dá para resolver à mão: uma instalação feita ANTES de o Escudeiro guardar o
identificador (versões de teste), em que as CONTAS perderam a marca. (Se quem recusa é o GRUPO,
não mexa: peça ajuda.) Confira as três coisas:

1. O arquivo do identificador NÃO existe (tem que responder "No such file"):

       sudo ls -l /Library/Escudeiro/.marca-ponte-<nome> /Library/Escudeiro/.marca-agente-<nome>

   Se ele existe e o `preparar` recusa, a conta foi recriada por alguém depois da instalação:
   **não mexa**.
2. Quem instalou confirma que as duas contas são as da instalação original (ninguém apagou nem
   criou contas com esses nomes depois) e os dados batem:

       dscl . -read /Users/ponte-<nome> NFSHomeDirectory UserShell UniqueID
       dscl . -read /Users/agente-<nome> NFSHomeDirectory UserShell UniqueID

   `/Library/Escudeiro/casa-ponte-<nome>` com `/usr/bin/false`, `/Users/agente-<nome>` com
   `/bin/zsh`, números entre 450 e 499.
3. Só então devolva a marca e rode o `preparar` (ele grava o arquivo do identificador):

       sudo dscl . -create /Users/ponte-<nome> RealName "Escudeiro: ponte de <nome>"
       sudo dscl . -create /Users/agente-<nome> RealName "Escudeiro: agente <nome>"

**Sobrou só o grupo, sem a conta** (o `preparar` diz "já existe um grupo ... sem a conta")?
O `preparar` não recria a conta por cima de um grupo que sobrou. Se o grupo tem a marca do
Escudeiro (`dscl . -read /Groups/ponte-<nome> RealName`) e quem instalou confirma, apague o
grupo (`sudo dscl . -delete /Groups/ponte-<nome>`) e rode o `preparar`: ele cria conta e grupo
novos. Sobrou só a conta, sem o grupo? Não mexa: peça ajuda.

## 12. "O acesso.json da ponte não é um arquivo comum, está ilegível ou fora do formato"

O arquivo que guarda quem pode falar com o agente estragou (ou virou atalho/pasta). A ponte não
liga com ele assim (seria arriscado adivinhar quem pode entrar). O conserto é feito por quem
administra o computador, com a ponte PARADA:

1. Desligue a ponte e confira que parou (repita a conferência até dizer que parou):

       sudo launchctl bootout system/com.escudeiro.ponte-<nome>
       sudo launchctl print system/com.escudeiro.ponte-<nome> >/dev/null 2>&1; echo $?

   `113` = parada (o serviço nem está carregado). `0` = AINDA carregado: espere uns segundos e
   confira de novo. Qualquer outro número = não deu para conferir: não siga, peça ajuda.

2. Veja o que está no lugar do arquivo (uma linha começando com `-`, `l` ou `d`; se disser
   "No such file", o arquivo já não existe: pule direto para o passo 3):

       sudo ls -ld /Library/Escudeiro/ponte-<nome>/acesso.json

   Arquivo comum (`-`) ou atalho (`l`): apague só essa entrada (num atalho, o `rm` apaga o
   atalho, não o que ele aponta):

       sudo rm /Library/Escudeiro/ponte-<nome>/acesso.json

   Pasta (`d`) ou outra coisa: não apague, peça ajuda.
3. Rode o `preparar` de novo (ele cria o arquivo vazio, com o dono e a permissão certos), pareie
   de novo (a MESMA pessoa: `--mesma-pessoa`; a lista de quem já foi dona fica na pasta estado) e,
   por fim, o `ligar` (que tranca o arquivo de novo):

       sudo bash mac/instalar-agente.sh preparar <nome> --motor <o mesmo>

   Pareie de novo. Este conserto é só para a MESMA pessoa de antes (por isso o `--mesma-pessoa`).
   Se quem vai usar o agente agora é OUTRA pessoa, não siga daqui: o caminho é um agente novo para
   ela (veja o item 8, "Celular perdido ou roubado").

       sudo -u ponte-<nome> -H node /Library/Escudeiro/ponte-<nome>/ponte.mjs --parear --mesma-pessoa

   E religue (ele confere tudo e tranca o arquivo de novo):

       sudo bash mac/instalar-agente.sh ligar <nome>
