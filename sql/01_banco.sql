

CREATE EXTENSION IF NOT EXISTS btree_gist;
CREATE TYPE status_reserva AS ENUM ('ATIVA', 'CANCELADA');

CREATE TABLE usuario (
    id INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    nome VARCHAR(100) NOT NULL,
    email VARCHAR(150) NOT NULL UNIQUE,
    matricula VARCHAR(30) UNIQUE
);

CREATE TABLE sala (
    id INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    nome VARCHAR(100) NOT NULL UNIQUE,
    capacidade INTEGER NOT NULL CHECK (capacidade > 0),
    tipo VARCHAR(20) NOT NULL CHECK (tipo IN ('SALA', 'LABORATORIO'))
);

CREATE TABLE recurso (
    id INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    nome VARCHAR(100) NOT NULL UNIQUE
);

CREATE TABLE sala_recurso (
    sala_id INTEGER NOT NULL REFERENCES sala(id),
    recurso_id INTEGER NOT NULL REFERENCES recurso(id),
    quantidade INTEGER NOT NULL CHECK (quantidade > 0),
    PRIMARY KEY (sala_id, recurso_id)
);

CREATE TABLE reserva (
    id INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    usuario_id INTEGER NOT NULL REFERENCES usuario(id),
    sala_id INTEGER NOT NULL REFERENCES sala(id),
    periodo TSTZRANGE NOT NULL,
    quantidade_pessoas INTEGER NOT NULL CHECK (quantidade_pessoas > 0),
    status status_reserva NOT NULL DEFAULT 'ATIVA',
    CONSTRAINT periodo_valido CHECK (
        NOT isempty(periodo) AND NOT lower_inf(periodo) AND NOT upper_inf(periodo)
    ),
    CONSTRAINT sem_conflito EXCLUDE USING gist (
        sala_id WITH =,
        periodo WITH &&
    ) WHERE (status = 'ATIVA')
);

CREATE TABLE log_reserva (
    id INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    reserva_id INTEGER NOT NULL REFERENCES reserva(id),
    operacao VARCHAR(10) NOT NULL,
    dados_anteriores JSONB,
    dados_novos JSONB,
    ocorrido_em TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE FUNCTION registrar_log_reserva()
RETURNS TRIGGER LANGUAGE plpgsql AS $$
BEGIN
    IF TG_OP = 'INSERT' THEN
        INSERT INTO log_reserva (reserva_id, operacao, dados_novos)
        VALUES (NEW.id, TG_OP, to_jsonb(NEW));
    ELSIF TG_OP = 'UPDATE' THEN
        INSERT INTO log_reserva (reserva_id, operacao, dados_anteriores, dados_novos)
        VALUES (NEW.id, TG_OP, to_jsonb(OLD), to_jsonb(NEW));
    END IF;
    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_log_reserva
AFTER INSERT OR UPDATE ON reserva
FOR EACH ROW EXECUTE FUNCTION registrar_log_reserva();

CREATE FUNCTION verificar_capacidade_sala()
RETURNS TRIGGER LANGUAGE plpgsql AS $$
DECLARE
    capacidade_da_sala INTEGER;
BEGIN
    SELECT capacidade INTO capacidade_da_sala
    FROM sala WHERE id = NEW.sala_id FOR SHARE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Sala de ID % não encontrada.', NEW.sala_id;
    END IF;
    IF NEW.quantidade_pessoas > capacidade_da_sala THEN
        RAISE EXCEPTION 'A sala comporta até % pessoas; foram informadas %.',
            capacidade_da_sala, NEW.quantidade_pessoas;
    END IF;
    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_verificar_capacidade
BEFORE INSERT OR UPDATE ON reserva
FOR EACH ROW EXECUTE FUNCTION verificar_capacidade_sala();

CREATE FUNCTION criar_reserva(
    p_usuario_id INTEGER, p_sala_id INTEGER,
    p_inicio TIMESTAMPTZ, p_fim TIMESTAMPTZ,
    p_quantidade_pessoas INTEGER
)
RETURNS INTEGER LANGUAGE plpgsql AS $$
DECLARE
    v_reserva_id INTEGER;
BEGIN
    IF p_inicio IS NULL OR p_fim IS NULL OR p_inicio >= p_fim THEN
        RAISE EXCEPTION 'O início e o fim devem ser informados, e o início deve ser anterior ao fim.';
    END IF;
    INSERT INTO reserva (usuario_id, sala_id, periodo, quantidade_pessoas)
    VALUES (p_usuario_id, p_sala_id, tstzrange(p_inicio, p_fim, '[)'), p_quantidade_pessoas)
    RETURNING id INTO v_reserva_id;
    RETURN v_reserva_id;
EXCEPTION
    WHEN exclusion_violation THEN
        RAISE EXCEPTION 'A sala já possui uma reserva ativa nesse horário.';
END;
$$;

CREATE FUNCTION cancelar_reserva(p_reserva_id INTEGER)
RETURNS VOID LANGUAGE plpgsql AS $$
BEGIN
    UPDATE reserva SET status = 'CANCELADA'
    WHERE id = p_reserva_id AND status = 'ATIVA';
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Reserva % não encontrada ou já cancelada.', p_reserva_id;
    END IF;
END;
$$;

CREATE FUNCTION taxa_ocupacao(p_sala_id INTEGER, p_mes DATE)
RETURNS NUMERIC LANGUAGE plpgsql AS $$
DECLARE
    v_inicio_mes TIMESTAMPTZ;
    v_fim_mes TIMESTAMPTZ;
    v_taxa NUMERIC;
BEGIN
    IF p_sala_id IS NULL OR p_mes IS NULL THEN
        RAISE EXCEPTION 'Informe a sala e o mês.';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM sala WHERE id = p_sala_id) THEN
        RAISE EXCEPTION 'Sala de ID % não encontrada.', p_sala_id;
    END IF;
    v_inicio_mes := date_trunc('month', p_mes::timestamp) AT TIME ZONE 'America/Sao_Paulo';
    v_fim_mes := (date_trunc('month', p_mes::timestamp) + INTERVAL '1 month')
        AT TIME ZONE 'America/Sao_Paulo';
    SELECT ROUND(
        COALESCE(SUM(EXTRACT(EPOCH FROM (
            LEAST(upper(periodo), v_fim_mes) - GREATEST(lower(periodo), v_inicio_mes)
        ))), 0) * 100.0 / EXTRACT(EPOCH FROM (v_fim_mes - v_inicio_mes)), 2
    ) INTO v_taxa
    FROM reserva
    WHERE sala_id = p_sala_id AND status = 'ATIVA'
      AND periodo && tstzrange(v_inicio_mes, v_fim_mes, '[)');
    RETURN v_taxa;
END;
$$;
