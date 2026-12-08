EXPLAIN (ANALYZE, BUFFERS)
SELECT id, periodo
FROM reserva
WHERE usuario_id = 1 AND status = 'ATIVA'
ORDER BY lower(periodo);

EXPLAIN (ANALYZE, BUFFERS)
SELECT id, operacao, ocorrido_em
FROM log_reserva
WHERE reserva_id = 1
ORDER BY ocorrido_em DESC;

CREATE INDEX IF NOT EXISTS idx_reserva_usuario_inicio_ativa
ON reserva (usuario_id, lower(periodo))
WHERE status = 'ATIVA';

CREATE INDEX IF NOT EXISTS idx_log_reserva_data
ON log_reserva (reserva_id, ocorrido_em DESC);

EXPLAIN (ANALYZE, BUFFERS)
SELECT id, periodo
FROM reserva
WHERE usuario_id = 1 AND status = 'ATIVA'
ORDER BY lower(periodo);

EXPLAIN (ANALYZE, BUFFERS)
SELECT id, operacao, ocorrido_em
FROM log_reserva
WHERE reserva_id = 1
ORDER BY ocorrido_em DESC;
