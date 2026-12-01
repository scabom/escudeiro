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

Para religar: `sudo launchctl kickstart -k system/com.escudeiro.ponte-<nome>`.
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

    sudo -u agente-<nome> -H /bin/zsh -c 'cd ~ && ~/.local/bin/claude auth status'

- Não está logado (ou o token venceu, depois de 1 ano)? Gere outro com
  `sudo -u agente-<nome> -H /bin/zsh -c 'cd ~ && ~/.local/bin/claude setup-token'` e guarde com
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

    sudo -u agente-<nome> rm -rf /Users/agente-<nome>/agente/.codex && sudo launchctl kickstart -k system/com.escudeiro.ponte-<nome>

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
