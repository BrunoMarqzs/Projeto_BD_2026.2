# Modelagem — DER e normalização

## 1. Modelo conceitual

Entidades e relacionamentos, sem detalhes de implementação.

```mermaid
erDiagram
    USUARIO ||--o{ RESERVA : "faz"
    SALA    ||--o{ RESERVA : "é reservada em"
    SALA    }o--o{ RECURSO : "possui (quantidade)"
    RESERVA ||--|{ LOG_RESERVA : "é auditada por"

    USUARIO { string nome  string email  string matricula  string tipo }
    SALA    { string nome  int capacidade  string tipo }
    RECURSO { string nome }
    RESERVA { periodo periodo  int quantidade_pessoas  string status }
    LOG_RESERVA { string operacao  json dados_anteriores  json dados_novos  datetime ocorrido_em }
```

| Relacionamento | Cardinalidade | Leitura |
|---|---|---|
| Usuário — Reserva | 1 : N | Um usuário faz zero ou várias reservas; cada reserva é de exatamente um usuário. |
| Sala — Reserva | 1 : N | Uma sala tem zero ou várias reservas; cada reserva é de exatamente uma sala. |
| Sala — Recurso | N : N | Uma sala tem vários recursos e um recurso existe em várias salas. O relacionamento tem atributo próprio (**quantidade**), por isso vira a tabela `sala_recurso`. |
| Reserva — Log | 1 : N | Cada reserva tem pelo menos um registro de log (a inserção) e um por alteração/cancelamento. |

## 2. Modelo lógico (relacional)

```mermaid
erDiagram
    usuario ||--o{ reserva : "usuario_id"
    sala    ||--o{ reserva : "sala_id"
    sala    ||--o{ sala_recurso : "sala_id"
    recurso ||--o{ sala_recurso : "recurso_id"
    reserva ||--|{ log_reserva : "reserva_id"

    usuario {
        integer id PK
        email_valido email UK "DOMAIN, NOT NULL"
        varchar nome "NOT NULL"
        varchar matricula UK "obrigatória se ALUNO (CHECK)"
        tipo_usuario tipo "ENUM ALUNO/PROFESSOR/SERVIDOR"
    }
    sala {
        integer id PK
        varchar nome UK "NOT NULL"
        integer capacidade "CHECK > 0"
        varchar tipo "CHECK SALA/LABORATORIO"
    }
    recurso {
        integer id PK
        varchar nome UK "NOT NULL"
    }
    sala_recurso {
        integer sala_id PK, FK "ON DELETE CASCADE"
        integer recurso_id PK, FK "ON DELETE CASCADE"
        integer quantidade "CHECK > 0"
    }
    reserva {
        integer id PK
        integer usuario_id FK "ON DELETE RESTRICT"
        integer sala_id FK "ON DELETE RESTRICT"
        tstzrange periodo "CHECK limites finitos; EXCLUDE gist"
        integer quantidade_pessoas "CHECK > 0"
        status_reserva status "ENUM ATIVA/CANCELADA"
        timestamptz criada_em
    }
    log_reserva {
        integer id PK
        integer reserva_id FK "ON DELETE RESTRICT"
        varchar operacao "CHECK INSERCAO/ALTERACAO/CANCELAMENTO"
        jsonb dados_anteriores
        jsonb dados_novos
        text usuario_banco
        timestamptz ocorrido_em
    }
```

Notação textual (PK sublinhada = `PK`, FK indicada por `→`):

- **usuario**(`id` PK, nome, email UNIQUE, matricula UNIQUE, tipo)
- **sala**(`id` PK, nome UNIQUE, capacidade, tipo)
- **recurso**(`id` PK, nome UNIQUE)
- **sala_recurso**(`sala_id` → sala, `recurso_id` → recurso, quantidade) — PK (sala_id, recurso_id)
- **reserva**(`id` PK, usuario_id → usuario, sala_id → sala, periodo, quantidade_pessoas, status, criada_em)
- **log_reserva**(`id` PK, reserva_id → reserva, operacao, dados_anteriores, dados_novos, usuario_banco, ocorrido_em)

## 3. Justificativa dos `ON DELETE`

| FK | Ação | Por quê |
|---|---|---|
| `sala_recurso.sala_id` → sala | **CASCADE** | A linha só diz "a sala X tem o recurso Y". Sem a sala, ela perde o sentido; apagar junto é o correto. |
| `sala_recurso.recurso_id` → recurso | **CASCADE** | Mesmo raciocínio: se o recurso deixa de existir, nenhuma sala o possui mais. |
| `reserva.usuario_id` → usuario | **RESTRICT** | Reservas são histórico e alimentam os relatórios. Apagar em cascata destruiria o histórico; `SET NULL` deixaria reservas sem dono. O banco recusa a exclusão. |
| `reserva.sala_id` → sala | **RESTRICT** | Idem: a ocupação histórica da sala não pode sumir. Uma sala desativada continua no banco. |
| `log_reserva.reserva_id` → reserva | **RESTRICT** | Auditoria não pode ser apagada. Como toda reserva tem log, na prática reservas **nunca são excluídas — são canceladas** (`status = 'CANCELADA'`). |

## 4. O esquema está na 3FN

**1FN — valores atômicos, sem grupos repetidos.** Toda coluna guarda um único valor. Os recursos de uma sala não são uma lista dentro de `sala` (ex.: `"projetor, computador"`); cada par sala/recurso é uma linha de `sala_recurso`.
- `periodo` (`tstzrange`) é um valor atômico do ponto de vista do modelo: o PostgreSQL o trata como um tipo escalar com operadores próprios (`&&`, `@>`). Ele substitui o par `inicio`/`fim` e permite a constraint `EXCLUDE`.
- `dados_anteriores`/`dados_novos` (JSONB) no log são uma *fotografia* da linha no momento da operação, guardada como um documento único e nunca consultada campo a campo para regras de negócio. Por isso não fere a 1FN no sentido prático.

**2FN — nenhum atributo depende de parte da chave.** Só `sala_recurso` tem chave composta (`sala_id`, `recurso_id`). Seu único atributo não-chave, `quantidade`, depende do **par** (quantos projetores *aquela* sala tem), não só da sala ou só do recurso. As demais tabelas têm chave simples (`id`), então a 2FN é automática.

**3FN — nenhum atributo não-chave depende de outro atributo não-chave (sem dependência transitiva).**
- `reserva` guarda só `usuario_id` e `sala_id`; o nome do usuário, a capacidade da sala etc. **não** são copiados para ela. Se fossem, teríamos `reserva.id → sala_id → capacidade` (transitiva). Esses dados são obtidos por JOIN nas views.
- Em `usuario`, `nome`, `email`, `matricula` e `tipo` dependem só do `id`. `email` e `matricula` são chaves candidatas (UNIQUE), não causam transitividade.
- Em `sala`, `capacidade` e `tipo` são fatos da sala, dependem só do `id` (e da chave candidata `nome`).
- Em `log_reserva`, cada linha é um evento; `operacao`, `ocorrido_em` etc. dependem do `id` do evento.
- Valores derivados (taxa de ocupação, total de horas) **não** são armazenados em tabelas: são calculados pela function `taxa_ocupacao` e guardados só na *materialized view*, que é um cache recalculável, não parte do modelo normalizado.

## 5. Onde está cada regra de integridade

| Regra | Mecanismo |
|---|---|
| Sem sobreposição de reservas ativas na mesma sala | `EXCLUDE USING gist (sala_id WITH =, periodo WITH &&) WHERE (status = 'ATIVA')` |
| Período com início e fim definidos | `CHECK periodo_valido` |
| Capacidade, quantidades > 0 | `CHECK` |
| Nome de sala/recurso, e-mail e matrícula únicos | `UNIQUE` |
| Formato de e-mail | `DOMAIN email_valido` |
| Status e tipo de usuário | `ENUM status_reserva`, `ENUM tipo_usuario` |
| Aluno precisa de matrícula | `CHECK aluno_tem_matricula` |
| Pessoas ≤ capacidade da sala | trigger `trg_verificar_capacidade` |
| Duração máxima 4h; máximo 3 reservas ativas futuras por usuário | trigger `trg_regras_reserva` |
| Auditoria de inserção, alteração e cancelamento | trigger `trg_log_reserva` |
