-- =====================================================================
-- 00_instalar.sql — Cria todo o banco de uma vez, na ordem correta.
--
-- Uso (em um banco NOVO e vazio):
--   createdb -U postgres reservas
--   psql -U postgres -d reservas -f sql/00_instalar.sql
-- =====================================================================
\set ON_ERROR_STOP on

\echo '>> 01 - estrutura, triggers e functions'
\ir 01_banco.sql
\echo '>> 02 - views e materialized view'
\ir 02_views.sql
\echo '>> 03 - carga de dados (pode levar alguns segundos)'
\ir 03_dados_ficticios.sql
\echo '>> 04 - roles e permissões'
\ir 04_seguranca.sql
\echo '>> 06 - índices (com EXPLAIN ANALYZE antes/depois)'
\ir 06_indices.sql

\echo ''
\echo 'Instalação concluída. Defina a senha da aplicação no psql com o comando: password app_reservas (precedido de barra invertida)'
