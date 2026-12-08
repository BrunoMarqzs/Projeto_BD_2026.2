"""
Sistema de Reserva de Salas e Laboratórios — aplicação CLI ("casca").

A aplicação NÃO valida conflito de horário, limite de reservas, capacidade,
nem mesmo formato de data: tudo é enviado ao PostgreSQL, que valida e
devolve mensagens de erro claras. A aplicação só repassa essas mensagens.

Ela se conecta como a role app_reservas, que só pode:
  * SELECT nas views (v_agenda_dia, v_reservas_usuario, v_salas, v_usuarios,
    mv_ocupacao_mensal);
  * EXECUTE nas functions (criar_reserva, cancelar_reserva, taxa_ocupacao,
    atualizar_ocupacao_mensal).

Conexão: variáveis de ambiente padrão do PostgreSQL (PGHOST, PGPORT,
PGDATABASE, PGUSER, PGPASSWORD). Padrões: localhost / reservas / app_reservas.
"""

import os
import sys

import psycopg2


def conectar() -> psycopg2.Connection:
    return psycopg2.connect(
        host=os.getenv("PGHOST", "localhost"),
        port=os.getenv("PGPORT", "5432"),
        dbname=os.getenv("PGDATABASE", "reservas"),
        user=os.getenv("PGUSER", "app_reservas"),
        # A senha vem de PGPASSWORD ou do arquivo pgpass (nunca do código).
        options="-c TimeZone=America/Sao_Paulo",
        autocommit=True,  # cada chamada de function é uma transação própria
    )


def imprimir_tabela(cur: psycopg2.Cursor) -> None:
    """Imprime o resultado da última consulta como tabela de texto."""
    linhas = cur.fetchall()
    if not linhas:
        print("(nenhum registro)")
        return
    cabecalho = [c.name for c in cur.description]
    textos = [["" if v is None else str(v) for v in linha] for linha in linhas]
    larguras = [max(len(h), *(len(l[i]) for l in textos)) for i, h in enumerate(cabecalho)]
    print(" | ".join(h.ljust(w) for h, w in zip(cabecalho, larguras)))
    print("-+-".join("-" * w for w in larguras))
    for l in textos:
        print(" | ".join(v.ljust(w) for v, w in zip(l, larguras)))
    print(f"({len(linhas)} registro(s))")


# --------------------------------------------------------------------------
# As 4 funcionalidades exigidas
# --------------------------------------------------------------------------
def agenda_do_dia(conn: psycopg2.Connection) -> None:
    sala = input("ID da sala: ")
    dia = input("Dia (AAAA-MM-DD): ")
    with conn.cursor() as cur:
        cur.execute(
            """
            SELECT reserva_id, inicio, fim, usuario, quantidade_pessoas
            FROM v_agenda_dia
            WHERE sala_id = %s::int AND dia = %s::date
            ORDER BY inicio
            """,
            (sala, dia),
        )
        imprimir_tabela(cur)


def criar_reserva(conn: psycopg2.Connection) -> None:
    usuario = input("ID do usuário: ")
    sala = input("ID da sala: ")
    dia = input("Dia (AAAA-MM-DD): ")
    inicio = input("Hora de início (HH:MM): ")
    fim = input("Hora de fim (HH:MM): ")
    pessoas = input("Quantidade de pessoas: ")
    with conn.cursor() as cur:
        cur.execute(
            """
            SELECT criar_reserva(
                %s::int, %s::int,
                (%s || ' ' || %s)::timestamptz,
                (%s || ' ' || %s)::timestamptz,
                %s::int)
            """,
            (usuario, sala, dia, inicio, dia, fim, pessoas),
        )
        print(f"Reserva criada com sucesso. Número da reserva: {cur.fetchone()[0]}")


def cancelar_reserva(conn: psycopg2.Connection) -> None:
    reserva = input("Número da reserva a cancelar: ")
    with conn.cursor() as cur:
        cur.execute("SELECT cancelar_reserva(%s::int)", (reserva,))
        print(f"Reserva {reserva} cancelada.")


def relatorio_ocupacao(conn: psycopg2.Connection) -> None:
    mes = input("Mês (AAAA-MM): ")
    with conn.cursor() as cur:
        cur.execute("SELECT atualizar_ocupacao_mensal()")  # traz dados recentes
        cur.execute(
            """
            SELECT sala, total_reservas, horas_reservadas,
                   taxa_percentual AS "ocupação (%%)"
            FROM mv_ocupacao_mensal
            WHERE mes = (%s || '-01')::date
            ORDER BY taxa_percentual DESC, sala
            """,
            (mes,),
        )
        imprimir_tabela(cur)


# --------------------------------------------------------------------------
# Consultas auxiliares (ajudam a escolher IDs durante a demonstração)
# --------------------------------------------------------------------------
def listar_salas(conn: psycopg2.Connection) -> None:
    with conn.cursor() as cur:
        cur.execute("SELECT sala_id, nome, tipo, capacidade, recursos FROM v_salas ORDER BY sala_id")
        imprimir_tabela(cur)


def reservas_do_usuario(conn: psycopg2.Connection) -> None:
    usuario = input("ID do usuário: ")
    with conn.cursor() as cur:
        cur.execute(
            """
            SELECT reserva_id, sala_nome, inicio, fim, reserva_status, futura_ativa
            FROM v_reservas_usuario
            WHERE usuario_id = %s::int
            ORDER BY inicio DESC
            LIMIT 15
            """,
            (usuario,),
        )
        imprimir_tabela(cur)


MENU = {
    "1": ("Agenda de uma sala em um dia", agenda_do_dia),
    "2": ("Criar reserva", criar_reserva),
    "3": ("Cancelar reserva", cancelar_reserva),
    "4": ("Relatório de ocupação por sala no mês", relatorio_ocupacao),
    "5": ("Listar salas e recursos", listar_salas),
    "6": ("Últimas reservas de um usuário", reservas_do_usuario),
}


def main() -> None:
    try:
        conn = conectar()
    except psycopg2.Error as e:
        print(f"Não foi possível conectar ao banco: {e}")
        sys.exit(1)

    with conn:
        while True:
            print("\n=== Reserva de Salas e Laboratórios ===")
            for chave, (titulo, _) in MENU.items():
                print(f" {chave}) {titulo}")
            print(" 0) Sair")
            opcao = input("Opção: ").strip().lstrip("﻿")
            if opcao == "0":
                break
            if opcao not in MENU:
                print("Opção inválida.")
                continue
            try:
                MENU[opcao][1](conn)
            except psycopg2.Error as e:
                # Só repassa a mensagem que o banco produziu.
                msg = e.diag.message_primary or str(e)
                print(f"\n[ERRO DO BANCO] {msg}")


if __name__ == "__main__":
    main()
