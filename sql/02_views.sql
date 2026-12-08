ALTER FUNCTION public.taxa_ocupacao(INTEGER, DATE)
SET search_path = pg_catalog, public, pg_temp;

CREATE VIEW v_agenda_dia AS
SELECT
    r.id                                                      AS reserva_id,
    s.id                                                      AS sala_id,
    s.nome                                                    AS sala,
    (lower(r.periodo) AT TIME ZONE 'America/Sao_Paulo')::date AS dia,
    (lower(r.periodo) AT TIME ZONE 'America/Sao_Paulo')::time AS inicio,
    (upper(r.periodo) AT TIME ZONE 'America/Sao_Paulo')::time AS fim,
    u.id                                                      AS usuario_id,
    u.nome                                                    AS usuario,
    r.quantidade_pessoas,
    r.periodo
FROM reserva AS r
JOIN sala    AS s ON r.sala_id = s.id
JOIN usuario AS u ON r.usuario_id = u.id
WHERE r.status = 'ATIVA';


CREATE VIEW v_reservas_usuario AS
SELECT
    u.id                                               AS usuario_id,
    u.nome                                             AS usuario_nome,
    r.id                                               AS reserva_id,
    s.id                                               AS sala_id,
    s.nome                                             AS sala_nome,
    lower(r.periodo) AT TIME ZONE 'America/Sao_Paulo'  AS inicio,
    upper(r.periodo) AT TIME ZONE 'America/Sao_Paulo'  AS fim,
    r.quantidade_pessoas,
    r.status                                           AS reserva_status,
    (r.status = 'ATIVA' AND lower(r.periodo) > now())  AS futura_ativa
FROM reserva AS r
JOIN sala    AS s ON r.sala_id = s.id
JOIN usuario AS u ON r.usuario_id = u.id;

CREATE VIEW v_salas AS
SELECT
    s.id AS sala_id,
    s.nome,
    s.tipo,
    s.capacidade,
    COALESCE(
        string_agg(rc.nome || ' (' || sr.quantidade || ')', ', ' ORDER BY rc.nome),
        '-'
    ) AS recursos
FROM sala AS s
LEFT JOIN sala_recurso AS sr ON sr.sala_id = s.id
LEFT JOIN recurso      AS rc ON rc.id = sr.recurso_id
GROUP BY s.id, s.nome, s.tipo, s.capacidade;

CREATE VIEW v_usuarios AS
SELECT id AS usuario_id, nome, matricula, tipo, id
FROM usuario;


CREATE MATERIALIZED VIEW mv_ocupacao_mensal AS
WITH meses AS (
    SELECT generate_series(
        date_trunc('month', MIN(lower(periodo)) AT TIME ZONE 'America/Sao_Paulo'),
        date_trunc('month',
            (MAX(upper(periodo)) - INTERVAL '1 microsecond') AT TIME ZONE 'America/Sao_Paulo'),
        INTERVAL '1 month'
    )::date AS mes
    FROM reserva
    WHERE status = 'ATIVA'
),
reservas_mes AS (
    SELECT
        r.sala_id,
        date_trunc('month', lower(r.periodo) AT TIME ZONE 'America/Sao_Paulo')::date AS mes,
        COUNT(*) AS total_reservas,
        ROUND(SUM(EXTRACT(EPOCH FROM upper(r.periodo) - lower(r.periodo))) / 3600, 1) AS horas_reservadas
    FROM reserva AS r
    WHERE r.status = 'ATIVA'
    GROUP BY r.sala_id, 2
)
SELECT
    s.id                              AS sala_id,
    s.nome                            AS sala,
    m.mes,
    COALESCE(rm.total_reservas, 0)    AS total_reservas,
    COALESCE(rm.horas_reservadas, 0)  AS horas_reservadas,
    taxa_ocupacao(s.id, m.mes)        AS taxa_percentual
FROM sala AS s
CROSS JOIN meses AS m
LEFT JOIN reservas_mes AS rm ON rm.sala_id = s.id AND rm.mes = m.mes;

CREATE FUNCTION public.atualizar_ocupacao_mensal()
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
BEGIN
    REFRESH MATERIALIZED VIEW public.mv_ocupacao_mensal;
END;
$$;
