-- =====================================================================
-- 05_consultas_analiticas.sql — 5 consultas analíticas documentadas
--   Técnicas cobertas: JOIN, GROUP BY/HAVING, subconsulta, CTE e
--   window functions (RANK, LAG, SUM OVER).
-- =====================================================================

-- ---------------------------------------------------------------------
-- Consulta 1 — JOIN + GROUP BY + HAVING
-- Pergunta: quais salas tiveram mais de 600 horas reservadas nos últimos
--           6 meses, e qual a média de pessoas por reserva?
-- Como funciona: junta reserva e sala, agrupa por sala e usa HAVING para
--           filtrar o resultado JÁ agregado (WHERE não enxerga SUM()).
-- ---------------------------------------------------------------------
SELECT
    s.nome                                                            AS sala,
    s.tipo,
    COUNT(*)                                                          AS reservas,
    ROUND(SUM(EXTRACT(EPOCH FROM upper(r.periodo) - lower(r.periodo))) / 3600, 1) AS horas,
    ROUND(AVG(r.quantidade_pessoas), 1)                               AS media_pessoas,
    ROUND(100.0 * AVG(r.quantidade_pessoas) / s.capacidade, 1)        AS uso_medio_capacidade_pct
FROM reserva AS r
JOIN sala    AS s ON s.id = r.sala_id
WHERE r.status = 'ATIVA'
  AND lower(r.periodo) >= now() - INTERVAL '6 months'
GROUP BY s.id, s.nome, s.tipo, s.capacidade
HAVING SUM(EXTRACT(EPOCH FROM upper(r.periodo) - lower(r.periodo))) / 3600 > 600
ORDER BY horas DESC;

-- ---------------------------------------------------------------------
-- Consulta 2 — Subconsulta
-- Pergunta: quais usuários fizeram mais reservas do que a média dos
--           usuários, e quantas delas cancelaram?
-- Como funciona: a subconsulta no HAVING calcula a média de reservas por
--           usuário (subconsulta sobre uma tabela derivada) e o grupo só é
--           mantido se estiver acima dela.
-- ---------------------------------------------------------------------
SELECT
    u.nome,
    u.tipo,
    COUNT(*)                                             AS reservas,
    COUNT(*) FILTER (WHERE r.status = 'CANCELADA')       AS canceladas
FROM usuario AS u
JOIN reserva AS r ON r.usuario_id = u.id
GROUP BY u.id, u.nome, u.tipo
HAVING COUNT(*) > (
    SELECT AVG(qtd)
    FROM (SELECT COUNT(*) AS qtd FROM reserva GROUP BY usuario_id) AS por_usuario
)
ORDER BY reservas DESC
LIMIT 15;

-- ---------------------------------------------------------------------
-- Consulta 3 — CTE
-- Pergunta: quais são os horários de pico (dia da semana x hora de início)?
-- Como funciona: a 1ª CTE extrai dia da semana e hora no fuso local; a 2ª
--           agrega; a consulta final calcula a participação de cada
--           combinação no total e mostra as 10 maiores.
-- ---------------------------------------------------------------------
WITH reservas_locais AS (
    SELECT
        EXTRACT(ISODOW FROM lower(periodo) AT TIME ZONE 'America/Sao_Paulo') AS dia_semana,
        EXTRACT(HOUR   FROM lower(periodo) AT TIME ZONE 'America/Sao_Paulo') AS hora
    FROM reserva
    WHERE status = 'ATIVA'
),
contagem AS (
    SELECT dia_semana, hora, COUNT(*) AS reservas
    FROM reservas_locais
    GROUP BY dia_semana, hora
)
SELECT
    (ARRAY['Seg','Ter','Qua','Qui','Sex','Sáb','Dom'])[dia_semana::int] AS dia,
    lpad(hora::text, 2, '0') || 'h'                                     AS hora_inicio,
    reservas,
    ROUND(100.0 * reservas / (SELECT SUM(reservas) FROM contagem), 2)   AS pct_do_total
FROM contagem
ORDER BY reservas DESC
LIMIT 10;

-- ---------------------------------------------------------------------
-- Consulta 4 — Window function RANK() OVER (PARTITION BY ...)
-- Pergunta: em cada mês, qual o ranking das salas mais ocupadas?
--           (mostra só o top 3 de cada mês)
-- Como funciona: RANK() numera as salas DENTRO de cada mês (PARTITION BY mes)
--           sem colapsar as linhas como o GROUP BY faria. Empates recebem a
--           mesma posição. Usa a materialized view de ocupação.
-- ---------------------------------------------------------------------
SELECT mes, posicao, sala, taxa_percentual
FROM (
    SELECT
        to_char(mes, 'YYYY-MM') AS mes,
        sala,
        taxa_percentual,
        RANK() OVER (PARTITION BY mes ORDER BY taxa_percentual DESC) AS posicao
    FROM mv_ocupacao_mensal
) AS ranking
WHERE posicao <= 3
ORDER BY mes, posicao;

-- ---------------------------------------------------------------------
-- Consulta 5 — CTE + window functions LAG() e SUM() OVER
-- Pergunta: como o número de reservas evolui mês a mês? Qual a variação em
--           relação ao mês anterior e o acumulado no período?
-- Como funciona: LAG() lê a linha anterior na ordem dos meses; SUM() OVER
--           com ORDER BY produz o total acumulado (running total).
-- ---------------------------------------------------------------------
WITH mensal AS (
    SELECT
        date_trunc('month', lower(periodo) AT TIME ZONE 'America/Sao_Paulo')::date AS mes,
        COUNT(*) FILTER (WHERE status = 'ATIVA')     AS ativas,
        COUNT(*) FILTER (WHERE status = 'CANCELADA') AS canceladas
    FROM reserva
    GROUP BY 1
)
SELECT
    to_char(mes, 'YYYY-MM')                                       AS mes,
    ativas,
    canceladas,
    ativas - LAG(ativas) OVER (ORDER BY mes)                      AS variacao_absoluta,
    ROUND(100.0 * (ativas - LAG(ativas) OVER (ORDER BY mes))
          / NULLIF(LAG(ativas) OVER (ORDER BY mes), 0), 1)        AS variacao_pct,
    SUM(ativas) OVER (ORDER BY mes)                               AS acumulado
FROM mensal
ORDER BY mes;
