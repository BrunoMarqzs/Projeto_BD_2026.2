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
END;
$$;

CREATE ROLE reserva_executor NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT;
CREATE ROLE app_reservas NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT;

GRANT USAGE ON SCHEMA public TO reserva_executor, app_reservas;
GRANT SELECT ON public.usuario, public.sala TO reserva_executor;
GRANT UPDATE (capacidade) ON public.sala TO reserva_executor;
GRANT SELECT, INSERT, UPDATE ON public.reserva TO reserva_executor;
GRANT INSERT ON public.log_reserva TO reserva_executor;
GRANT USAGE ON SEQUENCE public.reserva_id_seq, public.log_reserva_id_seq TO reserva_executor;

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

REVOKE CREATE ON SCHEMA public FROM reserva_executor;

REVOKE ALL ON FUNCTION public.criar_reserva(INTEGER, INTEGER, TIMESTAMPTZ, TIMESTAMPTZ, INTEGER) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.cancelar_reserva(INTEGER) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.taxa_ocupacao(INTEGER, DATE) FROM PUBLIC;

GRANT EXECUTE ON FUNCTION public.criar_reserva(INTEGER, INTEGER, TIMESTAMPTZ, TIMESTAMPTZ, INTEGER) TO app_reservas;
GRANT EXECUTE ON FUNCTION public.cancelar_reserva(INTEGER) TO app_reservas;
GRANT EXECUTE ON FUNCTION public.taxa_ocupacao(INTEGER, DATE) TO app_reservas;
GRANT SELECT ON public.v_agenda_dia, public.v_reservas_usuario, public.mv_ocupacao_mensal TO app_reservas;

COMMIT;
