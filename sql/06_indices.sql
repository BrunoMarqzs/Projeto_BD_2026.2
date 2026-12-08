-- =====================================================================
-- 06_indices.sql — 2 índices + EXPLAIN ANALYZE antes e depois
--
-- Rode no psql com a saída visível e tire prints de cada EXPLAIN
-- (ou salve com:  psql ... -f sql/06_indices.sql > docs/explain_saida.txt).
--
-- Por que estes índices? O PostgreSQL cria índice automaticamente para PK,
-- UNIQUE e EXCLUDE, mas NÃO para chaves estrangeiras. Então:
--   * reserva.usuario_id  -> sem índice; usado em v_reservas_usuario e no
--                            trigger que conta reservas futuras do usuário.
--   * log_reserva.reserva_id -> sem índice; usado para ver o histórico de
--                            auditoria de uma reserva.
-- (Consultas por sala + período já usam o índice GiST da constraint sem_conflito.)
-- =====================================================================

-- Garante o cenário "antes" (permite rodar o script mais de uma vez).
DROP INDEX IF EXISTS idx_reserva_usuario;
DROP INDEX IF EXISTS idx_log_reserva_reserva;
ANALYZE reserva;
ANALYZE log_reserva;

-- =====================================================================
-- Índice 1: reserva(usuario_id)
-- =====================================================================
\echo '==================== CONSULTA 1 — ANTES do índice ===================='
EXPLAIN (ANALYZE, BUFFERS)
SELECT reserva_id, sala_nome, inicio, fim, reserva_status
FROM v_reservas_usuario
WHERE usuario_id = 42
ORDER BY inicio DESC;

CREATE INDEX idx_reserva_usuario ON reserva (usuario_id);
ANALYZE reserva;

\echo '==================== CONSULTA 1 — DEPOIS do índice ==================='
EXPLAIN (ANALYZE, BUFFERS)
SELECT reserva_id, sala_nome, inicio, fim, reserva_status
FROM v_reservas_usuario
WHERE usuario_id = 42
ORDER BY inicio DESC;

-- =====================================================================
-- Índice 2: log_reserva(reserva_id)
-- =====================================================================
\echo '==================== CONSULTA 2 — ANTES do índice ===================='
EXPLAIN (ANALYZE, BUFFERS)
SELECT operacao, ocorrido_em, dados_anteriores ->> 'status' AS status_antes,
       dados_novos ->> 'status' AS status_depois
FROM log_reserva
WHERE reserva_id = 5000
ORDER BY ocorrido_em;

CREATE INDEX idx_log_reserva_reserva ON log_reserva (reserva_id);
ANALYZE log_reserva;

\echo '==================== CONSULTA 2 — DEPOIS do índice ==================='
EXPLAIN (ANALYZE, BUFFERS)
SELECT operacao, ocorrido_em, dados_anteriores ->> 'status' AS status_antes,
       dados_novos ->> 'status' AS status_depois
FROM log_reserva
WHERE reserva_id = 5000
ORDER BY ocorrido_em;
