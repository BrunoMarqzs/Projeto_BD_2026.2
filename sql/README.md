# Sistema de Reserva de Salas e Laboratórios

Projeto acadêmico em desenvolvimento. O PostgreSQL concentra as regras de reserva, auditoria e integridade; uma aplicação simples será adicionada posteriormente.

## Situação atual

O arquivo `sql/01_banco.sql` reúne uma reconstrução inicial dos comandos discutidos durante o desenvolvimento. O arquivo `sql/02_views.sql` registra as views e o ajuste da função de ocupação. Antes de usá-los para recriar o banco ou publicar uma versão como definitiva, compare-os com a estrutura efetivamente criada no PostgreSQL do notebook e execute-os, nessa ordem, em um banco novo de teste. Não execute os scripts inteiros sobre o banco que já contém o projeto.

## Conteúdo planejado

- `sql/`: estrutura, regras, consultas e dados de demonstração.
- `app/`: aplicação que acessará o banco.
- `docs/`: diagramas, instruções e evidências dos testes.

As duas views e a materialized view foram criadas no banco de desenvolvimento; ainda é necessário verificar os scripts em uma instalação limpa. Faltam carga de dados, consultas analíticas, índices, permissões, aplicação, DER e testes exigidos no enunciado. O cálculo de ocupação assume disponibilidade de 24 horas por dia no fuso de São Paulo; confirmar essa decisão para a demonstração.

Não inclua senhas ou credenciais nos arquivos do repositório.
