# Scripts SQL

Execute em um banco **novo**, como `postgres` (ou dono do banco):

```bash
psql -U postgres -d reservas -f sql/00_instalar.sql   # 01 → 02 → 03 → 04 → 06
```

| Arquivo | Conteúdo |
|---|---|
| `00_instalar.sql` | Executa os demais na ordem correta |
| `01_banco.sql` | Tipos (ENUM/DOMAIN), tabelas, constraints, triggers, functions |
| `02_views.sql` | `v_agenda_dia`, `v_reservas_usuario`, `v_salas`, `v_usuarios`, `mv_ocupacao_mensal` |
| `03_dados_ficticios.sql` | Carga de demonstração (≥ 10 mil reservas, `generate_series` + `random()`) |
| `04_seguranca.sql` | Roles `app_reservas` e `reserva_executor` e permissões |
| `05_consultas_analiticas.sql` | 5 consultas analíticas documentadas: JOIN, GROUP BY/HAVING, subconsulta, CTE e window functions (rodar à parte) |
| `06_indices.sql` | Índices com `EXPLAIN ANALYZE` antes/depois |
| `07_testes.sql` | Testes das regras e permissões (rodar à parte; desfaz tudo no final) |

Mais detalhes no [README principal](../README.md).
