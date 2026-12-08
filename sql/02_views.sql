-- =====================================================================
-- 02_views.sql — Views e materialized view
-- Todas as datas/horas são exibidas no fuso America/Sao_Paulo.
-- =====================================================================

-- Agenda: reservas ATIVAS, uma linha por reserva, com o dia e os horários locais.
-- Uso pela aplicação: WHERE sala_id = ? AND dia = ? ORDER BY inicio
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

-- Reservas de cada usuário (ativas e canceladas).
-- Uso: WHERE usuario_id = ? ORDER BY inicio DESC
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

-- Auxiliar para a aplicação: salas com seus recursos (a app não lê tabelas).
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

-- Auxiliar para a aplicação: usuários (sem e-mail, que é dado pessoal).
CREATE VIEW v_usuarios AS
SELECT id AS usuario_id, nome, matricula, tipo
FROM usuario;

-- Materialized view: ocupação mensal de cada sala.
-- Guarda o resultado (cálculo pesado sobre milhares de reservas) e é
-- atualizada sob demanda com atualizar_ocupacao_mensal().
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

-- Índice único: exigido para REFRESH MATERIALIZED VIEW CONCURRENTLY
-- (permite atualizar sem bloquear quem está lendo o relatório).
CREATE UNIQUE INDEX ux_mv_ocupacao_mensal ON mv_ocupacao_mensal (sala_id, mes);

-- Atualiza a materialized view. SECURITY DEFINER: a aplicação pode chamar
-- sem ser dona da view (o dono é definido em 04_seguranca.sql).
CREATE FUNCTION atualizar_ocupacao_mensal()
RETURNS VOID LANGUAGE plpgsql SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp AS $$
BEGIN
    REFRESH MATERIALIZED VIEW CONCURRENTLY mv_ocupacao_mensal;
END;
$$;
