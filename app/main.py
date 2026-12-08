import argparse
import getpass
from datetime import date

import psycopg


def agenda(conn):
    sala = int(input('ID da sala: '))
    dia = date.fromisoformat(input('Data (AAAA-MM-DD): ').strip())
    rows = conn.execute('''
        SELECT reserva_id, sala, usuario,
               lower(periodo) AT TIME ZONE 'America/Sao_Paulo',
               upper(periodo) AT TIME ZONE 'America/Sao_Paulo',
               quantidade_pessoas
        FROM public.v_agenda_dia
        WHERE sala_id = %s
          AND periodo && tstzrange(
              %s::date::timestamp AT TIME ZONE 'America/Sao_Paulo',
              (%s::date + 1)::timestamp AT TIME ZONE 'America/Sao_Paulo', '[)')
        ORDER BY lower(periodo), reserva_id
    ''', (sala, dia, dia)).fetchall()
    if not rows:
        print('Nenhuma reserva ativa encontrada para essa sala e data.')
    for codigo, nome, usuario, inicio, fim, pessoas in rows:
        print(f'Reserva {codigo} | {nome} | {usuario} | {inicio} até {fim} | {pessoas} pessoas')


def criar(conn):
    usuario = int(input('ID do usuário: '))
    pessoa = conn.execute(
        'SELECT nome FROM public.v_usuarios WHERE id = %s', (usuario,)
    ).fetchone()
    if pessoa is None:
        print('Usuário não encontrado. Confira o ID e tente novamente.')
        return
    print(f'Usuário selecionado: {pessoa[0]}')
    if input('É a pessoa certa? (s/n): ').strip().lower() != 's':
        print('Operação cancelada. Nenhuma reserva foi criada.')
        return
    sala = int(input('ID da sala: '))
    inicio = input('Início (AAAA-MM-DD HH:MM): ').strip()
    fim = input('Fim (AAAA-MM-DD HH:MM): ').strip()
    pessoas = int(input('Quantidade de pessoas: '))
    resultado = conn.execute('''
        SELECT public.criar_reserva(
            %s, %s, %s::timestamp AT TIME ZONE 'America/Sao_Paulo',
            %s::timestamp AT TIME ZONE 'America/Sao_Paulo', %s)
    ''', (usuario, sala, inicio, fim, pessoas)).fetchone()
    print(f'Reserva criada com ID {resultado[0]}.')


def cancelar(conn):
    reserva = int(input('ID da reserva: '))
    conn.execute('SELECT public.cancelar_reserva(%s)', (reserva,))
    print('Solicitação de cancelamento executada.')


def ocupacao(conn):
    sala = int(input('ID da sala: '))
    mes = date.fromisoformat(input('Mês (AAAA-MM): ').strip() + '-01')
    row = conn.execute('''
        SELECT sala, mes, taxa_percentual
        FROM public.mv_ocupacao_mensal
        WHERE sala_id = %s AND mes = %s
    ''', (sala, mes)).fetchone()
    print('Os dados refletem a última atualização da view materializada.')
    if row:
        print(f'{row[0]} | {row[1]:%m/%Y} | ocupação: {row[2]}%')
    else:
        print('Nenhum resultado para essa sala e mês. Confira os dados e se a view precisa ser atualizada.')


def menu(conn):
    opcoes = {'1': agenda, '2': criar, '3': cancelar, '4': ocupacao}
    while True:
        print('\n1 - Consultar agenda\n2 - Criar reserva\n3 - Cancelar reserva\n4 - Consultar ocupação mensal\n0 - Sair')
        try:
            opcao = input('Escolha: ').strip()
            if opcao == '0':
                return
            if opcao not in opcoes:
                print('Opção inválida.')
                continue
            opcoes[opcao](conn)
        except ValueError:
            print('Confira os números e os formatos de data informados.')
        except psycopg.Error as erro:
            print(f'Erro do banco: {erro.diag.message_primary or str(erro)}')


def main():
    parser = argparse.ArgumentParser(description='Sistema de reservas de salas')
    parser.add_argument('--host', default='localhost')
    parser.add_argument('--porta', type=int, default=5432)
    parser.add_argument('--banco', default='reserva_salas')
    args = parser.parse_args()
    try:
        usuario = input('Usuário de conexão do PostgreSQL: ').strip()
        senha = getpass.getpass('Senha: ')
        with psycopg.connect(host=args.host, port=args.porta, dbname=args.banco,
                             user=usuario, password=senha, autocommit=True) as conn:
            conn.execute('SET ROLE app_reservas')
            print('Conectado com as permissões de app_reservas.')
            menu(conn)
    except psycopg.Error as erro:
        print(f'Não foi possível conectar ou ativar a role: {erro.diag.message_primary or str(erro)}')
        print('Confira a conexão e se o usuário pode assumir a role app_reservas.')
    except (EOFError, KeyboardInterrupt):
        print('\nPrograma encerrado.')


if __name__ == '__main__':
    main()
