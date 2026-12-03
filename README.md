# Sistema de Reserva de Salas e Laboratórios

Projeto acadêmico em desenvolvimento. O PostgreSQL concentra as regras de reserva, auditoria e integridade; uma aplicação simples será adicionada posteriormente.

## Situação atual

O arquivo `sql/01_banco_rascunho.sql` reúne uma reconstrução inicial dos comandos discutidos durante o desenvolvimento. Antes de usá-lo para recriar o banco ou publicar uma versão como definitiva, compare-o com a estrutura efetivamente criada no PostgreSQL do notebook e execute-o em um banco novo de teste. Não execute o script inteiro sobre o banco que já contém o projeto.

## Conteúdo planejado

- `sql/`: estrutura, regras, consultas e dados de demonstração.
- `app/`: aplicação que acessará o banco.
- `docs/`: diagramas, instruções e evidências dos testes.

Ainda faltam as views, materialized view, carga de dados, consultas analíticas, índices, permissões, aplicação, DER e testes exigidos no enunciado. O cálculo de ocupação assume disponibilidade de 24 horas por dia no fuso de São Paulo; confirmar essa decisão para a demonstração.

Não inclua senhas ou credenciais nos arquivos do repositório.
