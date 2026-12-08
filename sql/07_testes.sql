-- =====================================================================
-- 07_testes.sql — Demonstração das regras e permissões (rodar no psql)
--
--   psql -U postgres -d reservas -f sql/07_testes.sql
--
-- Cada teste mostra o resultado esperado. Os ERROS são intencionais.
-- Tudo roda dentro de uma transação desfeita no final (ROLLBACK), então o
-- script pode ser repetido sem alterar o banco.
-- =====================================================================
\set ON_ERROR_STOP off
\set ON_ERROR_ROLLBACK on
\set VERBOSITY terse

BEGIN;
SET LOCAL TIME ZONE 'America/Sao_Paulo';

-- A partir daqui o psql age exatamente como a aplicação.
SET ROLE app_reservas;

\echo '\n--- T1: acesso direto às tabelas -> ESPERADO: permission denied'
SELECT COUNT(*) FROM reserva;
DELETE FROM reserva;
INSERT INTO log_reserva (reserva_id, operacao) VALUES (1, 'INSERCAO');

\echo '\n--- T2: views e functions -> ESPERADO: funcionam'
SELECT COUNT(*) AS reservas_visiveis_na_view FROM v_agenda_dia;

\echo '\n--- T3: criar reserva válida (usuário 100, sala 1, daqui a 5 dias) -> ESPERADO: retorna o id'
SELECT criar_reserva(100, 1, CURRENT_DATE + 5 + TIME '10:00', CURRENT_DATE + 5 + TIME '12:00', 10) AS nova_reserva
\gset

\echo '\n--- T4: outro usuário, mesma sala, horário sobreposto -> ESPERADO: ERRO de conflito'
SELECT criar_reserva(101, 1, CURRENT_DATE + 5 + TIME '11:00', CURRENT_DATE + 5 + TIME '13:00', 10);

\echo '\n--- T5: horário encostado (começa quando a outra termina) -> ESPERADO: OK (intervalo [) )'
SELECT criar_reserva(101, 1, CURRENT_DATE + 5 + TIME '12:00', CURRENT_DATE + 5 + TIME '13:00', 10);

\echo '\n--- T6: mais pessoas que a capacidade da sala -> ESPERADO: ERRO de capacidade'
SELECT criar_reserva(102, 1, CURRENT_DATE + 6 + TIME '08:00', CURRENT_DATE + 6 + TIME '09:00', 500);

\echo '\n--- T7: reserva de 5 horas -> ESPERADO: ERRO de duração máxima (4h)'
SELECT criar_reserva(102, 2, CURRENT_DATE + 6 + TIME '08:00', CURRENT_DATE + 6 + TIME '13:00', 10);

\echo '\n--- T8: reserva no passado -> ESPERADO: ERRO'
SELECT criar_reserva(102, 2, CURRENT_DATE - 1 + TIME '08:00', CURRENT_DATE - 1 + TIME '09:00', 10);

\echo '\n--- T9: fim antes do início -> ESPERADO: ERRO'
SELECT criar_reserva(102, 2, CURRENT_DATE + 6 + TIME '10:00', CURRENT_DATE + 6 + TIME '09:00', 10);

\echo '\n--- T10: usuário/sala inexistentes -> ESPERADO: ERRO'
SELECT criar_reserva(99999, 2, CURRENT_DATE + 6 + TIME '08:00', CURRENT_DATE + 6 + TIME '09:00', 10);
SELECT criar_reserva(102, 99999, CURRENT_DATE + 6 + TIME '08:00', CURRENT_DATE + 6 + TIME '09:00', 10);

\echo '\n--- T11: limite de 3 reservas ativas futuras (usuário 100 já tem 1) -> 2 OK e a 4ª dá ERRO'
SELECT criar_reserva(100, 3, CURRENT_DATE + 7 + TIME '08:00', CURRENT_DATE + 7 + TIME '09:00', 5);
SELECT criar_reserva(100, 4, CURRENT_DATE + 7 + TIME '08:00', CURRENT_DATE + 7 + TIME '09:00', 5);
SELECT criar_reserva(100, 5, CURRENT_DATE + 7 + TIME '08:00', CURRENT_DATE + 7 + TIME '09:00', 5);
SELECT reserva_id, sala_nome, inicio, futura_ativa FROM v_reservas_usuario
WHERE usuario_id = 100 AND futura_ativa;

\echo '\n--- T12: cancelar a reserva do T3 -> OK; cancelar de novo -> ERRO'
SELECT cancelar_reserva(:nova_reserva);
SELECT cancelar_reserva(:nova_reserva);

\echo '\n--- T13: cancelar reserva que já terminou / inexistente -> ESPERADO: ERRO'
SELECT cancelar_reserva((SELECT MIN(reserva_id) FROM v_agenda_dia));
SELECT cancelar_reserva(99999999);

\echo '\n--- T14: após cancelar, o horário fica livre de novo -> ESPERADO: OK'
SELECT criar_reserva(101, 1, CURRENT_DATE + 5 + TIME '10:00', CURRENT_DATE + 5 + TIME '11:00', 10);

\echo '\n--- T15: taxa de ocupação e relatório mensal'
SELECT taxa_ocupacao(1, CURRENT_DATE) AS taxa_sala_1_mes_atual;
SELECT atualizar_ocupacao_mensal();
SELECT sala, total_reservas, horas_reservadas, taxa_percentual
FROM mv_ocupacao_mensal WHERE mes = date_trunc('month', CURRENT_DATE) ORDER BY taxa_percentual DESC LIMIT 5;

RESET ROLE;

\echo '\n--- T16: auditoria (como administrador): histórico da reserva do T3'
SELECT operacao, dados_anteriores ->> 'status' AS antes, dados_novos ->> 'status' AS depois,
       usuario_banco
FROM log_reserva WHERE reserva_id = :nova_reserva ORDER BY id;

\echo '\n--- T17: apagar usuário com reservas -> ESPERADO: ERRO (ON DELETE RESTRICT)'
DELETE FROM usuario WHERE id = 1;

\echo '\n--- T18: e-mail inválido (DOMAIN) e aluno sem matrícula (CHECK) -> ESPERADO: ERRO'
INSERT INTO usuario (nome, email, matricula, tipo) VALUES ('Teste', 'email-invalido', 'X1', 'ALUNO');
INSERT INTO usuario (nome, email, matricula, tipo) VALUES ('Teste', 'teste@exemplo.com', NULL, 'ALUNO');

ROLLBACK;
\echo '\nFim dos testes (tudo desfeito com ROLLBACK).'
