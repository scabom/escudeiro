#!/usr/bin/env python3
"""Gera os manuais do agente a partir da FONTE ÚNICA modelo/MANUAL-BASE.md.

    modelo/CLAUDE.md  → para o Claude Code (blocos "so:claude")
    modelo/AGENTS.md  → para o Codex       (blocos "so:codex")

Uso:
    python3 ferramentas/gerar-manuais.py
        Gera os dois em modelo/, com os marcadores {{...}} intactos (é o que vai
        para o repositório).

    python3 ferramentas/gerar-manuais.py --saida ~/agentes/aurora \\
        --nome Aurora --dono Ana --personalidade "Aurora é calma e direta..."
        Batiza um agente já copiado para a pasta --saida: escreve lá o CLAUDE.md e
        o AGENTS.md preenchidos e troca os marcadores também no working-memory.md,
        no memoria-sem-perda.json e no escudeiro.conf (se existirem).
        --personalidade-arquivo ARQ lê a personalidade de um arquivo de texto.
        --motor claude|codex|claude-ponte|ambos escolhe qual manual gerar (padrão: ambos =
        claude + codex; claude-ponte = Claude Code pela ponte, com a conta separada).

Só biblioteca padrão do Python 3.9+.
"""
import argparse
import datetime
import json
import os
import re
import sys

RAIZ = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
MODELO = os.path.join(RAIZ, "modelo")
FONTE = os.path.join(MODELO, "MANUAL-BASE.md")

ABRE = re.compile(r"^\s*<!--\s*so:([\w,-]+)\s*-->\s*$")
FECHA = re.compile(r"^\s*<!--\s*/so\s*-->\s*$")
MOTORES = {"claude": "CLAUDE.md", "codex": "AGENTS.md", "claude-ponte": "CLAUDE.md"}
# "ambos" = os dois do Mac sem conta separada (Claude Code com plugin + Codex).
# "claude-ponte" (v1.1) = Claude Code pela ponte, com a conta separada: gera o
# CLAUDE.md, e por isso nunca entra junto com o "claude".
AMBOS = ["claude", "codex"]

AVISO = ("<!-- Gerado por ferramentas/gerar-manuais.py a partir de MANUAL-BASE.md. "
         "Não edite à mão: edite a fonte e gere de novo. -->\n")


def tirar_cabecalho(texto):
    """Remove o primeiro comentário HTML do arquivo (as notas para quem edita)."""
    t = texto.lstrip()
    if t.startswith("<!--"):
        fim = t.find("-->")
        if fim != -1:
            return t[fim + 3:].lstrip("\n")
    return texto


def gerar(texto, motor):
    saida, dentro = [], None
    for n, linha in enumerate(texto.splitlines(), 1):
        m = ABRE.match(linha)
        if m:
            if dentro:
                raise SystemExit("linha %d: bloco so:%s aberto dentro de outro (so:%s)" % (n, m.group(1), ",".join(dentro)))
            lista = m.group(1).split(",")
            for x in lista:
                if x not in MOTORES:
                    raise SystemExit("linha %d: motor desconhecido '%s'" % (n, x))
            dentro = lista
            continue
        if FECHA.match(linha):
            if not dentro:
                raise SystemExit("linha %d: '/so' sem bloco aberto" % n)
            dentro = None
            continue
        if dentro is None or motor in dentro:
            saida.append(linha)
    if dentro:
        raise SystemExit("o arquivo terminou com o bloco so:%s aberto" % ",".join(dentro))
    # Junta linhas em branco repetidas que sobram onde um bloco saiu.
    corpo = re.sub(r"\n{3,}", "\n\n", "\n".join(saida)).strip() + "\n"
    return corpo


def preencher(texto, valores):
    """Troca os marcadores em texto comum (Markdown)."""
    for chave, valor in valores.items():
        texto = texto.replace("{{%s}}" % chave, valor)
    return texto


def preencher_json(texto, valores):
    """Troca os marcadores DENTRO dos valores do JSON e serializa de novo com json.dumps:
    aspas ou barra num nome não quebram o arquivo."""
    def troca(o):
        if isinstance(o, str):
            return preencher(o, valores)
        if isinstance(o, dict):
            return {k: troca(v) for k, v in o.items()}
        if isinstance(o, list):
            return [troca(v) for v in o]
        return o
    return json.dumps(troca(json.loads(texto)), ensure_ascii=False) + "\n"


def preencher_conf(texto, valores):
    """O escudeiro.conf é lido como DADO (CHAVE="valor"), mas mesmo assim nada que pareça
    shell entra nele: os nomes já foram validados (validar_nome) e aqui se confere de novo."""
    for chave, valor in valores.items():
        if ("{{%s}}" % chave) in texto and re.search(r'["\\$`\n\r]', valor):
            raise SystemExit("o valor de %s não pode ter aspas, $, crase, barra invertida ou quebra de linha" % chave)
    return preencher(texto, valores)


def validar_nome(rotulo, valor):
    """Nome do agente e do dono: vai para o manual, para o escudeiro.conf, para o JSON e,
    o do agente, para um CAMINHO (~/Arquivo-<agente>). Então só letras (com acento),
    números, espaço, hífen, ponto, sublinhado e apóstrofo; nada de barra ou de "..".
    """
    v = (valor or "").strip()
    if not v:
        raise SystemExit("%s vazio" % rotulo)
    if len(v) > 40:
        raise SystemExit("%s comprido demais (máximo 40 caracteres)" % rotulo)
    if v.startswith(".") or ".." in v or not all(c.isalnum() or c in " -._'" for c in v):
        raise SystemExit("%s inválido (use só letras, números, espaço, hífen, ponto e apóstrofo; sem começar com ponto)" % rotulo)
    return v


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--saida", help="pasta do agente a batizar (padrão: gerar em modelo/ sem preencher)")
    ap.add_argument("--nome", help="nome do agente")
    ap.add_argument("--dono", help="nome (ou apelido) do dono")
    ap.add_argument("--personalidade", help="um parágrafo descrevendo a personalidade")
    ap.add_argument("--personalidade-arquivo", help="arquivo de texto com a personalidade")
    ap.add_argument("--motor", choices=["claude", "codex", "claude-ponte", "ambos"], default="ambos")
    a = ap.parse_args()

    with open(FONTE, encoding="utf-8") as f:
        base = tirar_cabecalho(f.read())

    motores = list(AMBOS) if a.motor == "ambos" else [a.motor]
    destino = os.path.abspath(os.path.expanduser(a.saida)) if a.saida else MODELO

    valores = {}
    if a.saida:
        pers = a.personalidade
        if a.personalidade_arquivo:
            try:
                with open(a.personalidade_arquivo, encoding="utf-8") as f:
                    pers = f.read().strip()
            except (OSError, UnicodeDecodeError):
                raise SystemExit("não consegui ler o arquivo indicado em --personalidade-arquivo")
        faltando = [n for n, v in (("--nome", a.nome), ("--dono", a.dono), ("--personalidade", pers)) if not v]
        if faltando:
            raise SystemExit("para batizar com --saida, informe também: " + ", ".join(faltando))
        if not os.path.isdir(destino):
            raise SystemExit("a pasta indicada em --saida não existe: copie a pasta modelo/ para lá primeiro")
        valores = {"NOME_AGENTE": validar_nome("--nome", a.nome), "NOME_DONO": validar_nome("--dono", a.dono),
                   "PERSONALIDADE": pers,
                   "DATA": datetime.date.today().strftime("%d/%m/%Y")}

    for motor in motores:
        texto = gerar(base, motor)
        if valores:
            texto = preencher(texto, valores)
        caminho = os.path.join(destino, MOTORES[motor])
        with open(caminho, "w", encoding="utf-8") as f:
            f.write(AVISO + "\n" + texto)
        print("gerado: %s (%d linhas)" % (caminho, texto.count("\n")))

    if valores:
        for rel in ("working-memory.md", "escudeiro.conf",
                    os.path.join("ferramentas", "memoria-sem-perda", "memoria-sem-perda.json")):
            arq = os.path.join(destino, rel)
            if os.path.isfile(arq):
                with open(arq, encoding="utf-8") as f:
                    antes = f.read()
                if rel.endswith(".json"):
                    depois = preencher_json(antes, valores)
                elif rel == "escudeiro.conf":
                    depois = preencher_conf(antes, valores)
                else:
                    depois = preencher(antes, valores)
                if depois != antes:
                    with open(arq, "w", encoding="utf-8") as f:
                        f.write(depois)
                    print("preenchido: %s" % arq)
        sobra = []
        for motor in motores:
            with open(os.path.join(destino, MOTORES[motor]), encoding="utf-8") as f:
                sobra += re.findall(r"\{\{[A-Z_]+\}\}", f.read())
        if sobra:
            print("atenção: marcadores sem valor: %s" % ", ".join(sorted(set(sobra))))
    return 0


if __name__ == "__main__":
    sys.exit(main())
