# Demonstração de concorrência — duas sessões reservando o mesmo horário

**Objetivo:** mostrar que, mesmo com duas transações simultâneas, o banco não deixa
dois usuários reservarem a mesma sala no mesmo horário. A aplicação não faz nenhuma
verificação; quem garante é a constraint `sem_conflito` (`EXCLUDE USING gist`).

## Preparação

Abra **dois terminais** com o psql conectado ao banco (podem ser duas abas do pgAdmin
→ Query Tool também). Em cada um:

```sql
SET ROLE app_reservas;          -- age como a aplicação (só functions e views)
SET TIME ZONE 'America/Sao_Paulo';
```

> Se estiver conectado diretamente como `app_reservas`, pule o `SET ROLE`.

## Roteiro

Use uma data futura sem reservas (no exemplo, daqui a 9 dias, sala 7, das 14h às 16h).

| Passo | Sessão A | Sessão B |
|---|---|---|
| 1 | `BEGIN;` | |
| 2 | `SELECT criar_reserva(110, 7, CURRENT_DATE + 9 + TIME '14:00', CURRENT_DATE + 9 + TIME '16:00', 10);` → **retorna o id** (ainda não confirmado) | |
| 3 | | `BEGIN;` |
| 4 | | `SELECT criar_reserva(111, 7, CURRENT_DATE + 9 + TIME '15:00', CURRENT_DATE + 9 + TIME '17:00', 10);` → **fica parada (esperando)** |
| 5 | `COMMIT;` | |
| 6 | | Destrava na hora e recebe: **`ERRO: A sala já possui uma reserva ativa nesse horário.`** |
| 7 | | `ROLLBACK;` |

Variação: se no passo 5 a sessão A fizer `ROLLBACK` em vez de `COMMIT`, a sessão B
destrava e **consegue** a reserva — porque a reserva de A nunca existiu de fato.

Conferência final (como administrador):

```sql
SELECT id, usuario_id, periodo, status
FROM reserva
WHERE sala_id = 7 AND periodo && tstzrange(CURRENT_DATE + 9, CURRENT_DATE + 10);
-- Apenas a reserva do usuário 110 existe.
```

## Resultado obtido no teste

Execução com as duas sessões rodando em paralelo (A dormia 6 s antes do `COMMIT`):

```
SESSÃO A                                 SESSÃO B
18:22:18  criar_reserva -> 16707
          (pg_sleep 6s, sem COMMIT)      18:22:20  criar_reserva(...)  ... aguardando
18:22:24  COMMIT                         18:22:24  ERRO: A sala já possui uma reserva
                                                    ativa nesse horário.
                                                    Tempo: 3832 ms (tempo bloqueada)
```

Somente a reserva 16707 (usuário 110) ficou gravada.

## Por que funciona (explicação para a arguição)

1. Ao inserir, o PostgreSQL consulta o índice GiST da constraint `sem_conflito` procurando
   linhas da mesma sala (`sala_id WITH =`) com período sobreposto (`periodo WITH &&`).
2. Na sessão B ele encontra a linha que A inseriu mas **ainda não confirmou**. Como não sabe
   se A vai confirmar ou desfazer, B **espera** o fim da transação de A (bloqueio na linha).
3. A confirmou → a linha existe → B viola a constraint (`exclusion_violation`, SQLSTATE 23P01).
   A function `criar_reserva` captura esse erro e o troca por uma mensagem clara.
4. Por isso **não existe a "janela"** do padrão *verificar-depois-inserir* (`SELECT` para ver se
   está livre, depois `INSERT`): duas sessões poderiam ver o horário livre ao mesmo tempo e ambas
   inserir. A constraint é verificada de forma atômica pelo próprio banco.
5. O mesmo cuidado existe no limite de 3 reservas futuras: o trigger chama
   `pg_advisory_xact_lock(1001, usuario_id)`, serializando reservas *do mesmo usuário*, para que
   duas sessões não contem "2 reservas" ao mesmo tempo e ambas passem do limite.
