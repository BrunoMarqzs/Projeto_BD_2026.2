# Índices — EXPLAIN ANALYZE antes e depois

Script: [`sql/06_indices.sql`](../sql/06_indices.sql). Para gerar as evidências:

```
psql -U postgres -d reservas -f sql/06_indices.sql
```

Tire um print de cada bloco (ANTES/DEPOIS) ou salve a saída em arquivo
(`... -f sql/06_indices.sql > docs/explain_saida.txt`).

## Por que esses dois índices

O PostgreSQL cria índice automaticamente para `PRIMARY KEY`, `UNIQUE` e `EXCLUDE`,
mas **não para chaves estrangeiras**. Os dois índices cobrem FKs muito consultadas:

| Índice | Coluna | Quem usa |
|---|---|---|
| `idx_reserva_usuario` | `reserva(usuario_id)` | view `v_reservas_usuario`; trigger que conta as reservas futuras do usuário (roda a cada nova reserva) |
| `idx_log_reserva_reserva` | `log_reserva(reserva_id)` | consulta do histórico de auditoria de uma reserva |

Não foi criado índice para "reservas de uma sala num período": essa busca já usa o
índice GiST criado pela constraint `sem_conflito` (`sala_id`, `periodo`).

## Resultados obtidos (≈16,7 mil reservas, ≈17,5 mil logs)

### Consulta 1 — reservas do usuário 42 (`v_reservas_usuario`)

| | Plano no acesso a `reserva` | Linhas descartadas | Páginas lidas | Tempo |
|---|---|---|---|---|
| Antes | `Seq Scan on reserva` — `Filter: (usuario_id = 42)` | 16 547 | 181 | **2,28 ms** |
| Depois | `Bitmap Index Scan on idx_reserva_usuario` + `Bitmap Heap Scan` | 0 | 105 | **0,81 ms** |

**Análise:** antes, o banco lia a tabela inteira (181 páginas) e jogava fora 99% das linhas.
Com o índice, ele localiza direto as 150 reservas do usuário. O plano escolhido foi *Bitmap*
(e não *Index Scan* simples) porque as 150 linhas estão espalhadas em ~103 páginas: o bitmap
ordena os endereços e lê cada página uma vez só. Ganho ≈ 2,8×; cresce com o tamanho da tabela,
já que o Seq Scan é O(n) e a busca no índice é O(log n).

### Consulta 2 — histórico de auditoria da reserva 5000 (`log_reserva`)

| | Plano | Linhas descartadas | Páginas lidas | Tempo |
|---|---|---|---|---|
| Antes | `Seq Scan on log_reserva` — `Filter: (reserva_id = 5000)` | 17 494 | 709 | **1,82 ms** |
| Depois | `Index Scan using idx_log_reserva_reserva` | 0 | 3 | **0,06 ms** |

**Análise:** caso típico de alta seletividade (1 a 2 linhas em 17 mil). O log é "largo" (tem
JSONB), por isso o Seq Scan lia 709 páginas; com o índice lê 3 (2 do índice + 1 da tabela).
Ganho ≈ 30×.

### Observações para a arguição

- Os tempos exatos variam a cada execução e entre máquinas; o que importa é a **mudança de
  plano** (Seq Scan → Index/Bitmap Scan) e a queda de **linhas descartadas** e **buffers**.
- O `ANALYZE` depois de criar o índice atualiza as estatísticas usadas pelo planejador.
- Índices têm custo: ocupam espaço e deixam `INSERT`/`UPDATE` um pouco mais lentos. Aqui
  compensam, pois as tabelas são muito mais lidas do que escritas.
- Para tabelas muito pequenas (ex.: `sala`, 20 linhas) o planejador continua preferindo Seq Scan,
  mesmo com índice — ler 1 página inteira é mais barato que percorrer o índice.
