# Histórico de versões

## 1.1.0

O Escudeiro ganha o jeito **completo** com duas contas, no **Mac** (motor Codex ou Claude) e num
**computador com Linux** (motor Codex), e a ponte fica mais robusta.

### Novo
- **`mac/`**: instalador (`instalar-agente.sh preparar|token-bot|chave-groq|token-claude|ligar|remover <nome>`) e guia
  (`INSTALAR-MAC.md`). O mesmo desenho do Linux com contas escondidas do macOS (sem tela de login,
  sem senha): `ponte-<nome>` guarda o token e a chave da Groq, `agente-<nome>` roda o motor e não lê
  nada da ponte nem das pastas pessoais (o instalador tira o acesso de "outros" das casas cadastradas em
  `/Users`). No motor Claude, os hooks ficam desligados e os comandos não recebem o login (`CLAUDE_CODE_SUBPROCESS_ENV_SCRUB`). A ponte liga
  pelo `launchd` (LaunchDaemon), no boot, sem ninguém entrar. `remover` desliga e apaga as contas (a
  memória só com `--apagar-memoria`). Envio de arquivos por botão e áudio funcionam no Mac também.
- **Motor Claude pela ponte** (`MOTOR=claude` no `ponte.env`, só com a conta separada): quem tem só a
  assinatura do Claude ganha o mesmo isolamento de quem usa o Codex. A ponte chama o `claude -p` na
  conta do agente, com a cerca do Claude ligada em toda conversa (comandos sem internet e sem escrever
  fora da pasta, nada que peça aprovação, sem servidores MCP) e a conversa retomada pelo número dela.
  Manual próprio (`gerar-manuais.py --motor claude-ponte`). Login pelo token de 1 ano do
  `claude setup-token` (a conta escondida não tem Chaveiro), guardado com `token-claude`; a prova de
  segurança com o Claude de verdade é o `ponte.mjs --provar-claude` (com a ponte desligada).
  As conferências do Claude pegam a mesma trava da ponte (nunca rodam junto com ela), gravam a
  marca `codex-preso.txt` antes de começar e só a tiram depois de confirmar a conta do agente
  limpa (Ctrl+C no meio também limpa). O `preparar` de novo para o serviço carregado antes de
  reescrever o plist; ele volta no `ligar`.
- **`linux/`**: instalador (`instalar-agente.sh preparar|ligar <nome>`) e guia (`INSTALAR-LINUX.md`).
  Cada agente vive em duas contas: `ponte-<nome>` (só ela lê o `ponte.env` com o token e a chave da
  Groq) e `agente-<nome>` (roda o Codex, sem `sudo`, sem ler a ponte nem as outras pessoas). O
  `preparar` já batiza o agente (`--agente`, `--dono`, `--personalidade`). Um ou mais agentes por
  máquina. O serviço liga sozinho com o computador e espera a internet no boot.
- **O agente manda arquivos pelo Telegram** (com a conta separada): grava em `saida/` e escreve
  `[[ENVIAR: nome]]` na resposta. A ponte PERGUNTA à dona numa mensagem própria com os botões
  **Enviar** e **Cancelar**; cada pergunta tem um identificador e só a mais recente vale, por 10 minutos,
  e só o toque do chat autorizado conta. Só arquivo comum, da conta do agente, criado ou alterado durante
  a resposta (com 10 s de folga) e com os MESMOS bytes da pergunta, até 50 MB. Só com a conta separada (Mac ou Linux); no jeito simples do Mac fica desligado.
- **Contas dedicadas:** o instalador recusa (no `preparar` e no `ligar`) a conta do agente em qualquer
  grupo além do próprio, e a da ponte em qualquer grupo além do próprio e do grupo do agente (de que ela
  precisa para ler a memória). Ao ligar, a ponte confere de novo a conta do agente. Grupos como docker,
  lxd e adm dariam poder por outro caminho.
- **Atualização com volta:** o `preparar` guarda a ponte que estava rodando (só se ela já pede a
  confirmação por botão e as demais travas desta versão: a partir da 0.7.3 no Linux e da 0.7.5 no Mac, e sem trocar uma cópia guardada que ainda não foi usada); se a nova falhar numa etapa
  do `ligar` depois de parar a ponte antiga, ele volta para a anterior e religa (as conferências de
  contas e de pareamento, que vêm antes, só param sem mexer em nada; e se o prazo de 15 minutos vencer
  com a ponte nova no ar mas sem confirmar, ela continua rodando e o instalador manda acompanhar). A cópia só é apagada quando uma versão fica pronta.

### Ponte (0.7.6)
- Jeito completo (conta separada), motor **Claude**: a ponte só aceita o Claude Code instalado pelo
  administrador (`sudo -H npm install -g --prefix /Library/Escudeiro/claude @anthropic-ai/claude-code`), com o
  arquivo e todas as pastas acima dele do root e sem escrita para outros; nunca o da casa do agente
  (o agente não consegue mexer no programa que aplica a cerca dele). Guia, Partes 1 e 4.
- A pasta do agente é conferida antes de cada conversa (pasta de verdade, no lugar combinado, sem
  atalho), e a pasta temporária `.tmp` também (dele, 700, sem atalho); senão a conversa não começa.
- Toda partida da ponte (inclusive no boot) prova, com as permissões do agente, que ele não entra
  nas pastas das outras contas (as cadastradas: pessoas e outros agentes, onde estiverem); senão a
  ponte não liga. Antes de cada conversa, nenhum processo da conta do agente fica vivo (no Mac, a
  única exceção é o `/usr/sbin/distnoted` filho do launchd, que o próprio macOS recria para toda
  conta; a mesma regra vale na limpeza depois de um tempo esgotado e nas conferências do Claude).
  A lista das pastas vai para a prova pela entrada padrão, não pela linha de comando (se o `sudo`
  da máquina estiver configurado para gravar a entrada padrão, ela fica nesse registro).
- Jeito completo, motor **Codex**: a cerca deixa de abrir o `/tmp` e o `TMPDIR` para escrita; o
  temporário do agente passa a ser `.tmp`, dentro da pasta dele. O `--testar` confere que escrever
  no `/tmp` do sistema é bloqueado.
- Instaladores: as pastas pessoais CADASTRADAS das pessoas e dos outros agentes (Mac: contas de
  número 500 ou mais e `agente-*`; Linux: número 1000 ou mais, casas em `/home` e `agente-*`), onde
  estiverem, ficam fechadas para "outros" no `preparar` e no `ligar` (a mesma lista que a ponte prova).

### Ponte (0.7.5)
- Conta separada também no Mac: acha a conta do agente pelo `dscl`, aceita os grupos que o macOS põe
  em toda conta (everyone, localaccounts...), entrada em `/Library/Escudeiro/entrada-<nome>`.
- `MOTOR=codex|claude`; com `claude`, o teste de leitura do `ponte.env` roda como a conta do agente
  (a barreira é a conta) e o `--testar` mostra os itens do motor escolhido.

### Ponte do Codex (0.7.3)
- Linha `PONTE-PRONTA` quando a 1ª busca no Telegram dá certo; o instalador do Linux espera por ela
  (até 15 minutos, no relógio). Ao parar, a ponte escreve `PONTE-PAROU`, no mesmo formato: um "❌" de
  outro programa no registro não vira alarme falso.
- **Um agente = uma pessoa:** a ponte lembra de todas as contas do Telegram que já foram donas
  (`estado/donas.json`) e recusa parear outra. Outra pessoa = outro agente. A mesma pessoa com uma conta
  nova do Telegram: `--parear --mesma-pessoa`. Se a pasta da ponte se perder inteira, o próprio agente
  denuncia que já foi usado (conversas do Codex dele ou diário na pasta) e a ponte exige `--mesma-pessoa`. Acesso ilegível ou estragado não vale como "ninguém
  pareado", e o código de pareamento vale pela hora em que foi escrito.
- Registro com uma mensagem por linha (texto de fora não imita linhas da ponte). No registro do sistema
  (journal) não vão trechos de conversa, números de chat, identificador da conversa, tamanhos nem
  caminhos: quando roda como serviço, a ponte troca caminhos e números longos por marcadores
  (`<pasta do agente>`, `<número>`), e o detalhe fica só no `ponte.log`. No terminal aparece completo.
  Atenção: isso vale para o que a PONTE escreve. O próprio `sudo` do sistema costuma registrar as linhas
  de comando que a ponte roda como o agente (com o identificador da conversa e o caminho das imagens
  recebidas, que pode levar o nome original de um arquivo); quem quiser evitar isso ajusta o registro
  do sudo da máquina.
- O token do bot fica fora dos registros da ponte (journal, `ponte.log` e o diagnóstico
  `codex-ultimo.log`): o `TELEGRAM_API` tem de ser um endereço `https://servidor` simples, sem caminho,
  `?` ou `#` (senão a ponte não liga), as chamadas usam só essa origem, e qualquer texto com o token é
  trocado por `<token>` antes de gravar. A resposta do agente também passa por esse filtro antes de ir ao
  Telegram (no Mac, a cerca do Codex não impede ler o `ponte.env`).
- A lista de donas tem uma segunda cópia fora da pasta da ponte (`~/.config/escudeiro-ponte/` da conta
  da ponte). Agente cuja conta foi criada AGORA pelo instalador é marcado como "esperando o primeiro
  pareamento" (conta que já existia não ganha a marca). Sem
  lista, sem acesso e sem essa marca, a ponte não adivinha: pede `--primeira-vez` (agente novo, como na
  instalação manual do Mac) ou `--mesma-pessoa` (recuperação).
- As chamadas ao Telegram não seguem redirecionamento (nada sai da origem validada).
- Um instalador por agente de cada vez (trava em `/run/escudeiro/`, pasta e arquivo só do root).
- Tempo esgotado: antes do próximo turno, a ponte confere que não sobrou nenhum processo do agente.
- Trava da ponte (todos os sistemas): criada já com conteúdo (por link, sem instante vazio) e, a cada
  batimento, conferida como ainda sendo deste processo. Em disco que não aceita link (exFAT/FAT, pen
  drive) a ponte não liga e explica por quê.
- `preparar` do Mac: confere a pasta de registros antes de parar a ponte; se falhar depois de parar,
  avisa que a ponte ficou desligada e como religar.

- **Teste real no Mac**, que pegou o que a revisão não viu:
  - Uma atualização do macOS **apagou `/Library/Logs`** e o serviço não subia mais
    (a pasta do registro de erros tinha sumido). O registro de erros do serviço agora fica em
    `/Library/Escudeiro/registro-ponte-<nome>/`, e, se a pasta sumir mesmo assim, o serviço liga sem ele.
  - A mesma atualização **trocou o nome completo das contas** (a marca "Escudeiro: ..."), e o
    `preparar`/`remover` passavam a recusá-las. O `preparar` agora guarda também o identificador
    único (GeneratedUID) da conta e do grupo, num arquivo do root (`/Library/Escudeiro/.marca-<conta>`),
    e, com esse arquivo, reconhece a conta SÓ pelo identificador (e devolve a marca); sem ele
    (instalação anterior), vale a marca, e o arquivo é gravado. O `remover` confere o número da conta
    (faixa 450-499, único em todos os diretórios do Mac, igual ao do sistema) antes de agir por ele;
    `ligar`, `token-bot`, `chave-groq` e `token-claude` conferem as duas contas e os dois grupos do
    mesmo jeito, que nenhuma ganhou poder e que o grupo da ponte (que lê o `ponte.env`) só tem a
    ponte; a pasta `/Library/Escudeiro` é conferida (root, 755, sem ACL, sem atalho) antes de
    qualquer ação. Só Mac com contas locais: com diretório de rede/empresa, o instalador para.
  - Linux e Mac: o grupo da ponte (que lê o `ponte.env`) tem de ter só a ponte, e o do agente (que lê
    a memória e a entrada) só o agente e a ponte: sem outros membros nem grupos aninhados, número de
    grupo exclusivo e nenhuma outra conta com ele como grupo principal; senão, o instalador para.
  - Linux: só contas locais (`/etc/nsswitch.conf`, linhas passwd, group e initgroups, com `files` e
    `systemd`; o `sss` que o Ubuntu já traz só é aceito com o SSSD sem configuração e parado) e o número de cada conta do
    Escudeiro tem de ser só dela, conferido no `preparar` e no `ligar`.
    SOCORRO, item 11.
  - `remover`: o macOS ressuscitava o `distnoted` da conta logo depois do `pkill`, e o remover
    parava ("não consegui confirmar que a conta parou"). Agora ele desmonta antes a sessão de
    sistema da conta (`launchctl bootout user/<número>`).
  - Guia: `sudo npm install -g` respeitava o `~/.npmrc` de quem instala (o `sudo` do Mac mantém a
    pasta pessoal) e o Codex ia parar fora de `/usr/local`. Agora:
    `sudo -H npm install -g --prefix /usr/local @openai/codex@0.172.0`.
  - Guias (Mac e Linux): a conferência da memória procura no caderninho e em `memoria/` (o agente
    pode guardar a preferência numa seção, e não no caderninho).
  - `preparar` de atualização não repete mais os passos da instalação (token, login).

- **Marca do backup fora da pasta do agente:** o `backup.sh` não grava mais o canário em
  `<pasta do agente>/logs/`. A marca é gerada em `$LOGS`, só DEPOIS de todas as cópias darem certo
  (origem sumida agora é falha), enviada para `<destino>/marca/<pasta>.txt` e lida de volta pelo
  `confere-backup.sh` com tamanho limitado, comparada byte a byte com a referência. A marca só sai
  depois da contagem no destino, e nunca numa pasta de logs que fique dentro da pasta do agente
  (chamada direta sem a rotina instalada). O `backup.sh` grava também o resultado da última
  execução (`backup-ultima-execucao.txt`: "EM ANDAMENTO" no começo, OK ou FALHA no fim), e a
  conferência só dá OK se ela terminou bem e se a cópia da pasta do agente está visível no
  destino. A espera da conferência (até 45 min, quando o Mac liga atrasado) também usa só esse
  arquivo, nunca contagem de linhas do log. O backup de verdade só roda pela rotina instalada (com `ESCUDEIRO_LOGS` fora da pasta
  do agente); chamado direto, ele se recusa e explica.
- **Backup mais cuidadoso com a configuração e com o que vai ao Telegram:** recusa rodar (e o
  instalador recusa instalar) se um arquivo de segredo (token do bot, lista de acesso, token do
  Claude), a pasta de pareamento do plugin do Telegram ou a configuração do rclone estiver dentro
  de uma pasta do backup (ou uma pasta do backup estiver dentro deles),
  conferindo o caminho como o sistema o abre; as pastas do `BACKUP_ORIGENS` têm de ser caminho
  absoluto (ou `~/...`); o bom-dia lê o resultado da última execução do backup (não mistura uma
  falha com uma nova tentativa que deu certo);
  `CLAUDE_TOKEN_ARQUIVO` agora tem de ser caminho absoluto (ou `~/...`) e fora da pasta do agente, recusa nomes de destino que só
  diferem por maiúsculas, e os avisos levam só o tipo e a quantidade de falhas (nomes, caminhos e o
  erro do rclone ficam no log local). O modo de teste (`BACKUP_TESTE_DESTINO`) só simula a falha:
  não chama o rclone. Backups antigos deixam um
  `logs/backup-canario.txt` sem uso no destino; pode apagar.
- **Testes das rotinas do Mac pela cópia instalada:** o `INSTALAR.md` e o `mac/launchd/LEIA-ME.md`
  testam bom-dia, aviso e backup com os scripts de `~/Library/Application Support/Escudeiro/`,
  nunca com os da pasta do agente (o Codex roda cercado mesmo na sua conta; um script alterado por
  ele rodaria fora da cerca no teste).

### Limitação conhecida
- `conferir-antes-do-github.sh` é uma triagem, não uma garantia: a busca por conteúdo ignora
  arquivos binários e as extensões que ele exclui, e as mensagens conferidas são as dos commits
  (a mensagem e o autor de uma etiqueta anotada publicada ficam de fora). "LIMPO" quer dizer
  "nada achado nessa cobertura".
- **Motor Claude, configuração da conta:** o login do Claude fica no `~/.claude/settings.json` da
  conta do agente, e o Claude lê esse arquivo. A ponte passa as próprias configurações (cerca, sem
  ganchos, sem MCP) por cima, mas outras chaves que o Claude aceite ali não são controladas por ela.
  Isolar a configuração e entregar o login por outro canal fica para o 2.0.
- **Modelo de ameaça (decisão do projeto):** o Escudeiro protege a pessoa **do agente** (e de quem
  tentar manipulá-lo pelo Telegram, por arquivo ou página). Quem administra o computador é de
  confiança. O instalador confere contas, grupos, números e permissões (e para se algo não bate), mas
  um administrador que altere de propósito as contas ou grupos escondidos (criar outra conta ou
  grupo com o mesmo número, pôr membros a mais) consegue desfazer a cerca. Os guias dizem isso.
- A trava da ponte é um arquivo com batimento (desde a 0.5), não a trava do sistema operacional.
  A criação é segura; a retirada de uma trava velha não é atômica: se duas pontes do MESMO bot
  ligam no mesmo instante e uma delas encontra uma trava velha (de uma ponte que caiu sem soltar),
  existe uma janela muito curta em que as duas podem seguir. No Mac e
  no Linux o serviço do sistema já só roda uma ponte por agente; o caso exige abrir uma segunda à
  mão no mesmo momento. A troca pela trava do sistema fica para uma próxima versão.
- **Backup e conferência sem trava compartilhada:** os dois se coordenam só pelo arquivo de
  resultado (`backup-ultima-execucao.txt`). Ficam três casos raros, de horário ou de ação do
  administrador, que podem render um aviso a mais ou a menos num dia (nenhum dá ao agente acesso
  fora da cerca): (1) um backup que atravessa a meia-noite enquanto a conferência espera pode ser
  acusado como "não rodou", ou o inverso, a marca ficar com a data do dia anterior; (2) um backup
  novo que começa no instante entre a última leitura da conferência e o registro do OK não é visto
  por ela; (3) se o administrador travar o arquivo de resultado (por exemplo, marcá-lo como
  imutável), uma execução que não consegue substituí-lo aborta e avisa, mas a conferência ainda
  pode aceitar o OK anterior do mesmo dia. Uma trava compartilhada entre as duas rotinas fica
  para o 2.0.
- **Prévia do instalador e arquivos da pasta do agente:** a prévia lê o `escudeiro.conf` e compara os
  scripts da pasta do agente com os do pacote. Se o agente trocar esses arquivos por um FIFO ou um
  arquivo enorme, a prévia pode travar ou demorar; não há ganho de acesso (a configuração passa
  pelas mesmas checagens e só chaves conhecidas são aceitas). Leitura sem seguir atalho e com
  limite fica para o 2.0.
- **Lembretes e mudança de horário de verão:** a contagem de dias usa segundos entre meias-noites
  locais; num dia de mudança de horário um lembrete pode sair um dia antes ou depois.
- **Lembrete avulso muito longo:** um lembrete "a cada N dias" com texto maior que o limite de uma
  mensagem do Telegram não é dividido e falha na entrega (o vigia avisa a falha).
- **Duas instalações das rotinas ao mesmo tempo, para o mesmo agente:** cada execução usa arquivos
  temporários próprios, mas não há trava entre elas; rode o instalador uma vez de cada vez.
- Checagem da chave da Groq tenta 3 vezes antes de desistir (boot lento).
- `ponte.env.exemplo` sem exemplos do Windows; campos do Linux (`CONTA_AGENTE`, `PASTA_ENTRADA`).

### Manual do agente
- Item 12 da ponte: como mandar arquivo (só quando o dono pedir) e as ferramentas de PDF/Word.

## 1.0.1

Versão de consertos, depois de uma revisão de segurança e de funcionamento
feita antes da publicação. Nada muda no jeito de conversar com o agente; muda o
que acontece nos bastidores.

### Segurança
- **Rotinas do macOS fora do alcance do agente.** O `instalar-launchd.sh` agora
  copia os scripts do pacote para `~/Library/Application Support/Escudeiro/`,
  sem permissão de escrita, e as rotinas rodam de lá. Antes elas rodavam da
  pasta do agente, onde ele escreve: mudar um script ali virava código rodando
  mais tarde fora da cerca do Codex. Os logs e as marcas das rotinas foram para
  `~/Library/Logs/Escudeiro/`. **Mudou o `escudeiro.conf` ou atualizou o
  Escudeiro? Rode o instalador de novo.**
- **`escudeiro.conf` lido como dado, nunca executado.** Os scripts não fazem
  mais `source` dele: só `CHAVE="valor"` das chaves conhecidas, com `$HOME`
  expandido e nada mais. O instalador ainda recusa programa ou arquivo de token
  dentro da pasta do agente e destino de backup que não seja um remote com nome.
- **Segredo nunca na linha de comando.** Novo `ferramentas/transcrever-groq.sh`,
  que lê a chave do `audio.json` e a entrega ao `curl` pela entrada padrão. O
  manual agora manda usar ele e o `avisar-telegram.sh`, em vez de montar o
  `curl` com a chave ou o token escritos no comando.
- **`conferir-antes-do-github.sh` olha o histórico inteiro.** Procura dado
  pessoal e segredo no conteúdo de todas as versões de todos os arquivos
  (inclusive os apagados) e nas mensagens dos commits, e não diz "LIMPO" se a
  cópia de trabalho estiver diferente do último commit.
- **Memória sem perda:** antes de gravar, troca por `[SEGREDO REMOVIDO]` os
  segredos com formato conhecido (tokens, chaves de API, "senha: ..."). O texto
  agora diz com franqueza que isso não pega tudo, e há `arquivar.py --apagar
  <nº>` para tirar uma mensagem do arquivo.
- **`gerar-manuais.py`:** o JSON da memória sem perda é gravado com
  `json.dumps`, e os nomes do agente e do dono são conferidos (nada de aspas,
  `$`, barra ou `..`), porque também viram caminho e configuração.

### Consertos
- **Backup:** duas origens com o mesmo nome final (`/a/projeto` e `/b/projeto`)
  se apagavam uma à outra. Agora o backup recusa antes de copiar e aceita um
  apelido (`caminho=apelido` no `BACKUP_ORIGENS`). O histórico de versões passou
  a ser uma pasta por execução, e não por dia.
- **Falha não vira mais "ok" para o vigia:** o `bom-dia.sh` sai com erro quando
  algo não foi entregue (inclusive lembrete avulso); o `confere-backup.sh` sai
  com 3 (problema, aviso entregue) ou 4 (problema, aviso não entregue); e o
  `rotina-vigiada.sh` tenta avisar de novo quando o aviso anterior não chegou.
- **`arquivar.py --refazer`** não perde mais conversas antigas: monta o índice
  novo ao lado, a partir do índice atual mais os históricos que ainda existem,
  e só troca se não ficar menor (o antigo fica guardado).
- **`limpar-dados-pessoais.py`** recusa gravar por cima da entrada (mesmo por
  link) e não substitui uma saída que já existe sem `--substituir`.
- **`instalar-launchd.sh`** cria `~/Library/LaunchAgents` se ela não existir,
  gera os plists com o `plistlib` (caminho com `&` ou `<` não quebra mais o
  arquivo) e sai com erro se alguma rotina pedida não foi instalada. Os modelos
  `*.plist.modelo` saíram: o instalador gera tudo.
- **Lembrete mensal** atravessa a virada do mês ("MENSAL:31 | 2" aparece nos
  dias 1 e 2 do mês seguinte), e mês sem o dia pedido usa o último dia do mês.
- **Ponte do Codex:** acha o Codex instalado pelo Homebrew (Apple Silicon e
  Intel), por gerenciadores de versão do Node e pelo comando `codex` do PATH;
  `CODEX_JS` está documentado no `ponte.env.exemplo`. As mensagens de erro
  apontam para a nova seção "Socorro da ponte" do `codex/LEIA-ME.md`, em vez de
  arquivos que não vêm no pacote.
- **`INSTALAR.md`:** os passos que voltam para a pasta do Escudeiro (a ponte e
  o instalador das rotinas) agora dizem de qual pasta rodar, com caminho
  completo.

### Terceira revisão (ainda na 1.0.1)
- **Instalador das rotinas:** um link DENTRO da pasta do agente apontando para fora
  era aceito (o agente poderia trocá-lo depois). Agora o instalador segue o caminho
  pedaço por pedaço, link por link (inclusive cadeias externo → dentro → externo), e
  recusa se qualquer lugar dessa resolução cair na pasta do agente. A comparação é
  feita também pela identidade no disco, não só pela grafia (no macOS "Agente" e
  "agente" são a mesma pasta).
- **Arquivo sem perda:** o `--apagar` avisa que as cópias antigas do índice
  (`indice.db.antes-de-refazer-*`) também podem ter a mensagem.

### Segunda revisão (ainda na 1.0.1)
- **Instalador das rotinas:** `RCLONE`, `RCLONE_CACERT`, `TELEGRAM_ENV` e
  `TELEGRAM_ACESSO` só com caminho absoluto (`$HOME/...` ou `~/...` valem). Um
  caminho relativo era conferido a partir de uma pasta e usado a partir de
  outra. O caminho conferido (inclusive o do rclone achado sozinho) é o mesmo
  gravado na cópia instalada, e as rotinas recusam rodar com caminho relativo.
- **`conferir-antes-do-github.sh`:** passando uma subpasta, ele agora confere o
  repositório inteiro (a partir da raiz), e procura senha escrita também nas
  mensagens dos commits.
- **Memória sem perda:** mensagem apagada com `--apagar` entra numa lista de
  apagadas e não volta mais, nem com `--refazer`. A rodada normal, `--apagar`,
  `--refazer` (até a troca dos arquivos) e a importação do `lembrar.py` usam a
  mesma trava.
- **Rotina pausada:** "pausada" e "o aviso da pausa chegou" são marcas
  separadas. Se o aviso não chegou, cada chamada (e o vigia de atrasos) tenta
  de novo, sem rodar a rotina; as pausadas aparecem no bom-dia.
- **Áudio no Codex:** o socorro da ponte não sugere mais uma conta separada
  (o Codex roda com a mesma conta da ponte, então não adiantaria). Ficou
  documentada a limitação e o caminho seguro: no Mac, ponte sem áudio.

### Licença
- O Escudeiro passa a ser **MIT** (arquivo `LICENSE`). O aviso MIT do DG Claw
  continua em `licencas-de-terceiros/`.

## 1.0.0

Primeira versão do Escudeiro: o molde limpo, reaproveitável e sem dado pessoal
de um agente pessoal que roda no Claude Code (macOS) e conversa pelo Telegram,
com um modo para Codex.

### O que vem
- **Manual em fonte única** (`modelo/MANUAL-BASE.md`) com marcadores
  (`{{NOME_AGENTE}}`, `{{NOME_DONO}}`, `{{PERSONALIDADE}}`) e blocos por motor.
  `ferramentas/gerar-manuais.py` gera o `CLAUDE.md` (Claude Code) e o
  `AGENTS.md` (Codex), e batiza um agente novo com `--saida`.
- **Regra zero do Telegram**, foto, arquivo e áudio. Escuta pela **Groq** como
  caminho sugerido, com o passo a passo da chave grátis e o `audio.json.exemplo`.
- **Memória**: caderninho com gavetas (`working-memory.md`), livro com sumário
  (`memoria/`), diário com resumos de semana e mês, e o **arquivo sem perda**
  (`ferramentas/memoria-sem-perda/`, só no Claude Code).
- **Como anotar**, **manutenção diária**, **volta da compactação**, **corrente
  de avulsos** para tarefas recorrentes, **atalho para acordar**.
- **Hooks** (Claude Code): `fio-telegram.py`, `checar-memoria.py`,
  `arquivar.py`, todos com `$CLAUDE_PROJECT_DIR`.
- **Ferramentas**: `bom-dia.sh` + `lembretes.sh` (lembretes com data, mensal e a
  cada N dias), `vigia-atrasos.py` + `rotina-vigiada.sh`, `backup.sh` +
  `confere-backup.sh` (rclone, destino configurável, canário lido de volta),
  `conferir-antes-do-github.sh`, `limpar-dados-pessoais.py`,
  `avisar-telegram.sh`, `iniciar.sh`. Configuração num lugar só:
  `escudeiro.conf`.
- **Habilidades**: `dupla-checagem`, `lembrar`, `registrar`, `guardar-curso`,
  `lupa` (a lupa descreve o método; as ferramentas de fatiar e fundir mapas são
  dependência opcional, não incluída).
- **Segurança**: `memoria/regras-de-seguranca.md` e `.gitignore` do modelo.
- **macOS**: modelos de LaunchAgent (`mac/launchd/`) para bom-dia, backup,
  confere-backup e vigia-atrasos, com `instalar-launchd.sh`.
- **Codex**: a ponte Telegram ↔ Codex (`codex/ponte/`, versão no `VERSAO` dela)
  e o `codex/LEIA-ME.md` com o que muda.

### Ainda não (fica para depois)
- **Linux**: fica para a v1.1. Os scripts usam o `date -j` do macOS, o
  `pmset` e o launchd; no Linux é preciso trocar por `date -d`, systemd ou cron.
- **Windows** para o modo Claude: não testado no Escudeiro.
- **Memória sem perda no Codex**: o `arquivar.py` só lê o histórico do Claude
  Code.
- LaunchAgent pronto para manter a ponte do Codex ligada no Mac.
- Licença do projeto: pendente (resolvida na 1.0.1).
