-- =====================================================================
-- 04_seguranca.sql — Roles e permissões
--
-- app_reservas     : role usada pela aplicação. Só pode EXECUTAR as functions
--                    e fazer SELECT nas views. Nenhum acesso às tabelas.
-- reserva_executor : role sem login, dona das functions SECURITY DEFINER e da
--                    materialized view. Tem só o mínimo nas tabelas para que
--                    as functions funcionem (princípio do menor privilégio).
--
-- Fluxo: app_reservas --EXECUTE--> criar_reserva (roda como reserva_executor)
--                                  --INSERT--> reserva
-- Depois de rodar este script, defina a senha da aplicação no psql:
--     \password app_reservas
-- =====================================================================
BEGIN;

DO $$
BEGIN
    IF EXISTS (
        SELECT 1
        FROM pg_namespace AS n
        CROSS JOIN LATERAL aclexplode(
            COALESCE(n.nspacl, acldefault('n', n.nspowner))
        ) AS permissao
        WHERE n.nspname = 'public'
          AND permissao.privilege_type = 'CREATE'
          AND permissao.grantee <> n.nspowner
    ) THEN
        RAISE EXCEPTION 'O esquema public permite CREATE a terceiros. Revise suas permissões antes de continuar.';
    END IF;

    -- Roles são globais no servidor: só cria se ainda não existirem.
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'reserva_executor') THEN
        CREATE ROLE reserva_executor NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'app_reservas') THEN
        CREATE ROLE app_reservas LOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT;
    END IF;
END;
$$;

-- ---------------------------------------------------------------- reserva_executor
GRANT USAGE ON SCHEMA public TO reserva_executor, app_reservas;
GRANT SELECT ON public.usuario, public.sala TO reserva_executor;
-- SELECT ... FOR SHARE (trigger de capacidade) exige UPDATE em alguma coluna.
GRANT UPDATE (capacidade) ON public.sala TO reserva_executor;
GRANT SELECT, INSERT, UPDATE ON public.reserva TO reserva_executor;
GRANT INSERT ON public.log_reserva TO reserva_executor;
GRANT USAGE ON SEQUENCE public.reserva_id_seq, public.log_reserva_id_seq TO reserva_executor;

-- O novo dono de um objeto precisa de CREATE no esquema; concedido só durante a troca.
GRANT CREATE ON SCHEMA public TO reserva_executor;

ALTER FUNCTION public.criar_reserva(INTEGER, INTEGER, TIMESTAMPTZ, TIMESTAMPTZ, INTEGER)
    SECURITY DEFINER;
ALTER FUNCTION public.criar_reserva(INTEGER, INTEGER, TIMESTAMPTZ, TIMESTAMPTZ, INTEGER)
    SET search_path = pg_catalog, public, pg_temp;
ALTER FUNCTION public.criar_reserva(INTEGER, INTEGER, TIMESTAMPTZ, TIMESTAMPTZ, INTEGER)
    OWNER TO reserva_executor;

ALTER FUNCTION public.cancelar_reserva(INTEGER) SECURITY DEFINER;
ALTER FUNCTION public.cancelar_reserva(INTEGER)
    SET search_path = pg_catalog, public, pg_temp;
ALTER FUNCTION public.cancelar_reserva(INTEGER) OWNER TO reserva_executor;

ALTER FUNCTION public.taxa_ocupacao(INTEGER, DATE) SECURITY DEFINER;
ALTER FUNCTION public.taxa_ocupacao(INTEGER, DATE)
    SET search_path = pg_catalog, public, pg_temp;
ALTER FUNCTION public.taxa_ocupacao(INTEGER, DATE) OWNER TO reserva_executor;

-- Só o dono pode dar REFRESH na materialized view.
ALTER MATERIALIZED VIEW public.mv_ocupacao_mensal OWNER TO reserva_executor;
ALTER FUNCTION public.atualizar_ocupacao_mensal() OWNER TO reserva_executor;

REVOKE CREATE ON SCHEMA public FROM reserva_executor;

-- ---------------------------------------------------------------- app_reservas
-- Por padrão, PUBLIC (todo mundo) pode executar qualquer function: retira isso.
REVOKE ALL ON FUNCTION public.criar_reserva(INTEGER, INTEGER, TIMESTAMPTZ, TIMESTAMPTZ, INTEGER) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.cancelar_reserva(INTEGER) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.taxa_ocupacao(INTEGER, DATE) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.atualizar_ocupacao_mensal() FROM PUBLIC;

-- Garante que a aplicação não tenha nenhum privilégio direto em tabelas.
REVOKE ALL ON ALL TABLES IN SCHEMA public FROM app_reservas;
REVOKE ALL ON ALL SEQUENCES IN SCHEMA public FROM app_reservas;

GRANT EXECUTE ON FUNCTION public.criar_reserva(INTEGER, INTEGER, TIMESTAMPTZ, TIMESTAMPTZ, INTEGER) TO app_reservas;
GRANT EXECUTE ON FUNCTION public.cancelar_reserva(INTEGER) TO app_reservas;
GRANT EXECUTE ON FUNCTION public.taxa_ocupacao(INTEGER, DATE) TO app_reservas;
GRANT EXECUTE ON FUNCTION public.atualizar_ocupacao_mensal() TO app_reservas;

GRANT SELECT ON public.v_agenda_dia, public.v_reservas_usuario, public.v_salas,
                public.v_usuarios, public.mv_ocupacao_mensal
    TO app_reservas;

COMMIT;
