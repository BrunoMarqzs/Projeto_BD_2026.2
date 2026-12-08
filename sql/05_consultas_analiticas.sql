SELECT
    s.id AS sala_id,
    s.nome AS sala,
    COUNT(r.id) AS reservas_ativas,
    COALESCE(ROUND(SUM(EXTRACT(EPOCH FROM (upper(r.periodo) - lower(r.periodo)))) / 3600, 2), 0) AS horas_reservadas
FROM sala AS s
LEFT JOIN reserva AS r ON r.sala_id = s.id AND r.status = 'ATIVA'
GROUP BY s.id, s.nome
ORDER BY reservas_ativas DESC, s.nome;

SELECT
    date_trunc('month', lower(periodo) AT TIME ZONE 'America/Sao_Paulo')::date AS mes_inicio,
    COUNT(*) AS reservas_ativas
FROM reserva
WHERE status = 'ATIVA'
GROUP BY 1
ORDER BY mes_inicio;

SELECT
    u.id AS usuario_id,
    u.nome AS usuario,
    COUNT(r.id) AS reservas_ativas
FROM usuario AS u
LEFT JOIN reserva AS r ON r.usuario_id = u.id AND r.status = 'ATIVA'
GROUP BY u.id, u.nome
ORDER BY reservas_ativas DESC, u.nome
LIMIT 10;

SELECT
    s.id AS sala_id,
    s.nome AS sala,
    COUNT(r.id) AS total_reservas,
    COUNT(r.id) FILTER (WHERE r.status = 'CANCELADA') AS reservas_canceladas,
    COALESCE(ROUND(100.0 * COUNT(r.id) FILTER (WHERE r.status = 'CANCELADA') / NULLIF(COUNT(r.id), 0), 2), 0) AS percentual_cancelamentos
FROM sala AS s
LEFT JOIN reserva AS r ON r.sala_id = s.id
GROUP BY s.id, s.nome
ORDER BY percentual_cancelamentos DESC, s.nome;

SELECT
    s.id AS sala_id,
    s.nome AS sala,
    s.capacidade,
    COUNT(r.id) AS reservas_ativas,
    ROUND(AVG(r.quantidade_pessoas), 2) AS media_pessoas,
    ROUND(AVG(r.quantidade_pessoas) * 100.0 / s.capacidade, 2) AS percentual_medio_capacidade
FROM sala AS s
JOIN reserva AS r ON r.sala_id = s.id AND r.status = 'ATIVA'
GROUP BY s.id, s.nome, s.capacidade
ORDER BY percentual_medio_capacidade DESC, s.nome;
