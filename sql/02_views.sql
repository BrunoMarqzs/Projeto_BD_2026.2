-- Views da agenda, do histórico e da ocupação mensal.
-- Executar após 01_banco.sql, em um banco de teste preparado.
-- O relatório considera disponibilidade de 24 horas por dia.

-- A função é chamada durante a criação e a atualização da materialized view.
-- O caminho explícito permite que ela encontre as tabelas no esquema public.
ALTER FUNCTION public.taxa_ocupacao(INTEGER, DATE)
SET search_path = pg_catalog, public;

CREATE VIEW v_agenda_dia AS
SELECT
    r.id AS reserva_id,
    s.id AS sala_id,
    s.nome AS sala,
    u.nome AS usuario,
    r.periodo,
    r.quantidade_pessoas
FROM reserva AS r
JOIN sala AS s ON r.sala_id = s.id
JOIN usuario AS u ON r.usuario_id = u.id
WHERE r.status = 'ATIVA';

CREATE VIEW v_reservas_usuario AS
SELECT
    u.id AS usuario_id,
    u.nome AS usuario_nome,
    r.id AS reserva_id,
    s.nome AS sala_nome,
    r.periodo AS reserva_periodo,
    r.status AS reserva_status
FROM reserva AS r
JOIN sala AS s ON r.sala_id = s.id
JOIN usuario AS u ON r.usuario_id = u.id;

-- Mostra todas as salas para os meses cobertos pelas reservas ativas.
-- Sem reservas ativas, não há meses gerados e a view fica vazia.
CREATE MATERIALIZED VIEW mv_ocupacao_mensal AS
WITH meses AS (
    SELECT generate_series(
        date_trunc('month', MIN(lower(periodo)) AT TIME ZONE 'America/Sao_Paulo'),
        date_trunc(
            'month',
            (MAX(upper(periodo)) - INTERVAL '1 microsecond') AT TIME ZONE 'America/Sao_Paulo'
        ),
        INTERVAL '1 month'
    )::date AS mes
    FROM reserva
    WHERE status = 'ATIVA'
)
SELECT
    s.id AS sala_id,
    s.nome AS sala,
    m.mes,
    taxa_ocupacao(s.id, m.mes) AS taxa_percentual
FROM sala AS s
CROSS JOIN meses AS m;

-- Atualizar o relatório após alterações que precisem refletir nele:
-- REFRESH MATERIALIZED VIEW mv_ocupacao_mensal;
