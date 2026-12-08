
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

CREATE VIEW public.v_usuarios AS
SELECT id, nome
FROM public.usuario;
