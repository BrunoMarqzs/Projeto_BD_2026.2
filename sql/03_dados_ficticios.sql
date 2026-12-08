-- =====================================================================
-- 03_dados_ficticios.sql — Carga de demonstração
--   * 20 salas/laboratórios, 8 recursos, 150 usuários (130 alunos)
--   * >= 10 mil reservas no último ano (generate_series + random())
--   * ~5% das reservas canceladas (gera logs de CANCELAMENTO)
--   * algumas reservas futuras, criadas pela function criar_reserva
-- Executar UMA vez, depois de 01 e 02, como superusuário/dono do banco.
-- =====================================================================
BEGIN;

DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM reserva) THEN
        RAISE EXCEPTION 'O banco já possui reservas; esta carga deve rodar em um banco novo.';
    END IF;
END;
$$;

-- Semente fixa: a carga "aleatória" sai igual em toda execução (reprodutível).
SELECT setseed(0.42);

-- Converte um nome em parte de e-mail (sem acentos/espaços), para passar no DOMAIN email_valido.
CREATE FUNCTION pg_temp.slug(t TEXT) RETURNS TEXT LANGUAGE sql IMMUTABLE AS $$
    SELECT translate(lower(replace(t, ' ', '.')), 'áàâãéêíóôõúüç', 'aaaaeeiooouuc')
$$;

-- ---------------------------------------------------------------- Usuários
INSERT INTO usuario (nome, email, matricula, tipo)
SELECT
    nomes.nome || ' ' || sobrenomes.sobrenome,
    pg_temp.slug(nomes.nome || '.' || sobrenomes.sobrenome) || n || '@aluno.exemplo.edu.br',
    '2026' || lpad(n::text, 5, '0'),
    'ALUNO'
FROM generate_series(1, 130) AS n
CROSS JOIN LATERAL (SELECT (ARRAY['Ana','Bruno','Carla','Diego','Eduarda','Felipe','Gabriela',
    'Hugo','Isabela','João','Larissa','Marcos','Natália','Otávio','Paula','Rafael','Sofia',
    'Tiago','Vitória','Yuri'])[1 + (n * 7) % 20] AS nome) AS nomes
CROSS JOIN LATERAL (SELECT (ARRAY['Silva','Souza','Oliveira','Santos','Lima','Pereira',
    'Costa','Almeida','Ferreira','Rodrigues','Gomes','Martins','Araújo'])[1 + (n * 3) % 13]
    AS sobrenome) AS sobrenomes;

INSERT INTO usuario (nome, email, matricula, tipo)
SELECT 'Prof. ' || nome, pg_temp.slug(nome) || '@exemplo.edu.br', NULL, 'PROFESSOR'
FROM unnest(ARRAY['Helena Duarte','Ricardo Moura','Beatriz Campos','Carlos Teixeira',
    'Juliana Rocha','André Barros','Patrícia Nunes','Fernando Reis','Lúcia Prado',
    'Gustavo Freitas','Mariana Lopes','Roberto Vieira','Cecília Ramos','Paulo Mendes',
    'Renata Cardoso']) AS nome;

INSERT INTO usuario (nome, email, matricula, tipo)
SELECT nome, pg_temp.slug(nome) || '@adm.exemplo.edu.br', NULL, 'SERVIDOR'
FROM unnest(ARRAY['Sérgio Pinto','Tânia Batista','Márcio Farias','Denise Castro',
    'Rogério Melo']) AS nome;

-- ---------------------------------------------------------------- Salas
INSERT INTO sala (nome, capacidade, tipo) VALUES
    ('Sala A101', 40, 'SALA'),        ('Sala A102', 40, 'SALA'),
    ('Sala A103', 35, 'SALA'),        ('Sala A201', 60, 'SALA'),
    ('Sala A202', 60, 'SALA'),        ('Sala B101', 30, 'SALA'),
    ('Sala B102', 30, 'SALA'),        ('Sala B201', 25, 'SALA'),
    ('Sala de Reuniões 1', 12, 'SALA'), ('Sala de Reuniões 2', 8, 'SALA'),
    ('Auditório', 120, 'SALA'),       ('Sala de Seminários', 50, 'SALA'),
    ('Lab Informática 1', 30, 'LABORATORIO'), ('Lab Informática 2', 30, 'LABORATORIO'),
    ('Lab Informática 3', 25, 'LABORATORIO'), ('Lab Redes', 20, 'LABORATORIO'),
    ('Lab Eletrônica', 20, 'LABORATORIO'),    ('Lab Química', 24, 'LABORATORIO'),
    ('Lab Física', 24, 'LABORATORIO'),        ('Lab Banco de Dados', 30, 'LABORATORIO');

-- ---------------------------------------------------------------- Recursos
INSERT INTO recurso (nome) VALUES
    ('Projetor'), ('Computador'), ('Quadro branco'), ('Ar-condicionado'),
    ('Sistema de som'), ('Lousa digital'), ('Switch de rede'), ('Bancada de experimentos');

-- Recursos comuns: todas as salas têm quadro e ar; projetor em ~85% (random()).
INSERT INTO sala_recurso (sala_id, recurso_id, quantidade)
SELECT s.id, r.id, 1
FROM sala AS s CROSS JOIN recurso AS r
WHERE r.nome IN ('Quadro branco', 'Ar-condicionado')
   OR (r.nome = 'Projetor' AND random() < 0.85)
   OR (r.nome = 'Lousa digital' AND s.tipo = 'SALA' AND random() < 0.3)
   OR (r.nome = 'Sistema de som' AND s.capacidade >= 50);

-- Recursos de laboratório.
INSERT INTO sala_recurso (sala_id, recurso_id, quantidade)
SELECT s.id, r.id,
       CASE WHEN r.nome = 'Computador' THEN s.capacidade + 1 ELSE 1 + floor(random() * 4)::int END
FROM sala AS s CROSS JOIN recurso AS r
WHERE s.tipo = 'LABORATORIO'
  AND (   (r.nome = 'Computador'
           AND (s.nome LIKE 'Lab Informática%' OR s.nome IN ('Lab Redes', 'Lab Banco de Dados')))
       OR (r.nome = 'Switch de rede' AND s.nome = 'Lab Redes')
       OR (r.nome = 'Bancada de experimentos' AND s.nome IN ('Lab Eletrônica', 'Lab Química', 'Lab Física')));

-- ---------------------------------------------------------------- Reservas (histórico)
-- Últimos 365 dias, dias úteis, blocos de 2h entre 07h e 21h (7 blocos/dia).
-- Cada bloco é ocupado por 1h ou 2h com probabilidade = base + peso da sala
-- (sorteado por sala) + peso do horário (manhã e noite mais procuradas).
-- Como os blocos de uma mesma sala não se sobrepõem, sem_conflito nunca é violada.
-- Esperado: ~261 dias x 20 salas x 7 blocos x ~0,45 ≈ 16 mil reservas.
WITH usuarios AS (
    SELECT array_agg(id ORDER BY id) AS ids FROM usuario
),
salas AS MATERIALIZED (                        -- um sorteio por sala
    SELECT id, capacidade, random() * 0.35 - 0.15 AS peso FROM sala
),
-- ATENÇÃO: o random() precisa ser sorteado na lista do SELECT (uma vez por
-- linha). Se ficasse direto no WHERE, o planejador pode aplicá-lo ao join
-- sala x bloco, materializar o resultado e reaproveitá-lo em todos os dias:
-- cada sala/horário ficaria "sempre ocupado" ou "sempre livre".
todos_slots AS MATERIALIZED (
    SELECT s.id AS sala_id, s.capacidade, s.peso, d::date AS dia, b AS bloco,
           random() AS sorteio
    FROM salas AS s
    CROSS JOIN generate_series(CURRENT_DATE - 365, CURRENT_DATE - 1, INTERVAL '1 day') AS d
    CROSS JOIN generate_series(0, 6) AS b
    WHERE EXTRACT(ISODOW FROM d) < 6           -- segunda a sexta
),
slots AS (
    SELECT * FROM todos_slots
    WHERE sorteio < 0.40 + peso                -- ocupação aleatória
                  + (ARRAY[-0.15, 0.20, 0.15, -0.20, 0.10, 0.00, 0.15])[bloco + 1]
)
INSERT INTO reserva (usuario_id, sala_id, periodo, quantidade_pessoas, criada_em)
SELECT
    -- Sorteio enviesado: usuários de id menor aparecem mais (uns reservam mais que outros).
    u.ids[1 + floor(random() * (50 + random() * (array_length(u.ids, 1) - 50)))::int],
    sl.sala_id,
    tstzrange(
        (sl.dia + make_interval(hours => 7 + 2 * sl.bloco)) AT TIME ZONE 'America/Sao_Paulo',
        (sl.dia + make_interval(hours => 7 + 2 * sl.bloco + 1 + (random() < 0.6)::int))
            AT TIME ZONE 'America/Sao_Paulo',
        '[)'),
    1 + floor(random() * sl.capacidade)::int,
    (sl.dia - (1 + floor(random() * 14))::int) + TIME '10:00'
FROM slots AS sl CROSS JOIN usuarios AS u;

-- Cancela ~5% delas (passa pelo trigger de auditoria -> operação CANCELAMENTO).
UPDATE reserva SET status = 'CANCELADA'
WHERE random() < 0.05;

-- ---------------------------------------------------------------- Reservas futuras
-- Criadas pela function oficial (passam por todas as validações).
-- 40 reservas: dias D+1 e D+2, salas e usuários diferentes, sem sobreposição.
DO $$
BEGIN
    FOR g IN 0..39 LOOP
        PERFORM criar_reserva(
            p_usuario_id         => (SELECT id FROM usuario ORDER BY id OFFSET g LIMIT 1),
            p_sala_id            => (SELECT id FROM sala ORDER BY id OFFSET g % 20 LIMIT 1),
            p_inicio             => ((CURRENT_DATE + 1 + g / 20) + make_interval(hours => 8 + 2 * (g % 5)))
                                    AT TIME ZONE 'America/Sao_Paulo',
            p_fim                => ((CURRENT_DATE + 1 + g / 20) + make_interval(hours => 10 + 2 * (g % 5)))
                                    AT TIME ZONE 'America/Sao_Paulo',
            p_quantidade_pessoas => 5
        );
    END LOOP;
END;
$$;

-- ---------------------------------------------------------------- Conferência
DO $$
DECLARE
    v_total INTEGER;
BEGIN
    SELECT COUNT(*) INTO v_total FROM reserva;
    IF v_total < 10000 THEN
        RAISE EXCEPTION 'A carga gerou só % reservas; o mínimo exigido é 10 mil.', v_total;
    END IF;
END;
$$;

REFRESH MATERIALIZED VIEW mv_ocupacao_mensal;

COMMIT;

SELECT
    (SELECT COUNT(*) FROM usuario)                                 AS usuarios,
    (SELECT COUNT(*) FROM usuario WHERE tipo = 'ALUNO')             AS alunos,
    (SELECT COUNT(*) FROM sala)                                    AS salas,
    (SELECT COUNT(*) FROM recurso)                                 AS recursos,
    (SELECT COUNT(*) FROM reserva)                                 AS reservas,
    (SELECT COUNT(*) FROM reserva WHERE status = 'CANCELADA')       AS canceladas,
    (SELECT COUNT(*) FROM reserva WHERE lower(periodo) > now())     AS futuras,
    (SELECT COUNT(*) FROM log_reserva)                             AS logs;

ANALYZE;
