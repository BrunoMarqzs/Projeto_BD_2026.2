# Sistema de Reserva de Salas e Laboratórios

Projeto da disciplina de Banco de Dados (2026.2). A aplicação é só uma "casca":
**todas as regras de negócio estão no PostgreSQL** (constraints, triggers, functions,
views e permissões). A aplicação não valida conflito de horário, limite de reservas
nem capacidade — ela chama as functions e repassa as mensagens de erro do banco.

## Estrutura

```
sql/
  00_instalar.sql             cria tudo na ordem certa (01 → 02 → 03 → 04 → 06)
  01_banco.sql                tipos, tabelas, constraints, triggers e functions
  02_views.sql                views e materialized view
  03_dados_ficticios.sql      carga: 150 usuários, 20 salas, 8 recursos, ~16 mil reservas
  04_seguranca.sql            roles app_reservas e reserva_executor
  05_consultas_analiticas.sql 5 consultas analíticas documentadas
  06_indices.sql              2 índices com EXPLAIN ANALYZE antes/depois
  07_testes.sql               demonstração de todas as regras (com ROLLBACK no final)
app/
  reservas.py                 aplicação CLI (Python + psycopg, SQL escrito à mão)
docs/
  DER.md                      DER conceitual e lógico, ON DELETE e 3FN
  concorrencia.md             roteiro das duas sessões simultâneas e resultado
  indices.md                  análise do EXPLAIN ANALYZE
```

## Como instalar

Requer PostgreSQL 14+ (testado no 16). Use um banco **novo**: os scripts não
foram feitos para rodar sobre um banco que já tenha as tabelas.

```bash
createdb -U postgres reservas
psql -U postgres -d reservas -f sql/00_instalar.sql
```

Depois, no psql, defina a senha da role da aplicação (não fica salva no repositório):

```
psql -U postgres -d reservas
reservas=# \password app_reservas
```

## Como rodar a aplicação

```bash
cd app
python -m venv .venv
.venv\Scripts\activate          # Windows  (Linux/macOS: source .venv/bin/activate)
pip install -r requirements.txt

set PGPASSWORD=<senha definida acima>      # PowerShell: $env:PGPASSWORD="..."
python reservas.py
```

Variáveis opcionais: `PGHOST` (padrão `localhost`), `PGPORT` (`5432`),
`PGDATABASE` (`reservas`), `PGUSER` (`app_reservas`).

Menu: **1** agenda da sala no dia · **2** criar reserva · **3** cancelar reserva ·
**4** relatório de ocupação do mês · 5 listar salas · 6 reservas de um usuário.

## Onde cada requisito do enunciado foi atendido

| Requisito | Onde |
|---|---|
| ≥ 5 tabelas | `usuario`, `sala`, `recurso`, `sala_recurso` (N:N), `reserva`, `log_reserva` — [01_banco.sql](sql/01_banco.sql) |
| DER conceitual e lógico + 3FN | [docs/DER.md](docs/DER.md) |
| PK, FK com ON DELETE justificado, UNIQUE, NOT NULL, CHECK | [01_banco.sql](sql/01_banco.sql) (comentários) e [docs/DER.md §3](docs/DER.md) |
| DOMAIN / ENUM | `DOMAIN email_valido`; `ENUM status_reserva` e `tipo_usuario` |
| EXCLUDE USING gist + tstzrange | constraint `sem_conflito` em `reserva` |
| Trigger de auditoria | `trg_log_reserva` → `log_reserva` (INSERCAO / ALTERACAO / CANCELAMENTO) |
| Trigger de regra de negócio | `trg_regras_reserva` (máx. 4h e máx. 3 reservas ativas futuras) e `trg_verificar_capacidade` |
| `criar_reserva(...)` e `taxa_ocupacao(sala, mes)` | [01_banco.sql](sql/01_banco.sql) (+ `cancelar_reserva`) |
| RAISE EXCEPTION com mensagens claras | todas as functions/triggers; ver [07_testes.sql](sql/07_testes.sql) |
| `v_agenda_dia`, `v_reservas_usuario` + materialized view | [02_views.sql](sql/02_views.sql) (`mv_ocupacao_mensal`) |
| 5 consultas analíticas (JOIN, GROUP BY/HAVING, subconsulta, CTE, window) | [05_consultas_analiticas.sql](sql/05_consultas_analiticas.sql) |
| ≥ 10 mil reservas com generate_series/random() | [03_dados_ficticios.sql](sql/03_dados_ficticios.sql) |
| 2 índices + EXPLAIN ANALYZE antes/depois | [06_indices.sql](sql/06_indices.sql) e [docs/indices.md](docs/indices.md) |
| Duas sessões simultâneas | [docs/concorrencia.md](docs/concorrencia.md) |
| Role `app_reservas` só com EXECUTE e SELECT nas views | [04_seguranca.sql](sql/04_seguranca.sql) |
| Aplicação com as 4 funcionalidades, sem ORM | [app/reservas.py](app/reservas.py) |

## Decisões de projeto

- **Fuso horário:** datas armazenadas como `timestamptz`; exibição e cálculo de "dia" e "mês"
  no fuso `America/Sao_Paulo`.
- **Taxa de ocupação:** percentual das horas do mês (24h/dia) em que a sala teve reserva ativa.
- **Reservas não são apagadas**, só canceladas (FKs com `RESTRICT` preservam histórico e auditoria).
- **Segurança em duas camadas:** a aplicação (`app_reservas`) não toca nas tabelas; as functions
  são `SECURITY DEFINER` com dono `reserva_executor`, que tem apenas os privilégios mínimos e
  `search_path` fixo (evita sequestro de funções/tabelas por objetos em outros esquemas).
- **Carga reprodutível:** `setseed(0.42)` faz o `random()` gerar sempre os mesmos dados.
