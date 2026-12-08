-- =====================================================================
-- 01_banco.sql — Estrutura, integridade declarativa, triggers e functions
-- Sistema de Reserva de Salas e Laboratórios
-- Executar em um banco NOVO, como superusuário/dono do banco.
-- =====================================================================

CREATE EXTENSION IF NOT EXISTS btree_gist;   -- permite usar "=" sobre INTEGER num índice GiST (EXCLUDE)

-- ---------------------------------------------------------------------
-- Tipos: ENUM e DOMAIN
-- ---------------------------------------------------------------------
CREATE TYPE status_reserva AS ENUM ('ATIVA', 'CANCELADA');
CREATE TYPE tipo_usuario   AS ENUM ('ALUNO', 'PROFESSOR', 'SERVIDOR');

-- DOMAIN: e-mail com formato mínimo válido, reutilizável em qualquer tabela.
CREATE DOMAIN email_valido AS VARCHAR(150)
    CHECK (VALUE ~* '^[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}$');

-- ---------------------------------------------------------------------
-- Tabelas
-- ---------------------------------------------------------------------
CREATE TABLE usuario (
    id        INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    nome      VARCHAR(100) NOT NULL,
    email     email_valido NOT NULL UNIQUE,
    matricula VARCHAR(30)  UNIQUE,
    tipo      tipo_usuario NOT NULL DEFAULT 'ALUNO',
    -- Todo aluno precisa de matrícula.
    CONSTRAINT aluno_tem_matricula CHECK (tipo <> 'ALUNO' OR matricula IS NOT NULL)
);

CREATE TABLE sala (
    id         INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    nome       VARCHAR(100) NOT NULL UNIQUE,
    capacidade INTEGER      NOT NULL CHECK (capacidade > 0),
    tipo       VARCHAR(20)  NOT NULL CHECK (tipo IN ('SALA', 'LABORATORIO'))
);

CREATE TABLE recurso (
    id   INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    nome VARCHAR(100) NOT NULL UNIQUE
);

-- N:N entre sala e recurso.
-- ON DELETE CASCADE nas duas FKs: a associação não tem significado sem a sala
-- ou sem o recurso; ao remover um deles, a linha de associação deve sumir junto.
CREATE TABLE sala_recurso (
    sala_id    INTEGER NOT NULL REFERENCES sala(id)    ON DELETE CASCADE,
    recurso_id INTEGER NOT NULL REFERENCES recurso(id) ON DELETE CASCADE,
    quantidade INTEGER NOT NULL CHECK (quantidade > 0),
    PRIMARY KEY (sala_id, recurso_id)
);

-- ON DELETE RESTRICT em usuario e sala: reservas são histórico (e base dos
-- relatórios de ocupação). Não se apaga um usuário ou sala que já tenha
-- reservas; o banco recusa a exclusão em vez de apagar o histórico.
CREATE TABLE reserva (
    id                 INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    usuario_id         INTEGER        NOT NULL REFERENCES usuario(id) ON DELETE RESTRICT,
    sala_id            INTEGER        NOT NULL REFERENCES sala(id)    ON DELETE RESTRICT,
    periodo            TSTZRANGE      NOT NULL,
    quantidade_pessoas INTEGER        NOT NULL CHECK (quantidade_pessoas > 0),
    status             status_reserva NOT NULL DEFAULT 'ATIVA',
    criada_em          TIMESTAMPTZ    NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT periodo_valido CHECK (
        NOT isempty(periodo) AND NOT lower_inf(periodo) AND NOT upper_inf(periodo)
    ),
    -- Requisito obrigatório: duas reservas ATIVAS da mesma sala não podem se sobrepor.
    CONSTRAINT sem_conflito EXCLUDE USING gist (
        sala_id WITH =,
        periodo WITH &&
    ) WHERE (status = 'ATIVA')
);

-- ON DELETE RESTRICT: o log de auditoria não pode perder registros. Como toda
-- reserva tem log, na prática reservas nunca são apagadas — são CANCELADAS.
CREATE TABLE log_reserva (
    id               INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    reserva_id       INTEGER     NOT NULL REFERENCES reserva(id) ON DELETE RESTRICT,
    operacao         VARCHAR(12) NOT NULL
                     CHECK (operacao IN ('INSERCAO', 'ALTERACAO', 'CANCELAMENTO')),
    dados_anteriores JSONB,
    dados_novos      JSONB,
    usuario_banco    TEXT        NOT NULL DEFAULT session_user,
    ocorrido_em      TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);

-- ---------------------------------------------------------------------
-- Trigger (a): AUDITORIA — grava inserção, alteração e cancelamento
-- ---------------------------------------------------------------------
CREATE FUNCTION registrar_log_reserva()
RETURNS TRIGGER LANGUAGE plpgsql AS $$
BEGIN
    IF TG_OP = 'INSERT' THEN
        INSERT INTO log_reserva (reserva_id, operacao, dados_novos)
        VALUES (NEW.id, 'INSERCAO', to_jsonb(NEW));
    ELSIF TG_OP = 'UPDATE' THEN
        INSERT INTO log_reserva (reserva_id, operacao, dados_anteriores, dados_novos)
        VALUES (
            NEW.id,
            CASE WHEN OLD.status = 'ATIVA' AND NEW.status = 'CANCELADA'
                 THEN 'CANCELAMENTO' ELSE 'ALTERACAO' END,
            to_jsonb(OLD),
            to_jsonb(NEW)
        );
    END IF;
    RETURN NULL;   -- trigger AFTER: o valor de retorno é ignorado
END;
$$;

CREATE TRIGGER trg_log_reserva
AFTER INSERT OR UPDATE ON reserva
FOR EACH ROW EXECUTE FUNCTION registrar_log_reserva();

-- ---------------------------------------------------------------------
-- Trigger (b): REGRAS DE NEGÓCIO
--   1. A reserva não pode durar mais de 4 horas.
--   2. Um usuário não pode ter mais de 3 reservas ATIVAS futuras.
-- ---------------------------------------------------------------------
CREATE FUNCTION verificar_regras_reserva()
RETURNS TRIGGER LANGUAGE plpgsql AS $$
DECLARE
    c_duracao_maxima CONSTANT INTERVAL := INTERVAL '4 hours';
    c_limite_futuras CONSTANT INTEGER  := 3;
    v_qtd_futuras    INTEGER;
BEGIN
    IF NEW.status <> 'ATIVA' THEN
        RETURN NEW;   -- cancelamentos não são barrados por estas regras
    END IF;

    IF upper(NEW.periodo) - lower(NEW.periodo) > c_duracao_maxima THEN
        RAISE EXCEPTION 'A reserva dura %, mas o máximo permitido é %.',
            upper(NEW.periodo) - lower(NEW.periodo), c_duracao_maxima
            USING ERRCODE = 'check_violation';
    END IF;

    IF lower(NEW.periodo) > now() THEN
        -- Serializa reservas do MESMO usuário: sem isso, duas sessões simultâneas
        -- poderiam contar 2 reservas cada uma e ambas inserirem a 3ª e 4ª.
        PERFORM pg_advisory_xact_lock(1001, NEW.usuario_id);

        SELECT COUNT(*) INTO v_qtd_futuras
        FROM reserva
        WHERE usuario_id = NEW.usuario_id
          AND status = 'ATIVA'
          AND lower(periodo) > now()
          AND id <> NEW.id;

        IF v_qtd_futuras >= c_limite_futuras THEN
            RAISE EXCEPTION 'O usuário % já possui % reservas ativas futuras (limite: %).',
                NEW.usuario_id, v_qtd_futuras, c_limite_futuras
                USING ERRCODE = 'check_violation';
        END IF;
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_regras_reserva
BEFORE INSERT OR UPDATE OF periodo, status, usuario_id ON reserva
FOR EACH ROW EXECUTE FUNCTION verificar_regras_reserva();

-- Trigger extra de regra de negócio: capacidade da sala.
CREATE FUNCTION verificar_capacidade_sala()
RETURNS TRIGGER LANGUAGE plpgsql AS $$
DECLARE
    capacidade_da_sala INTEGER;
BEGIN
    -- FOR SHARE: impede que a capacidade seja reduzida enquanto a reserva é gravada.
    SELECT capacidade INTO capacidade_da_sala
    FROM sala WHERE id = NEW.sala_id FOR SHARE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Sala de ID % não encontrada.', NEW.sala_id;
    END IF;
    IF NEW.quantidade_pessoas > capacidade_da_sala THEN
        RAISE EXCEPTION 'A sala comporta até % pessoas; foram informadas %.',
            capacidade_da_sala, NEW.quantidade_pessoas
            USING ERRCODE = 'check_violation';
    END IF;
    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_verificar_capacidade
BEFORE INSERT OR UPDATE OF sala_id, quantidade_pessoas ON reserva
FOR EACH ROW EXECUTE FUNCTION verificar_capacidade_sala();

-- ---------------------------------------------------------------------
-- Function: criar_reserva — valida e insere (toda chamada roda dentro de uma
-- transação; se qualquer validação ou trigger falhar, nada é gravado).
-- ---------------------------------------------------------------------
CREATE FUNCTION criar_reserva(
    p_usuario_id         INTEGER,
    p_sala_id            INTEGER,
    p_inicio             TIMESTAMPTZ,
    p_fim                TIMESTAMPTZ,
    p_quantidade_pessoas INTEGER
)
RETURNS INTEGER LANGUAGE plpgsql AS $$
DECLARE
    v_reserva_id INTEGER;
BEGIN
    IF p_usuario_id IS NULL OR p_sala_id IS NULL OR p_quantidade_pessoas IS NULL THEN
        RAISE EXCEPTION 'Informe usuário, sala e quantidade de pessoas.';
    END IF;
    IF p_inicio IS NULL OR p_fim IS NULL OR p_inicio >= p_fim THEN
        RAISE EXCEPTION 'O início e o fim devem ser informados, e o início deve ser anterior ao fim.';
    END IF;
    IF p_inicio <= now() THEN
        RAISE EXCEPTION 'Não é possível reservar no passado (início informado: %).', p_inicio;
    END IF;
    IF p_quantidade_pessoas <= 0 THEN
        RAISE EXCEPTION 'A quantidade de pessoas deve ser maior que zero.';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM usuario WHERE id = p_usuario_id) THEN
        RAISE EXCEPTION 'Usuário de ID % não encontrado.', p_usuario_id;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM sala WHERE id = p_sala_id) THEN
        RAISE EXCEPTION 'Sala de ID % não encontrada.', p_sala_id;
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

-- ---------------------------------------------------------------------
-- Function: cancelar_reserva
-- ---------------------------------------------------------------------
CREATE FUNCTION cancelar_reserva(p_reserva_id INTEGER)
RETURNS VOID LANGUAGE plpgsql AS $$
DECLARE
    v_status  status_reserva;
    v_periodo TSTZRANGE;
BEGIN
    SELECT status, periodo INTO v_status, v_periodo
    FROM reserva WHERE id = p_reserva_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Reserva % não encontrada.', p_reserva_id;
    END IF;
    IF v_status = 'CANCELADA' THEN
        RAISE EXCEPTION 'A reserva % já está cancelada.', p_reserva_id;
    END IF;
    IF upper(v_periodo) <= now() THEN
        RAISE EXCEPTION 'A reserva % já terminou e não pode mais ser cancelada.', p_reserva_id;
    END IF;

    UPDATE reserva SET status = 'CANCELADA' WHERE id = p_reserva_id;
END;
$$;

-- ---------------------------------------------------------------------
-- Function: taxa_ocupacao(sala, mes) — % do mês (24h/dia, fuso de São Paulo)
-- em que a sala esteve com reserva ATIVA.
-- ---------------------------------------------------------------------
CREATE FUNCTION taxa_ocupacao(p_sala_id INTEGER, p_mes DATE)
RETURNS NUMERIC LANGUAGE plpgsql STABLE SET search_path = public, pg_temp AS $$
DECLARE
    v_inicio_mes TIMESTAMPTZ;
    v_fim_mes    TIMESTAMPTZ;
    v_taxa       NUMERIC;
BEGIN
    IF p_sala_id IS NULL OR p_mes IS NULL THEN
        RAISE EXCEPTION 'Informe a sala e o mês.';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM sala WHERE id = p_sala_id) THEN
        RAISE EXCEPTION 'Sala de ID % não encontrada.', p_sala_id;
    END IF;

    v_inicio_mes := date_trunc('month', p_mes::timestamp) AT TIME ZONE 'America/Sao_Paulo';
    v_fim_mes    := (date_trunc('month', p_mes::timestamp) + INTERVAL '1 month')
                    AT TIME ZONE 'America/Sao_Paulo';

    SELECT ROUND(
        COALESCE(SUM(EXTRACT(EPOCH FROM (
            LEAST(upper(periodo), v_fim_mes) - GREATEST(lower(periodo), v_inicio_mes)
        ))), 0) * 100.0 / EXTRACT(EPOCH FROM (v_fim_mes - v_inicio_mes)), 2
    ) INTO v_taxa
    FROM reserva
    WHERE sala_id = p_sala_id
      AND status = 'ATIVA'
      AND periodo && tstzrange(v_inicio_mes, v_fim_mes, '[)');

    RETURN v_taxa;
END;
$$;
