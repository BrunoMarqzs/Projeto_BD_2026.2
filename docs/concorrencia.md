# Concorrência — duas sessões tentando reservar o mesmo horário

O enunciado pede para demonstrar, com duas sessões simultâneas, que dois usuários não conseguem reservar o mesmo horário. Este documento traz o roteiro usado e o resultado obtido.

**Resultado:** a segunda sessão fica bloqueada até a primeira terminar a transação. Se a primeira confirma (`COMMIT`), a segunda recebe o erro *"A sala já possui uma reserva ativa nesse horário."* Se a primeira desfaz (`ROLLBACK`), a segunda grava normalmente.

## Ambiente

- PostgreSQL 19, banco `reserva_salas` instalado com `sql/00_instalar.sql`
- Duas janelas do `psql` conectadas como `app_reservas`, a mesma role usada pela aplicação
- Sala 3; usuários 110 e 111; data = hoje + 10 dias

## Por que a segunda sessão espera

A constraint `sem_conflito` (`EXCLUDE USING gist (sala_id WITH =, periodo WITH &&) WHERE (status = 'ATIVA')`) é verificada no momento do `INSERT` feito pela `criar_reserva`. Quando a sessão 2 tenta gravar, já existe uma reserva conflitante da sessão 1, mas ela ainda não foi confirmada. O PostgreSQL não sabe se essa reserva vai valer, então faz a sessão 2 esperar o fim da transação da sessão 1. Depois disso:

- se a sessão 1 confirmou, a sessão 2 recebe a violação da constraint, que a `criar_reserva` troca pela mensagem clara;
- se a sessão 1 desfez, não há mais conflito e a reserva da sessão 2 é gravada.

Nenhuma verificação é feita na aplicação: o bloqueio e o erro vêm do banco.

## Preparação (nas duas sessões)

```sql
\timing on
SET TIME ZONE 'America/Sao_Paulo';
```

Conferir que o horário está livre:

```sql
SELECT reserva_id, inicio, fim, usuario
FROM v_agenda_dia
WHERE sala_id = 3 AND dia = CURRENT_DATE + 10;
```

![Agenda vazia antes do teste]<img width="1313" height="477" alt="concorrencia_0_agenda_antes" src="https://github.com/user-attachments/assets/75328ab6-d964-4175-8359-a2bbd25ce695" />

## Cenário 1 — a primeira sessão confirma (COMMIT)

| Passo | Sessão 1 (usuário 110) | Sessão 2 (usuário 111) |
| --- | --- | --- |
| 1 | `BEGIN;` | `BEGIN;` |
| 2 | `SELECT criar_reserva(110, 3, CURRENT_DATE + 10 + TIME '14:00', CURRENT_DATE + 10 + TIME '16:00', 5);` → devolve o id | |
| 3 | | `SELECT criar_reserva(111, 3, CURRENT_DATE + 10 + TIME '15:00', CURRENT_DATE + 10 + TIME '17:00', 5);` → **fica esperando** |
| 4 | `COMMIT;` | Destrava e mostra o erro |
| 5 | | `ROLLBACK;` |

Sessão 2 parada enquanto a sessão 1 não confirmou:

![Sessão 2 bloqueada]<img width="1258" height="240" alt="bloqueio_sessao2_concorrencia" src="https://github.com/user-attachments/assets/f41c8c12-0db9-427a-9b5c-7f46b8c2524c" />

Depois do `COMMIT` da sessão 1, a sessão 2 recebe o erro. O `\timing` mostra quanto tempo ela ficou esperando:

![Erro de conflito na sessão 2]<img width="1278" height="242" alt="concorrencia_mensagem_sessao2" src="https://github.com/user-attachments/assets/3061459b-6cdd-4dee-8194-d3a1e31ee71b" />

## Cenário 2 — a primeira sessão desfaz (ROLLBACK)

| Passo | Sessão 1 (usuário 110) | Sessão 2 (usuário 111) |
| --- | --- | --- |
| 1 | `BEGIN;` | `BEGIN;` |
| 2 | `SELECT criar_reserva(110, 3, CURRENT_DATE + 10 + TIME '08:00', CURRENT_DATE + 10 + TIME '10:00', 5);` | |
| 3 | | `SELECT criar_reserva(111, 3, CURRENT_DATE + 10 + TIME '09:00', CURRENT_DATE + 10 + TIME '11:00', 5);` → **fica esperando** |
| 4 | `ROLLBACK;` | Destrava e devolve o id da reserva |
| 5 | | `COMMIT;` |

![Sessão 2 grava depois do ROLLBACK da sessão 1]<img width="1245" height="284" alt="concorrencia_3_rollback" src="https://github.com/user-attachments/assets/4c2a38b6-bee3-458e-aee7-bf74b9ef9861" />

## Conferência final

```sql
SELECT reserva_id, inicio, fim, usuario
FROM v_agenda_dia
WHERE sala_id = 3 AND dia = CURRENT_DATE + 10
ORDER BY inicio;
```

Ficaram só duas reservas: 09:00–11:00 do usuário 111 (cenário 2) e 14:00–16:00 do usuário 110 (cenário 1). Nenhum horário ficou com duas reservas.

![Agenda depois do teste]<img width="576" height="266" alt="concorrencia_agenda_depois" src="https://github.com/user-attachments/assets/b56a14d1-4aec-4121-8db9-ccd867fe23d0" />
