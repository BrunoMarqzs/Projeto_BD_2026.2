
BEGIN;

DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM usuario WHERE email LIKE 'carga.reservas.%@example.invalid') THEN
        RAISE EXCEPTION 'Já existem usuários com os e-mails reservados para esta carga.';
    END IF;
    IF EXISTS (SELECT 1 FROM sala WHERE nome LIKE 'Carga Ficticia - Sala %') THEN
        RAISE EXCEPTION 'Já existem salas com os nomes reservados para esta carga.';
    END IF;
END;
$$;

INSERT INTO usuario (nome, email, matricula)
SELECT
    'Usuario Ficticio ' || lpad(n::text, 3, '0'),
    'carga.reservas.' || lpad(n::text, 3, '0') || '@example.invalid',
    NULL
FROM generate_series(1, 100) AS g(n);

INSERT INTO sala (nome, capacidade, tipo)
SELECT
    'Carga Ficticia - Sala ' || lpad(n::text, 2, '0'),
    30,
    CASE WHEN n % 2 = 0 THEN 'LABORATORIO' ELSE 'SALA' END
FROM generate_series(1, 20) AS g(n);

INSERT INTO recurso (nome)
VALUES ('Projetor'), ('Computador'), ('Quadro branco')
ON CONFLICT (nome) DO NOTHING;

INSERT INTO sala_recurso (sala_id, recurso_id, quantidade)
SELECT s.id, r.id,
    CASE WHEN r.nome = 'Computador' AND s.tipo = 'LABORATORIO' THEN 20 ELSE 1 END
FROM sala AS s
CROSS JOIN recurso AS r
WHERE s.nome LIKE 'Carga Ficticia - Sala %'
  AND r.nome IN ('Projetor', 'Computador', 'Quadro branco')
  AND (r.nome <> 'Computador' OR s.tipo = 'LABORATORIO');

INSERT INTO reserva (usuario_id, sala_id, periodo, quantidade_pessoas)
SELECT
    u.id,
    s.id,
    tstzrange(
        TIMESTAMPTZ '2024-01-01 08:00:00-03' + h.slot * INTERVAL '1 hour',
        TIMESTAMPTZ '2024-01-01 08:00:00-03' + (h.slot + 1) * INTERVAL '1 hour',
        '[)'
    ),
    1 + (h.slot % 20)
FROM generate_series(1, 20) AS salas(numero)
JOIN sala AS s
    ON s.nome = 'Carga Ficticia - Sala ' || lpad(salas.numero::text, 2, '0')
CROSS JOIN generate_series(0, 499) AS h(slot)
JOIN usuario AS u
    ON u.email = 'carga.reservas.'
        || lpad((1 + (((salas.numero - 1) * 500 + h.slot) % 100))::text, 3, '0')
        || '@example.invalid';

SELECT
    COUNT(*) AS reservas_da_carga,
    COUNT(*) FILTER (WHERE r.status = 'ATIVA') AS reservas_ativas,
    COUNT(DISTINCT r.sala_id) AS salas_utilizadas
FROM reserva AS r
JOIN sala AS s ON s.id = r.sala_id
WHERE s.nome LIKE 'Carga Ficticia - Sala %';

