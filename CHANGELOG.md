# Histórico de versões

## 1.1.0

O Escudeiro ganha um jeito de rodar num **computador com Linux** (motor Codex), mais trancado que o
do Mac, e a ponte do Codex fica mais robusta.

### Novo
- **`linux/`**: instalador (`instalar-agente.sh preparar|ligar <nome>`) e guia (`INSTALAR-LINUX.md`).
  Cada agente vive em duas contas: `ponte-<nome>` (só ela lê o `ponte.env` com o token e a chave da
  Groq) e `agente-<nome>` (roda o Codex, sem `sudo`, sem ler a ponte nem as outras pessoas). O
  `preparar` já batiza o agente (`--agente`, `--dono`, `--personalidade`). Um ou mais agentes por
  máquina. O serviço liga sozinho com o computador e espera a internet no boot.
- **O agente manda arquivos pelo Telegram** (só no Linux): grava em `saida/` e escreve
  `[[ENVIAR: nome]]` na resposta. A ponte PERGUNTA à dona numa mensagem própria com os botões
  **Enviar** e **Cancelar**; cada pergunta tem um identificador e só a mais recente vale, por 10 minutos,
  e só o toque do chat autorizado conta. Só arquivo comum, da conta do agente, criado ou alterado durante
  a resposta (com 10 s de folga) e com os MESMOS bytes da pergunta, até 50 MB. No Mac fica desligado (ponte e agente na mesma conta).
- **Contas dedicadas:** o instalador recusa (no `preparar` e no `ligar`) a conta do agente em qualquer
  grupo além do próprio, e a da ponte em qualquer grupo além do próprio e do grupo do agente (de que ela
  precisa para ler a memória). Ao ligar, a ponte confere de novo a conta do agente. Grupos como docker,
  lxd e adm dariam poder por outro caminho.
- **Atualização com volta:** o `preparar` guarda a ponte que estava rodando (só se ela já pede a
  confirmação por botão e as demais travas desta versão, a partir da 0.7.3, e sem trocar uma cópia guardada que ainda não foi usada); se a nova falhar numa etapa
  do `ligar` depois de parar a ponte antiga, ele volta para a anterior e religa (as conferências de
  contas e de pareamento, que vêm antes, só param sem mexer em nada; e se o prazo de 15 minutos vencer
  com a ponte nova no ar mas sem confirmar, ela continua rodando e o instalador manda acompanhar). A cópia só é apagada quando uma versão fica pronta.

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
