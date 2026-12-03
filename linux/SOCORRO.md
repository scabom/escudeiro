# Socorro — quando {{NOME}} não responde (computador com Linux)

Guia de {{DONO}}. Comece pelo item 1 e vá descendo. Os comandos são digitados
no Terminal da conta de administrador do computador; `<nome>` é o nome curto
usado na instalação (o mesmo de `/opt/ponte-<nome>`).

## 1. O computador está ligado?

{{NOME}} só funciona com o computador ligado e com internet. Faltou luz ou
caiu o Wi-Fi? A mensagem fica esperando e é respondida quando ele voltar (se
for em até 24 horas; depois disso o Telegram descarta: mande de novo).

## 2. A ponte está rodando?

    systemctl status ponte-<nome>

Tem que dizer "active (running)". O que aconteceu por último:

    sudo -u ponte-<nome> tail -20 /opt/ponte-<nome>/estado/ponte.log

- `ponte v... de pé` → ligou; `PONTE-PRONTA` logo depois → está escutando o Telegram.
- `PONTE-PAROU: ...` → ela mesma explica o motivo e o que fazer.
- `codex falhou` → o problema é no Codex: veja o item 4.

Para religar: `sudo systemctl restart ponte-<nome>`.

## 3. "outro programa está lendo este bot (erro 409)"

Tem duas pontes lendo o mesmo bot (por exemplo, uma rodada à mão num
Terminal). Feche os Terminais abertos ou reinicie o computador (`sudo reboot`).

## 4. "codex falhou"

    sudo -iu agente-<nome> codex login status

- Não aparece "Logged in"? Rode `sudo -iu agente-<nome> codex login --device-auth`
  e entre de novo com a conta do ChatGPT (pelo celular ou outro computador).
- Aparece "Logged in"? Pode ser o limite de uso do plano. Espere algumas horas.

## 5. Ele esqueceu quem é ou ficou estranho

Mande `/nova` no Telegram. Ele começa uma conversa nova, relê a memória e volta
ao normal. A memória em arquivos (`working-memory.md` e `memoria/`) continua lá.

## 6. Apareceu o aviso da pasta ".codex"

Alguém (talvez o próprio agente, enganado por um documento) criou uma pasta
`.codex` dentro da pasta do agente. Ela poderia afrouxar as travas:

    sudo -u agente-<nome> rm -rf /home/agente-<nome>/agente/.codex && sudo systemctl restart ponte-<nome>

## 6b. A ponte diz "outra ponte acabou de abrir junto"

Espere 2 minutos e religue (item 2). Se continuar:
`sudo -u ponte-<nome> rm /opt/ponte-<nome>/estado/ponte.lock` e religue.

## 6c. A ponte diz "da última vez o Codex não fechou"

Raro: um trabalho do Codex travou e nem à força fechou. Reinicie o computador
e rode `sudo -u ponte-<nome> rm /opt/ponte-<nome>/estado/codex-preso.txt`. A ponte volta
sozinha em até 1 minuto.

## 7. Token do bot vazou

1. No Telegram, **@BotFather** → `/mybots` → o bot → "API Token" → "Revoke".
2. `sudo nano /opt/ponte-<nome>/ponte.env` → cole o token novo depois de
   `TELEGRAM_BOT_TOKEN=` → Ctrl+O, Enter, Ctrl+X.
3. Religue a ponte (item 2).

## 8. Celular perdido ou roubado

Trocar o token NÃO basta: quem está com o celular continua sendo "{{DONO}}"
para o bot.
1. Pare a ponte: `sudo systemctl stop ponte-<nome>`.
2. Em outro aparelho, encerre as sessões do Telegram: Configurações →
   Dispositivos → "Encerrar todas as outras sessões". Bloqueie o chip.
3. Com o Telegram recuperado, pareie de novo:
   `sudo chown ponte-<nome> /opt/ponte-<nome>/acesso.json`, depois
   `sudo -u ponte-<nome> node /opt/ponte-<nome>/ponte.mjs --parear`. Com a
   MESMA conta do Telegram, o pareamento novo substitui o antigo. Se {{DONO}}
   criou uma conta NOVA do Telegram, a ponte recusa até você confirmar que é a
   mesma pessoa: acrescente `--mesma-pessoa` no fim do comando. Se o agente for
   passar para OUTRA pessoa, não pareie: crie outro agente para ela (a memória,
   o login e o histórico deste são de {{DONO}}).
4. Religue com `sudo bash linux/instalar-agente.sh ligar <nome>` (de dentro da
   pasta do pacote).

## 9. A ponte não liga por causa da chave da Groq

A ponte só liga com a chave do áudio se confirmar que o agente NÃO consegue ler
o `ponte.env`. Rode o teste e mande para quem ajudou na instalação só as linhas com ❌:

    sudo -u ponte-<nome> node /opt/ponte-<nome>/ponte.mjs --testar

Pra voltar a funcionar já, sem áudio: apague a chave da linha `GROQ_API_KEY=`
(`sudo nano /opt/ponte-<nome>/ponte.env`) e religue a ponte.

## 10. O registro diz "RECUSADO colar o working-memory.md"

O caderninho do agente virou um atalho ou algo que não é um arquivo comum. A
ponte não lê, para não colar na conversa um arquivo de fora da pasta. O agente
continua funcionando; peça para quem ajudou na instalação conferir a pasta
`/home/agente-<nome>/agente`.

## 11. "O acesso.json da ponte não é um arquivo comum, está ilegível ou fora do formato"

O arquivo que guarda quem pode falar com o agente estragou (ou virou atalho/pasta). A ponte não
liga com ele assim (seria arriscado adivinhar quem pode entrar). O conserto é feito por quem
administra o computador, com a ponte PARADA:

1. Desligue a ponte e confira que parou (repita a conferência até dizer que parou):

       sudo systemctl stop ponte-<nome>
       systemctl is-active ponte-<nome>

   Tem que responder `inactive` ou `failed`. `active` ou `deactivating`: espere e confira de novo.

2. Veja o que está no lugar do arquivo (uma linha começando com `-`, `l` ou `d`; se disser
   "No such file", o arquivo já não existe: pule direto para o passo 3):

       sudo ls -ld /opt/ponte-<nome>/acesso.json

   Arquivo comum (`-`) ou atalho (`l`): apague só essa entrada (num atalho, o `rm` apaga o
   atalho, não o que ele aponta):

       sudo rm /opt/ponte-<nome>/acesso.json

   Pasta (`d`) ou outra coisa: não apague, peça ajuda.
3. Rode o `preparar` de novo (ele cria o arquivo vazio, com o dono e a permissão certos), pareie
   de novo (a MESMA pessoa: `--mesma-pessoa`; a lista de quem já foi dona fica na pasta estado) e,
   por fim, o `ligar` (que tranca o arquivo de novo):

       sudo bash linux/instalar-agente.sh preparar <nome>

   Pareie de novo. Este conserto é só para a MESMA pessoa de antes (por isso o `--mesma-pessoa`).
   Se quem vai usar o agente agora é OUTRA pessoa, não siga daqui: o caminho é um agente novo para
   ela (veja o item 8, "Celular perdido ou roubado").

       sudo -u ponte-<nome> node /opt/ponte-<nome>/ponte.mjs --parear --mesma-pessoa

   E religue (ele confere tudo e tranca o arquivo de novo):

       sudo bash linux/instalar-agente.sh ligar <nome>
