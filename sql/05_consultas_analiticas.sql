-- =====================================================================
-- 05_consultas_analiticas.sql — 5 consultas analíticas documentadas
-- Rodar à parte, depois da carga (03_dados_ficticios.sql).
--
-- Técnicas exigidas e onde aparecem:
--   | Consulta                              | JOIN | GROUP BY | HAVING | Subconsulta | CTE | Window function        |
--   |---------------------------------------|------|----------|--------|-------------|-----|------------------------|
--   | 1. Ranking de salas por tipo          |  x   |    x     |        |             |     | RANK(), SUM() OVER     |
--   | 2. Usuários acima da média            |  x   |    x     |        |      x      |  x  | DENSE_RANK()           |
--   | 3. Salas com cancelamento acima geral |  x   |    x     |   x    |      x      |     |                        |
--   | 4. Evolução mensal                    |      |    x     |        |             |  x  | LAG(), SUM() OVER      |
--   | 5. Horários de pico por tipo de sala  |  x   |    x     |   x    |             |     | SUM() OVER, RANK()     |
--
-- Convenções: só reservas ATIVAS contam como uso (exceto na consulta 3);
-- datas e horas são convertidas para o fuso America/Sao_Paulo.
-- =====================================================================


-- ---------------------------------------------------------------------
-- Consulta 1 — Ranking de uso das salas dentro de cada tipo
-- Pergunta: quais salas/laboratórios são os mais usados (em horas
--   reservadas) dentro do seu tipo, e quanto cada um representa do total
--   do tipo?
-- Técnicas: LEFT JOIN (salas sem reserva também aparecem, com 0 h),
--   GROUP BY, window functions RANK() OVER (PARTITION BY ...) e
--   SUM() OVER (PARTITION BY ...) aplicadas sobre o resultado agregado.
-- Leitura: posicao_no_tipo = 1 é a sala mais disputada do tipo;
--   participacao_tipo_pct mostra a concentração de uso.
-- ---------------------------------------------------------------------
SELECT
    s.tipo,
    s.nome                                                        AS sala,
    s.capacidade,
    COUNT(r.id)                                                   AS reservas_ativas,
    ROUND(COALESCE(SUM(EXTRACT(EPOCH FROM upper(r.periodo) - lower(r.periodo))), 0) / 3600, 1)
                                                                  AS horas_reservadas,
    RANK() OVER (
        PARTITION BY s.tipo
        ORDER BY COALESCE(SUM(EXTRACT(EPOCH FROM upper(r.periodo) - lower(r.periodo))), 0) DESC
    )                                                             AS posicao_no_tipo,
    ROUND(100.0 * COALESCE(SUM(EXTRACT(EPOCH FROM upper(r.periodo) - lower(r.periodo))), 0)
          / NULLIF(SUM(COALESCE(SUM(EXTRACT(EPOCH FROM upper(r.periodo) - lower(r.periodo))), 0))
                   OVER (PARTITION BY s.tipo), 0), 2)             AS participacao_tipo_pct
FROM sala AS s
LEFT JOIN reserva AS r ON r.sala_id = s.id AND r.status = 'ATIVA'
GROUP BY s.id, s.tipo, s.nome, s.capacidade
ORDER BY s.tipo, posicao_no_tipo, s.nome;


-- ---------------------------------------------------------------------
-- Consulta 2 — Usuários que reservam acima da média
-- Pergunta: quem reserva mais do que o usuário médio, e qual a posição
--   de cada um no ranking geral?
-- Técnicas: CTE (por_usuario), JOIN, GROUP BY, subconsulta escalar
--   (média calculada sobre a própria CTE) e window function DENSE_RANK().
-- Leitura: lista só os usuários "pesados"; vezes_a_media indica quantas
--   vezes acima da média cada um está (a carga favorece ids menores).
-- ---------------------------------------------------------------------
WITH por_usuario AS (
    SELECT
        u.id              AS usuario_id,
        u.nome            AS usuario,
        u.tipo,
        COUNT(r.id)       AS reservas_ativas
    FROM usuario AS u
    LEFT JOIN reserva AS r ON r.usuario_id = u.id AND r.status = 'ATIVA'
    GROUP BY u.id, u.nome, u.tipo
)
SELECT
    usuario_id,
    usuario,
    tipo,
    reservas_ativas,
    ROUND(reservas_ativas / (SELECT AVG(reservas_ativas) FROM por_usuario), 2) AS vezes_a_media,
    DENSE_RANK() OVER (ORDER BY reservas_ativas DESC)                          AS posicao
FROM por_usuario
WHERE reservas_ativas > (SELECT AVG(reservas_ativas) FROM por_usuario)
ORDER BY posicao, usuario;


-- ---------------------------------------------------------------------
-- Consulta 3 — Salas com taxa de cancelamento acima da taxa geral
-- Pergunta: em quais salas se cancela mais do que no sistema como um todo?
-- Técnicas: JOIN, GROUP BY, agregação com FILTER, HAVING comparando
--   com uma subconsulta (taxa geral de cancelamento de todas as reservas).
-- Leitura: salas listadas aqui merecem atenção (ex.: reservas feitas "por
--   garantia" e depois canceladas). A taxa geral aparece em cada linha
--   para comparação.
-- ---------------------------------------------------------------------
SELECT
    s.nome                                                          AS sala,
    s.tipo,
    COUNT(*)                                                        AS total_reservas,
    COUNT(*) FILTER (WHERE r.status = 'CANCELADA')                  AS canceladas,
    ROUND(100.0 * COUNT(*) FILTER (WHERE r.status = 'CANCELADA') / COUNT(*), 2)
                                                                    AS taxa_cancelamento_pct,
    (SELECT ROUND(100.0 * COUNT(*) FILTER (WHERE status = 'CANCELADA') / COUNT(*), 2)
     FROM reserva)                                                  AS taxa_geral_pct
FROM sala AS s
JOIN reserva AS r ON r.sala_id = s.id
GROUP BY s.id, s.nome, s.tipo
HAVING 1.0 * COUNT(*) FILTER (WHERE r.status = 'CANCELADA') / COUNT(*)
     > (SELECT 1.0 * COUNT(*) FILTER (WHERE status = 'CANCELADA') / COUNT(*) FROM reserva)
ORDER BY taxa_cancelamento_pct DESC, sala;


-- ---------------------------------------------------------------------
-- Consulta 4 — Evolução mensal das reservas
-- Pergunta: como o volume de reservas varia mês a mês, e qual o acumulado?
-- Técnicas: CTE (mensal), GROUP BY e window functions LAG() (mês anterior)
--   e SUM() OVER (ORDER BY ...) (total acumulado).
-- Leitura: variacao_pct positiva = mês com mais reservas que o anterior.
--   O primeiro e o último mês podem estar incompletos (a carga cobre os
--   últimos 365 dias, e há reservas futuras).
-- ---------------------------------------------------------------------
WITH mensal AS (
    SELECT
        date_trunc('month', lower(periodo) AT TIME ZONE 'America/Sao_Paulo')::date AS mes,
        COUNT(*)                                                                  AS reservas,
        ROUND(SUM(EXTRACT(EPOCH FROM upper(periodo) - lower(periodo))) / 3600, 1) AS horas
    FROM reserva
    WHERE status = 'ATIVA'
    GROUP BY 1
)
SELECT
    to_char(mes, 'YYYY-MM')                                          AS mes,
    reservas,
    horas,
    LAG(reservas) OVER (ORDER BY mes)                                AS reservas_mes_anterior,
    ROUND(100.0 * (reservas - LAG(reservas) OVER (ORDER BY mes))
          / NULLIF(LAG(reservas) OVER (ORDER BY mes), 0), 2)         AS variacao_pct,
    SUM(reservas) OVER (ORDER BY mes)                                AS reservas_acumuladas
FROM mensal
ORDER BY mes;


-- ---------------------------------------------------------------------
-- Consulta 5 — Horários de pico por tipo de sala
-- Pergunta: em que horário do dia cada tipo de espaço (SALA ou
--   LABORATORIO) é mais procurado?
-- Técnicas: JOIN, GROUP BY, HAVING (descarta horários com pouco
--   movimento), window functions SUM() OVER (PARTITION BY ...) para o
--   percentual dentro do tipo e RANK() para o ranking de horários.
-- Leitura: posicao = 1 é o horário de pico do tipo; usar para planejar
--   manutenção nos horários de menor demanda.
-- ---------------------------------------------------------------------
SELECT
    s.tipo,
    EXTRACT(HOUR FROM lower(r.periodo) AT TIME ZONE 'America/Sao_Paulo')::int   AS hora_inicio,
    COUNT(*)                                                                    AS reservas,
    ROUND(AVG(r.quantidade_pessoas), 1)                                         AS media_pessoas,
    ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (PARTITION BY s.tipo), 2)       AS pct_do_tipo,
    RANK() OVER (PARTITION BY s.tipo ORDER BY COUNT(*) DESC)                    AS posicao
FROM reserva AS r
JOIN sala AS s ON s.id = r.sala_id
WHERE r.status = 'ATIVA'
GROUP BY s.tipo, 2
HAVING COUNT(*) >= 50
ORDER BY s.tipo, posicao;
